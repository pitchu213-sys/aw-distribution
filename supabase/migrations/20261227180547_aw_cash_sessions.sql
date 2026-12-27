-- AW : independent cash sessions; preserve historical closures and all ledgers.
select aw_private.stock_lock();
create table aw_private.cash_sessions(
 id uuid primary key,
 location_id uuid not null references public.locations(id),
 number bigint not null check(number>0),
 opened_at timestamptz,
 opened_by uuid references public.profiles(user_id),
 opening_millimes bigint,
 closed_at timestamptz,
 legacy boolean not null default false,
 unique(location_id,number),
 check((not legacy and opened_at is not null and opened_by is not null and opening_millimes is not null) or (legacy and closed_at is not null)),
 check(closed_at is null or opened_at is null or closed_at>=opened_at)
);
create unique index aw_cash_one_open_session on aw_private.cash_sessions(location_id) where closed_at is null;
create index aw_cash_session_opener on aw_private.cash_sessions(opened_by);
alter table aw_private.cash_sessions enable row level security;
revoke all on aw_private.cash_sessions from public,anon,authenticated,service_role;
-- Exact historical closures, without inventing an opening time or opening balance.
insert into aw_private.cash_sessions(id,location_id,number,closed_at,legacy)
select id,location_id,row_number() over(partition by location_id order by created_at,id),created_at,true from aw_private.cash_closures;
alter table aw_private.cash_closures add column session_id uuid references aw_private.cash_sessions(id);
update aw_private.cash_closures set session_id=id;
alter table aw_private.cash_closures alter column session_id set not null;
alter table aw_private.cash_closures add constraint cash_closures_session_id_key unique(session_id);
alter table aw_private.cash_closures drop constraint cash_closures_location_id_day_key;
create index aw_cash_closures_location_day on aw_private.cash_closures(location_id,day);
-- Explicit attribution, not inferred from timestamps (concurrent requests can wait on the lock).
-- Historical operation rows remain unchanged, session_id null for pre-session records.
alter table public.sales add column cash_session_id uuid references aw_private.cash_sessions(id);
alter table public.sale_cash_entries add column cash_session_id uuid references aw_private.cash_sessions(id);
alter table public.sale_returns add column cash_session_id uuid references aw_private.cash_sessions(id);
alter table aw_private.vehicle_expenses add column cash_session_id uuid references aw_private.cash_sessions(id);
alter table aw_private.cash_movements add column cash_session_id uuid references aw_private.cash_sessions(id);
alter table aw_private.truck_funds add column cash_session_id uuid references aw_private.cash_sessions(id);
create index aw_session_sales on public.sales(cash_session_id);
create index aw_session_sale_cash on public.sale_cash_entries(cash_session_id);
create index aw_session_returns on public.sale_returns(cash_session_id);
create index aw_session_vehicle_expense on aw_private.vehicle_expenses(cash_session_id);
create index aw_session_movements on aw_private.cash_movements(cash_session_id);
create index aw_session_funds on aw_private.truck_funds(cash_session_id);

create function aw_private.cash_current_session(p_location uuid) returns uuid language sql stable security invoker set search_path='' as $$
 select id from aw_private.cash_sessions where location_id=p_location and closed_at is null
$$;
create or replace function aw_private.finance_assert_open(p_location uuid) returns void language plpgsql security invoker set search_path='' as $$
begin
 if exists(select 1 from public.locations where id=p_location and kind='truck') and aw_private.cash_current_session(p_location) is null then
  raise exception 'Caisse fermée : ouvrez une nouvelle session / افتح جلسة صندوق جديدة' using errcode='22023';
 end if;
end $$;
create function aw_private.cash_assert_session(p_location uuid,p_data jsonb) returns void language plpgsql security invoker set search_path='' as $$
begin
 perform aw_private.finance_assert_open(p_location);
 if p_data ? 'cash_session_id' and (p_data->>'cash_session_id')::uuid is distinct from aw_private.cash_current_session(p_location) then
  raise exception 'Session de caisse modifiée : actualisez' using errcode='40001';
 end if;
end $$;

-- Sales, collections, refunds and vehicle expenses belong to the actual open session.
create or replace function aw_private.finance_cash_guard() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 perform aw_private.stock_lock();
 perform aw_private.finance_assert_open(new.location_id);
 new.cash_session_id:=aw_private.cash_current_session(new.location_id);
 return new;
end $$;
create or replace function aw_private.finance_return_guard() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 perform aw_private.stock_lock();
 if not aw_private.is_active_admin() then perform aw_private.finance_assert_open(new.location_id);end if;
 new.cash_session_id:=aw_private.cash_current_session(new.location_id);
 return new;
end $$;
create trigger aw_vehicle_expense_session before insert on aw_private.vehicle_expenses for each row execute function aw_private.finance_cash_guard();
create function aw_private.cash_movement_session() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if new.kind in ('handover_out','handover_in') then
  select session_id into new.cash_session_id from aw_private.cash_closures where id=new.id;
 elsif new.kind='expense' then
  select cash_session_id into new.cash_session_id from aw_private.vehicle_expenses where id=new.id;
 elsif new.kind='truck_fund_out' then
  -- The command sets the common session explicitly, including the depot debit.
  if new.cash_session_id is null then raise exception 'Session de financement requise' using errcode='22023';end if;
 elsif new.kind='truck_fund_in' then
  perform aw_private.finance_assert_open(new.location_id);
  if new.cash_session_id is distinct from aw_private.cash_current_session(new.location_id) then raise exception 'Session de financement modifiée' using errcode='40001';end if;
 else
  -- A later administrator correction is attributed only if a session is actually open.
  new.cash_session_id:=aw_private.cash_current_session(new.location_id);
 end if;
 return new;
end $$;
create trigger aw_cash_movement_session before insert on aw_private.cash_movements for each row execute function aw_private.cash_movement_session();
-- Opening balance is retained, and the session metrics count only its own operations.
create function aw_private.cash_session_metrics(p_session uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'sales_millimes',coalesce((select sum(x.total_millimes) from public.sales x where x.cash_session_id=s.id),0)-coalesce((select sum(r.amount_millimes) from public.sale_returns r where r.cash_session_id=s.id),0),
 'sales_count',(select count(*) from public.sales x where x.cash_session_id=s.id),
 'payments_millimes',coalesce((select sum(e.amount_millimes) from public.sale_cash_entries e where e.cash_session_id=s.id and e.kind='sale_payment'),0),
 'collections_millimes',coalesce((select sum(e.amount_millimes) from public.sale_cash_entries e where e.cash_session_id=s.id and e.kind='collection'),0),
 'refunds_millimes',coalesce((select -sum(e.amount_millimes) from public.sale_cash_entries e where e.cash_session_id=s.id and e.kind in ('refund','void_refund')),0),
 'expenses_millimes',coalesce((select -sum(m.amount_millimes) from aw_private.cash_movements m where m.cash_session_id=s.id and m.location_id=s.location_id and (m.kind='expense' or (m.kind='finance_reversal' and exists(select 1 from aw_private.global_reversals r where r.id=m.id and r.target_kind='vehicle_expense')))),0),
 'funds_millimes',coalesce((select sum(m.amount_millimes) from aw_private.cash_movements m where m.cash_session_id=s.id and m.location_id=s.location_id and m.kind='truck_fund_in'),0),
 'available_millimes',aw_private.commercial_cash(s.location_id),
 'packs',coalesce((select sum(b.packs) from public.stock_balances b where b.location_id=s.location_id),0))
 from aw_private.cash_sessions s where s.id=p_session
$$;
create function aw_private.cash_session_json(p_location uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('id',s.id,'number',s.number,'opened_at',s.opened_at,'opening_millimes',s.opening_millimes,'metrics',aw_private.cash_session_metrics(s.id))
 from aw_private.cash_sessions s where s.location_id=p_location and s.closed_at is null
$$;
revoke all on function aw_private.cash_current_session(uuid),aw_private.cash_assert_session(uuid,jsonb),aw_private.cash_movement_session(),aw_private.cash_session_metrics(uuid),aw_private.cash_session_json(uuid) from public,anon,authenticated,service_role;


create or replace function aw_private.commercial_command(p_id uuid,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); loc uuid; admin boolean; scoped boolean; req aw_private.commercial_requests%rowtype;
 cid uuid; sid uuid; sale public.sales%rowtype; pr public.products%rowtype; q record; a record;
 line jsonb; lines jsonb; n integer; damaged integer; tier text; price bigint; expected bigint;
 total bigint:=0; paid bigint; remaining bigint; part bigint; refund bigint:=0; note text;
 result jsonb; old_balance bigint; cash_loc uuid; rest bigint; cnt integer;
begin
 perform aw_private.stock_lock();
 loc:=aw_private.commercial_location();admin:=aw_private.is_active_admin();
 scoped:=p_data ? 'truck_mode_location_id';
 if scoped then loc:=aw_private.admin_truck_location((p_data->>'truck_mode_location_id')::uuid);end if;
 if actor is null or p_id is null or p_action is null or p_action not in ('customer','sale','collect','return','void') or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid commercial request' using errcode='22023';end if;
 select * into req from aw_private.commercial_requests where id=p_id;
 if found then
  if req.actor_id=actor and req.action=p_action and req.payload=p_data then return req.result;end if;
  raise exception 'Request id already used' using errcode='40001';
 end if;
 if p_action='customer' then
  note:=btrim(coalesce(p_data->>'name',''));
  if note='' or char_length(note)>120 or char_length(coalesce(p_data->>'phone',''))>40 or char_length(coalesce(p_data->>'address',''))>300 or char_length(coalesce(p_data->>'fiscal_id',''))>60 then raise exception 'Invalid customer details' using errcode='22023';end if;
  -- Exact duplicate name + address + phone cannot be accidentally repeated; similar names are allowed.
  if exists(select 1 from public.customers c where lower(c.name)=lower(note) and lower(c.address)=lower(btrim(coalesce(p_data->>'address',''))) and c.phone=btrim(coalesce(p_data->>'phone',''))) then raise exception 'Customer already exists' using errcode='23505';end if;
  insert into public.customers(id,name,phone,address,fiscal_id,created_by) values(p_id,note,btrim(coalesce(p_data->>'phone','')),btrim(coalesce(p_data->>'address','')),btrim(coalesce(p_data->>'fiscal_id','')),actor);
  result:=jsonb_build_object('id',p_id);
 elsif p_action in ('sale','collect') then
  perform aw_private.cash_assert_session(loc,p_data);
  if (p_data->>'location_id')::uuid is distinct from loc then raise exception 'Selling location changed; refresh' using errcode='40001';end if;
  cid:=(p_data->>'customer_id')::uuid;
  if not exists(select 1 from public.customers where id=cid) then raise exception 'Customer not found' using errcode='22023';end if;
  if coalesce(p_data->>'paid_millimes','') !~ '^[0-9]{1,16}$' then raise exception 'Invalid payment' using errcode='22023';end if;
  paid:=(p_data->>'paid_millimes')::bigint;
  if paid>9007199254740991 then raise exception 'Payment too large' using errcode='22023';end if;
  old_balance:=aw_private.commercial_debt(cid);
  if p_action='collect' then
   if paid<=0 or paid>old_balance then raise exception 'Payment exceeds customer debt' using errcode='22023';end if;
   remaining:=paid;
   for q in select s.id,aw_private.commercial_net(s.id)-aw_private.commercial_paid(s.id) debt from public.sales s where s.customer_id=cid and s.status='confirmed' order by s.number loop
    part:=least(remaining,q.debt);
    if part>0 then insert into public.sale_cash_entries(request_id,sale_id,location_id,actor_id,kind,amount_millimes) values(p_id,q.id,loc,actor,'collection',part); remaining:=remaining-part;end if;
    exit when remaining=0;
   end loop;
   if remaining<>0 then raise exception 'Outstanding debt changed' using errcode='40001';end if;
   result:=jsonb_build_object('id',p_id,'paid_millimes',paid,'debt_millimes',old_balance-paid);
  else
   lines:=p_data->'lines';
   if lines is null or jsonb_typeof(lines)<>'array' then raise exception 'Invalid sale lines' using errcode='22023';end if;
   cnt:=jsonb_array_length(lines);
   if cnt not between 1 and 100 or (select count(distinct value->>'product_id') from jsonb_array_elements(lines))<>cnt then raise exception 'Duplicate or invalid products' using errcode='22023';end if;
   -- Phase 1 locks product price snapshots against concurrent catalogue edits.
   for line in select value from jsonb_array_elements(lines) order by value->>'product_id' loop
    if coalesce(line->>'packs','') !~ '^[1-9][0-9]{0,5}$' or coalesce(line->>'unit_millimes','') !~ '^[1-9][0-9]{0,14}$' then raise exception 'Invalid sale amount' using errcode='22023';end if;
    n:=(line->>'packs')::integer; tier:=line->>'tier'; expected:=(line->>'unit_millimes')::bigint;
    select * into pr from public.products where id=(line->>'product_id')::uuid and active for share;
    if not found or n>100000 then raise exception 'Invalid product' using errcode='22023';end if;
    price:=case tier when 'normal' then pr.sale_price_per_pack_millimes when 'offer1' then pr.offer1_pack_millimes when 'offer2' then pr.offer2_pack_millimes else null end;
    if price is null or pr.sale_price_per_pack_millimes is null or price<>expected then raise exception 'Tariff missing or changed; refresh' using errcode='40001';end if;
    if n::numeric*price+total>9007199254740991 then raise exception 'Sale amount too large' using errcode='22023';end if;
    total:=total+n::bigint*price;
   end loop;
   if paid>total then raise exception 'Payment exceeds sale' using errcode='22023';end if;
   insert into public.stock_documents(id,kind,status,source_id,actor_id,payload,closed_at,closed_by) values(p_id,'sale','applied',loc,actor,lines,now(),actor);
   insert into public.sales(id,customer_id,customer_snapshot,location_id,actor_id,total_millimes,initial_paid_millimes)
    select p_id,cid,jsonb_build_object('name',name,'address',address,'fiscal_id',fiscal_id,'phone',phone),loc,actor,total,paid from public.customers where id=cid;
   for line in select value from jsonb_array_elements(lines) order by value->>'product_id' loop
    select * into strict pr from public.products where id=(line->>'product_id')::uuid;
    n:=(line->>'packs')::integer;price:=(line->>'unit_millimes')::bigint;
    insert into public.sale_lines values(p_id,pr.id,pr.brand||' · '||pr.name,n,line->>'tier',price);
    perform aw_private.stock_allocate(p_id,'sale',pr.id,loc,null,n);
   end loop;
   if paid>0 then insert into public.sale_cash_entries(request_id,sale_id,location_id,actor_id,kind,amount_millimes) values(p_id,p_id,loc,actor,'sale_payment',paid);end if;
   result:=jsonb_build_object('id',p_id,'total_millimes',total,'debt_millimes',old_balance+total-paid);
  end if;
 else
  if not admin or scoped then perform aw_private.cash_assert_session(loc,p_data);end if;
  sid:=(p_data->>'sale_id')::uuid;
  select * into sale from public.sales where id=sid for update;
  if not found or ((not admin or scoped) and sale.location_id<>loc) then raise exception 'Sale forbidden' using errcode='42501';end if;
  if sale.status<>'confirmed' then raise exception 'Sale already cancelled' using errcode='40001';end if;
  note:=btrim(coalesce(p_data->>'note',''));
  if note='' or char_length(note)>300 then raise exception 'Reason required' using errcode='22023';end if;
  -- Driver can only void its own location and no later document. Admin may reverse the remaining sale after partial returns or settlement.
  if p_action='void' and not admin and (exists(select 1 from public.sale_returns where sale_id=sid) or exists(select 1 from public.sale_cash_entries where sale_id=sid and kind='collection')) then raise exception 'Administrator must cancel this sale' using errcode='42501';end if;
  if p_action='void' then
   select coalesce(jsonb_agg(jsonb_build_object('lot_id',al.lot_id,'packs',al.remaining,'damaged_packs',0)),'[]'::jsonb) into lines from aw_private.commercial_allocations(sid) al where al.remaining>0;
  else lines:=p_data->'lines';end if;
  if lines is null or jsonb_typeof(lines)<>'array' then raise exception 'Invalid returned lots' using errcode='22023';end if;
  cnt:=jsonb_array_length(lines);
  if cnt>1000 or (p_action='return' and cnt=0) or (select count(distinct value->>'lot_id') from jsonb_array_elements(lines))<>cnt then raise exception 'Duplicate or missing lot' using errcode='22023';end if;
  -- Return only to original selling location; cash refund from the cashier physically recording it (admin: depot).
  cash_loc:=loc;
  for line in select value from jsonb_array_elements(lines) loop
   if coalesce(line->>'packs','') !~ '^[1-9][0-9]{0,5}$' or coalesce(line->>'damaged_packs','') !~ '^[0-9]{1,6}$' then raise exception 'Invalid return quantity' using errcode='22023';end if;
   n:=(line->>'packs')::integer;damaged:=(line->>'damaged_packs')::integer;
   select * into a from aw_private.commercial_allocations(sid) where lot_id=(line->>'lot_id')::uuid;
   if not found or n>a.remaining or damaged>n then raise exception 'Returned quantity exceeds original lot' using errcode='22023';end if;
   total:=total+n::bigint*a.unit_millimes;
  end loop;
  remaining:=aw_private.commercial_net(sid);
  if total>remaining or (p_action='void' and total<>remaining) then raise exception 'Return amount invalid' using errcode='22023';end if;
  paid:=aw_private.commercial_paid(sid);
  refund:=greatest(0,paid-(remaining-total));
  if refund>aw_private.commercial_cash(cash_loc) then raise exception 'Insufficient cash for refund; contact administrator' using errcode='22023';end if;
  -- Explicit exact refund acknowledgement prevents a stale calculation from reversing money silently.
  if coalesce(p_data->>'refund_millimes','') !~ '^[0-9]{1,16}$' or (p_data->>'refund_millimes')::bigint<>refund then raise exception 'Refund changed; refresh' using errcode='40001';end if;
  if total>0 then
   insert into public.stock_documents(id,kind,status,destination_id,actor_id,payload,note,closed_at,closed_by) values(p_id,case when p_action='void' then 'sale_void' else 'sale_return' end,'applied',sale.location_id,actor,lines,note,now(),actor);
   insert into public.sale_returns(id,sale_id,location_id,actor_id,amount_millimes,refund_millimes,kind,note) values(p_id,sid,sale.location_id,actor,total,refund,p_action,note);
   for line in select value from jsonb_array_elements(lines) loop
    n:=(line->>'packs')::integer;damaged:=(line->>'damaged_packs')::integer;
    perform aw_private.stock_apply(p_id,case when p_action='void' then 'sale_void' else 'sale_return' end,(line->>'lot_id')::uuid,null,sale.location_id,n);
    if damaged>0 then perform aw_private.stock_apply(p_id,'damage',(line->>'lot_id')::uuid,sale.location_id,null,damaged);end if;
   end loop;
  end if;
  if refund>0 then insert into public.sale_cash_entries(request_id,sale_id,location_id,actor_id,kind,amount_millimes) values(p_id,sid,cash_loc,actor,case when p_action='void' then 'void_refund' else 'refund' end,-refund);end if;
  if p_action='void' then update public.sales set status='cancelled',cancelled_at=now(),cancelled_by=actor,cancel_reason=note where id=sid;end if;
  result:=jsonb_build_object('id',p_id,'credit_millimes',total,'refund_millimes',refund);
 end if;
 insert into aw_private.commercial_requests values(p_id,actor,p_action,p_data,result,now());
 return result;
end $$;

create or replace function aw_private.finance_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); own uuid; admin boolean; dep uuid; scoped boolean;
 loc uuid; v_session uuid; payer uuid; amount bigint; expected bigint; actual bigint; category text; note text; day date:=aw_private.finance_day();
 expense aw_private.vehicle_expenses%rowtype; closing aw_private.cash_closures%rowtype; request aw_private.finance_requests%rowtype;
 result jsonb; starts date; expires date; approved boolean; posted boolean; odometer integer;
begin
 perform aw_private.stock_lock();
 own:=aw_private.commercial_location(); admin:=aw_private.is_active_admin();dep:=aw_private.stock_depot();
 scoped:=p_data ? 'truck_mode_location_id';
 if scoped then
  own:=aw_private.admin_truck_location((p_data->>'truck_mode_location_id')::uuid);
  if p_action not in ('expense','document','open','close') or (p_data->>'location_id')::uuid is distinct from own then raise exception 'Camion non autorisé' using errcode='42501'; end if;
 end if;
 if actor is null or p_id is null or p_action is null or p_action not in ('expense','review_expense','document','open','close','review_close','fund') or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid finance request' using errcode='22023';end if;
 select * into request from aw_private.finance_requests where id=p_id;
 if found then
 if request.actor_id=actor and request.action=p_action and request.payload=p_data then return request.result;end if;
 raise exception 'Request id already used' using errcode='40001';end if;
 note:=btrim(coalesce(p_data->>'note',''));if char_length(note)>500 then raise exception 'Note too long' using errcode='22023';end if;
 if p_action in ('expense','document','open','close') then
 loc:=(p_data->>'location_id')::uuid;
 if loc is null or (not admin and loc<>own) or not exists(select 1 from public.locations l where l.id=loc and l.kind='truck' and l.active) then raise exception 'Camion non autorisé' using errcode='42501';end if;
 end if;
 if p_action='open' then
 if not exists(select 1 from public.locations l join public.trucks t on t.id=l.truck_id where l.id=loc and l.active and t.active) then raise exception 'Camion inactif' using errcode='22023';end if;
 if aw_private.cash_current_session(loc) is not null then raise exception 'Une session est déjà ouverte' using errcode='22023';end if;
 insert into aw_private.cash_sessions(id,location_id,number,opened_at,opened_by,opening_millimes)
 values(p_id,loc,coalesce((select max(s.number) from aw_private.cash_sessions s where s.location_id=loc),0)+1,clock_timestamp(),actor,aw_private.commercial_cash(loc));
 elsif p_action='expense' then
 perform aw_private.cash_assert_session(loc,p_data);
 category:=p_data->>'category';amount:=aw_private.finance_amount(p_data->>'amount_millimes');
 payer:=case when p_data->>'source'='depot' then dep when p_data->>'source'='truck' then loc else null end;
 if payer is null or category is null or category not in ('fuel','repair','vignette','insurance','inspection','other') then raise exception 'Dépense invalide' using errcode='22023';end if;
 if category='other' and note='' then raise exception 'Précisez la dépense diverse' using errcode='22023';end if;
 if nullif(p_data->>'odometer','') is not null then odometer:=(p_data->>'odometer')::integer;end if;
 posted:=admin or payer=loc;
 if posted and amount>aw_private.commercial_cash(payer) then raise exception 'Solde de caisse insuffisant' using errcode='22023';end if;
 insert into aw_private.vehicle_expenses(id,location_id,payer_id,actor_id,category,amount_millimes,expense_date,odometer,note,photo,status,posted,reviewed_at,reviewed_by)
 values(p_id,loc,payer,actor,category,amount,day,odometer,note,nullif(p_data->>'photo',''),case when admin then 'approved' else 'pending' end,posted,case when admin then clock_timestamp() end,case when admin then actor end);
 if posted then insert into aw_private.cash_movements values(p_id,payer,actor,'expense',-amount,note,clock_timestamp());end if;
 if nullif(p_data->>'expires_on','') is not null then
 if category not in ('vignette','insurance','inspection') then raise exception 'Type de document invalide' using errcode='22023';end if;
 starts:=(p_data->>'starts_on')::date; expires:=(p_data->>'expires_on')::date;
 insert into aw_private.vehicle_documents(id,location_id,actor_id,category,starts_on,expires_on,expense_id) values(p_id,loc,actor,category,starts,expires,p_id);
 end if;
 elsif p_action='document' then
 category:=p_data->>'category';starts:=(p_data->>'starts_on')::date;expires:=(p_data->>'expires_on')::date;
 insert into aw_private.vehicle_documents(id,location_id,actor_id,category,starts_on,expires_on,photo) values(p_id,loc,actor,category,starts,expires,nullif(p_data->>'photo',''));
 elsif p_action='review_expense' then
 if not admin then raise exception 'Admin uniquement' using errcode='42501';end if;
 select * into expense from aw_private.vehicle_expenses where id=(p_data->>'expense_id')::uuid;
 if not found or expense.status<>'pending' then raise exception 'Dépense déjà traitée ou inexistante' using errcode='22023';end if;
 if p_data->>'decision' not in ('approve','reject') or p_data->>'decision' is null then raise exception 'Décision invalide' using errcode='22023';end if;
 approved:=p_data->>'decision'='approve';
 if not approved and note='' then raise exception 'Motif obligatoire' using errcode='22023';end if;
 if approved and not expense.posted then
 if expense.amount_millimes>aw_private.commercial_cash(expense.payer_id) then raise exception 'Solde de caisse insuffisant' using errcode='22023';end if;
 insert into aw_private.cash_movements values(expense.id,expense.payer_id,actor,'expense',-expense.amount_millimes,expense.note,clock_timestamp());
 end if;
 update aw_private.vehicle_expenses set status=case when approved then 'approved' else 'rejected' end,posted=expense.posted or approved,reviewed_by=actor,reviewed_at=clock_timestamp(),review_note=btrim(coalesce(p_data->>'note','')) where id=expense.id;
 elsif p_action='close' then
 if admin and not scoped then raise exception 'Clôture par le chauffeur' using errcode='42501';end if;
 perform aw_private.finance_assert_open(loc);
 v_session:=aw_private.cash_current_session(loc);
 if (p_data->>'cash_session_id')::uuid is distinct from v_session then raise exception 'Session de caisse modifiée : actualisez' using errcode='40001';end if;
 expected:=aw_private.commercial_cash(loc);
 actual:=aw_private.finance_amount(p_data->>'declared_millimes',true);
 if expected<0 or expected<>aw_private.finance_amount(p_data->>'expected_millimes',true) then raise exception 'Solde modifié : actualisez' using errcode='40001';end if;
 if actual<>expected and note='' then raise exception 'Expliquez l’écart de caisse' using errcode='22023';end if;
 insert into aw_private.cash_closures(id,location_id,actor_id,day,expected_millimes,declared_millimes,note,snapshot,session_id) values(p_id,loc,actor,day,expected,actual,note,aw_private.cash_session_metrics(v_session),v_session);
 -- Reserve the whole theoretical balance, never credit the depot until receipt is confirmed.
 if expected>0 then insert into aw_private.cash_movements values(p_id,loc,actor,'handover_out',-expected,note,clock_timestamp());end if;
 update aw_private.cash_sessions set closed_at=clock_timestamp() where id=v_session;
 -- Unapproved advances are not cash. Close their requests without moving money.
 update aw_private.truck_funds set status='rejected',reviewed_by=actor,reviewed_at=clock_timestamp(),review_note='Demande annulée automatiquement : session clôturée' where cash_session_id=v_session and status='pending';
 elsif p_action='review_close' then
 if not admin then raise exception 'Admin uniquement' using errcode='42501';end if;
 select * into closing from aw_private.cash_closures where id=(p_data->>'closure_id')::uuid;
 if not found or closing.reviewed_at is not null then raise exception 'Clôture déjà traitée ou inexistante' using errcode='22023';end if;
 if exists(select 1 from aw_private.vehicle_expenses e where e.location_id=closing.location_id and e.created_at<=closing.created_at and e.status='pending') then raise exception 'Validez les dépenses avant la clôture' using errcode='22023';end if;
 actual:=aw_private.finance_amount(p_data->>'actual_millimes',true);
 if (actual<>closing.declared_millimes or actual<>closing.expected_millimes) and note='' then raise exception 'Expliquez l’écart de caisse' using errcode='22023';end if;
 update aw_private.cash_closures set actual_millimes=actual,review_note=btrim(coalesce(p_data->>'note','')),reviewed_at=clock_timestamp(),reviewed_by=actor where id=closing.id;
 if actual>0 then insert into aw_private.cash_movements values(closing.id,dep,actor,'handover_in',actual,note,clock_timestamp());end if;
 elsif p_action='fund' then
 raise exception 'Utilisez Paramètres > Capital (mot de passe requis)' using errcode='42501'; 
 end if;
 result:=jsonb_build_object('id',p_id);
 insert into aw_private.finance_requests values(p_id,actor,p_action,p_data,result);return result;
end $$;

create or replace function aw_private.finance_overview(p_month date default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare own uuid:=aw_private.commercial_location(); admin boolean:=aw_private.is_active_admin(); today date:=aw_private.finance_day(); month_start date:=date_trunc('month',coalesce(p_month,aw_private.finance_day()))::date; month_end date:=(date_trunc('month',coalesce(p_month,aw_private.finance_day()))+interval '1 month')::date;
begin
 return jsonb_build_object('admin',admin,'day',today,'month',month_start,'own',own,
 'locations',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'name',l.name,'kind',l.kind,'metrics',aw_private.finance_metrics(l.id,today),'closed',l.kind='truck' and aw_private.cash_current_session(l.id) is null,'session',aw_private.cash_session_json(l.id),
 'period_expenses',coalesce((select sum(e.amount_millimes) from aw_private.vehicle_expenses e where e.location_id=l.id and e.posted and e.expense_date>=month_start and e.expense_date<month_end),0),
 'period_sales',coalesce((select sum(aw_private.commercial_net(s.id)) from public.sales s where s.location_id=l.id and (s.created_at at time zone 'Africa/Tunis')::date>=month_start and (s.created_at at time zone 'Africa/Tunis')::date<month_end),0),
 'period_margin',case when admin then coalesce((select sum(aw_private.commercial_net(s.id)-coalesce((select sum((a.remaining+coalesce((select sum(e.packs) from public.sale_returns r join public.stock_entries e on e.document_id=r.id where r.sale_id=s.id and e.lot_id=a.lot_id and e.phase='damage'),0))*a.cost_pack) from aw_private.commercial_allocations(s.id) a),0)) from public.sales s where s.location_id=l.id and (s.created_at at time zone 'Africa/Tunis')::date>=month_start and (s.created_at at time zone 'Africa/Tunis')::date<month_end),0) else null end) order by l.code)
 from public.locations l where l.active and l.kind in ('depot','truck') and (admin or l.id=own)),'[]'::jsonb),
 'expenses',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select e.id,e.location_id,e.category,e.amount_millimes,e.expense_date,e.odometer,e.note,e.status,e.posted,e.created_at,e.review_note,e.cash_session_id,e.photo is not null has_photo,case when e.payer_id=e.location_id then 'truck' else 'depot' end source from aw_private.vehicle_expenses e where (admin or e.location_id=own) order by e.created_at desc limit 300) q),'[]'::jsonb),
 'documents',coalesce((select jsonb_agg(to_jsonb(q) order by q.expires_on) from (select distinct on(d.location_id,d.category) d.id,d.location_id,d.category,d.starts_on,d.expires_on,d.expense_id,(d.photo is not null or exists(select 1 from aw_private.vehicle_expenses e where e.id=d.expense_id and e.photo is not null)) has_photo,d.expires_on-today days_left from aw_private.vehicle_documents d where (admin or d.location_id=own) order by d.location_id,d.category,d.created_at desc,d.id desc) q),'[]'::jsonb),
 'document_history',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select d.id,d.location_id,d.category,d.starts_on,d.expires_on,d.expense_id,d.created_at,(d.photo is not null or exists(select 1 from aw_private.vehicle_expenses e where e.id=d.expense_id and e.photo is not null)) has_photo from aw_private.vehicle_documents d where (admin or d.location_id=own) order by d.created_at desc limit 200) q),'[]'::jsonb),
 'closures',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select c.*,s.number as session_number,s.opened_at,s.opening_millimes,s.legacy from aw_private.cash_closures c join aw_private.cash_sessions s on s.id=c.session_id where (admin or c.location_id=own) order by c.created_at desc limit 120) q),'[]'::jsonb),
 'movements',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select m.* from aw_private.cash_movements m where (admin or m.location_id=own) order by m.created_at desc limit 200) q),'[]'::jsonb)
 );
end $$;

create or replace function aw_private.truck_fund_overview(p_location uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare manager boolean:=aw_private.is_active_admin(); own uuid; loc uuid:=p_location;
begin
 if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'Accès refusé' using errcode='42501'; end if;
 if not manager then
  own:=aw_private.stock_own_truck();
  if own is null or (loc is not null and loc<>own) then raise exception 'Camion non autorisé' using errcode='42501'; end if;
  loc:=own;
 end if;
 if loc is not null and not exists(select 1 from public.locations l where l.id=loc and l.kind='truck' and l.active) then raise exception 'Camion inactif' using errcode='22023'; end if;
 return jsonb_build_object(
 'central_available_millimes',case when manager then aw_private.commercial_cash(aw_private.stock_depot()) else null end,
 'cash_session_id',case when loc is not null then aw_private.cash_current_session(loc) else null end,
 'funded_session_millimes',case when loc is not null then coalesce((select sum(m.amount_millimes) from aw_private.cash_movements m where m.cash_session_id=aw_private.cash_current_session(loc) and m.location_id=loc and m.kind='truck_fund_in'),0) else null end,
 'funded_today_millimes',case when loc is not null then coalesce((select sum(f.amount_millimes) from aw_private.truck_funds f where f.location_id=loc and f.status='approved' and (f.reviewed_at at time zone 'Africa/Tunis')::date=aw_private.finance_day()),0) else null end,
 'requests',coalesce((select jsonb_agg(to_jsonb(q) order by (q.status='pending') desc,q.created_at desc) from (select f.id,f.location_id,l.name location_name,f.amount_millimes,f.note,f.status,f.source,f.created_at,f.reviewed_at,f.review_note,f.cash_session_id from aw_private.truck_funds f join public.locations l on l.id=f.location_id where (loc is null or f.location_id=loc) and (f.status='pending' or f.created_at>=now()-interval '90 days') order by (f.status='pending') desc,f.created_at desc limit 300) q),'[]'::jsonb),
 'pending_count',(select count(*) from aw_private.truck_funds f where (loc is null or f.location_id=loc) and f.status='pending'));
end $$;

create or replace function aw_private.truck_fund_command(p_id uuid,p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); manager boolean:=aw_private.is_active_admin(); own uuid; loc uuid; v_session uuid; dep uuid; amt bigint; n text; target uuid; item aw_private.truck_funds%rowtype; old aw_private.truck_fund_commands%rowtype; outcome jsonb;
begin
 if actor is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'Accès refusé' using errcode='42501';end if;
 if not manager then own:=aw_private.stock_own_truck();if own is null then raise exception 'Camion non autorisé' using errcode='42501';end if;end if;
 if p_id is null or p_action is null or p_action not in ('request','direct','approve','reject') or jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Commande invalide' using errcode='22023';end if;
 if (p_action='request' and manager) or (p_action<>'request' and not manager) then raise exception 'Action non autorisée' using errcode='42501';end if;
 perform aw_private.stock_lock();
 select * into old from aw_private.truck_fund_commands where id=p_id;
 if found then
  if old.actor_id<>actor or old.action<>p_action or old.payload<>p_data then raise exception 'Identifiant déjà utilisé' using errcode='40001';end if;
  return old.result;
 end if;
 n:=btrim(coalesce(p_data->>'note',''));
 if char_length(n)>500 then raise exception 'Note trop longue' using errcode='22023';end if;
 if p_action in ('request','direct') then
  loc:=(p_data->>'location_id')::uuid;
  if loc is null or (not manager and loc is distinct from own) then raise exception 'Camion non autorisé' using errcode='42501';end if;
  if coalesce(p_data->>'amount_millimes','') !~ '^[0-9]{1,12}$' then raise exception 'Montant invalide' using errcode='22023';end if;
  amt:=(p_data->>'amount_millimes')::bigint;
  if amt<=0 then raise exception 'Montant positif requis' using errcode='22023';end if;
  target:=p_id;
 else
  target:=(p_data->>'fund_id')::uuid;
  select * into item from aw_private.truck_funds where id=target for update;
  if not found or item.status<>'pending' then raise exception 'Demande déjà traitée ou introuvable' using errcode='22023';end if;
  loc:=item.location_id;amt:=item.amount_millimes;
  if p_data->>'location_id' is distinct from loc::text then raise exception 'Camion non autorisé' using errcode='42501';end if;
  if p_action='reject' and n='' then raise exception 'Motif du refus requis' using errcode='22023';end if;
 end if;
 if p_action<>'reject' then
  if not exists(select 1 from public.locations l join public.trucks t on t.id=l.truck_id where l.id=loc and l.kind='truck' and l.active and t.active) then raise exception 'Camion inactif' using errcode='22023';end if;
  perform aw_private.cash_assert_session(loc,p_data);
  v_session:=aw_private.cash_current_session(loc);
  if p_action='approve' and item.cash_session_id is distinct from v_session then raise exception 'Demande d’une autre session : refusez-la et créez une nouvelle demande' using errcode='22023';end if;
 end if;
 if p_action in ('direct','approve') then
  dep:=aw_private.stock_depot();
  if amt>aw_private.commercial_cash(dep) then raise exception 'Liquidité centrale insuffisante (hors sommes réservées)' using errcode='22023';end if;
  -- One transfer ID, two signed entries. Both commit or neither does.
  insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note,cash_session_id)
  values(target,dep,actor,'truck_fund_out',-amt,'Fond de caisse · '||(select name from public.locations where id=loc),v_session),
        (target,loc,actor,'truck_fund_in',amt,'Fond de caisse · '||coalesce(nullif(n,''),nullif(item.note,''),'Transfert interne'),v_session);
 end if;
 if p_action in ('request','direct') then
  insert into aw_private.truck_funds(id,location_id,requested_by,amount_millimes,note,source,status,reviewed_by,reviewed_at,cash_session_id)
  values(target,loc,actor,amt,n,p_action,case when p_action='direct' then 'approved' else 'pending' end,case when p_action='direct' then actor end,case when p_action='direct' then clock_timestamp() end,v_session) returning * into item;
 else
  update aw_private.truck_funds set status=case when p_action='approve' then 'approved' else 'rejected' end,reviewed_at=clock_timestamp(),reviewed_by=actor,review_note=n where id=target returning * into item;
 end if;
 outcome:=jsonb_build_object('id',target,'status',item.status,'location_id',loc,'amount_millimes',amt);
 insert into aw_private.truck_fund_commands values(p_id,actor,p_action,p_data,outcome);
 return outcome;
end $$;
notify pgrst,'reload schema';
