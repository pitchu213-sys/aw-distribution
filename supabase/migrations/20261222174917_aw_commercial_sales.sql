-- Mission 05: transactional sales, exact FIFO costs and shared customer credit.
alter table public.products add column offer1_pack_millimes bigint check (offer1_pack_millimes between 1 and 999999999999999),
 add column offer2_pack_millimes bigint check (offer2_pack_millimes between 1 and 999999999999999);
grant insert(offer1_pack_millimes,offer2_pack_millimes),update(offer1_pack_millimes,offer2_pack_millimes) on public.products to authenticated;
alter table public.stock_documents drop constraint stock_documents_kind_check;
alter table public.stock_documents add check(kind in ('receipt','load','return','transfer','damage','inventory','sale','sale_return','sale_void'));
alter table public.stock_entries drop constraint stock_entries_phase_check;
alter table public.stock_entries add check(phase in ('receipt','move','send','receive','reject','damage','inventory','sale','sale_return','sale_void'));
create table public.customers (
 id uuid primary key, name text not null check(char_length(name) between 1 and 120),
 phone text not null default '' check(char_length(phone)<=40), address text not null default '' check(char_length(address)<=300),
 fiscal_id text not null default '' check(char_length(fiscal_id)<=60),
 created_by uuid not null references public.profiles(user_id), created_at timestamptz not null default now()
);
create index aw_customer_name_idx on public.customers(lower(name));
create index aw_customer_creator_idx on public.customers(created_by);
create table public.sales (
 id uuid primary key references public.stock_documents(id),
 number bigint generated always as identity unique,
 customer_id uuid not null references public.customers(id),
 customer_snapshot jsonb not null,
 location_id uuid not null references public.locations(id),
 actor_id uuid not null references public.profiles(user_id),
 total_millimes bigint not null check(total_millimes between 1 and 9007199254740991),
 initial_paid_millimes bigint not null check(initial_paid_millimes between 0 and total_millimes),
 status text not null default 'confirmed' check(status in ('confirmed','cancelled')),
 created_at timestamptz not null default now(),
 cancelled_at timestamptz, cancelled_by uuid references public.profiles(user_id), cancel_reason text,
 check((status='cancelled')=(cancelled_at is not null and cancelled_by is not null and cancel_reason is not null))
);
create index aw_sales_customer_idx on public.sales(customer_id,number);
create index aw_sales_location_idx on public.sales(location_id,number desc);
create index aw_sales_actor_idx on public.sales(actor_id);
create index aw_sales_cancel_actor_idx on public.sales(cancelled_by);
create table public.sale_lines (
 sale_id uuid not null references public.sales(id), product_id uuid not null references public.products(id),
 designation text not null, packs integer not null check(packs between 1 and 100000),
 tier text not null check(tier in ('normal','offer1','offer2')),
 unit_millimes bigint not null check(unit_millimes>0),
 primary key(sale_id,product_id)
);
create index aw_sale_line_product_idx on public.sale_lines(product_id);
create table public.sale_returns (
 id uuid primary key references public.stock_documents(id), sale_id uuid not null references public.sales(id),
 location_id uuid not null references public.locations(id), actor_id uuid not null references public.profiles(user_id),
 amount_millimes bigint not null check(amount_millimes>0), refund_millimes bigint not null check(refund_millimes>=0),
 kind text not null check(kind in ('return','void')), note text not null check(char_length(note) between 1 and 300),
 created_at timestamptz not null default now()
);
create index aw_sale_return_sale_idx on public.sale_returns(sale_id);
create index aw_sale_return_location_idx on public.sale_returns(location_id);
create index aw_sale_return_actor_idx on public.sale_returns(actor_id);
-- Immutable entries: one amount per invoice allocated by payment/return operation.
create table public.sale_cash_entries (
 id bigint generated always as identity primary key, request_id uuid not null,
 sale_id uuid not null references public.sales(id), location_id uuid not null references public.locations(id),
 actor_id uuid not null references public.profiles(user_id),
 kind text not null check(kind in ('sale_payment','collection','refund','void_refund')),
 amount_millimes bigint not null check(amount_millimes<>0 and abs(amount_millimes)<=9007199254740991),
 created_at timestamptz not null default now(),
 unique(request_id,sale_id),
 check((kind in ('sale_payment','collection'))=(amount_millimes>0))
);
create index aw_cash_sale_idx on public.sale_cash_entries(sale_id);
create index aw_cash_loc_idx on public.sale_cash_entries(location_id,created_at);
create index aw_cash_actor_idx on public.sale_cash_entries(actor_id);
create table aw_private.commercial_requests(
 id uuid primary key, actor_id uuid not null references public.profiles(user_id),
 action text not null, payload jsonb not null, result jsonb not null, created_at timestamptz not null default now()
);
create index commercial_request_actor_idx on aw_private.commercial_requests(actor_id);
alter table public.customers enable row level security;
alter table public.sales enable row level security;
alter table public.sale_lines enable row level security;
alter table public.sale_returns enable row level security;
alter table public.sale_cash_entries enable row level security;
alter table aw_private.commercial_requests enable row level security;
revoke all on public.customers,public.sales,public.sale_lines,public.sale_returns,public.sale_cash_entries,aw_private.commercial_requests from public,anon,authenticated,service_role;
grant select on public.customers,public.sales,public.sale_lines,public.sale_returns,public.sale_cash_entries to authenticated;
revoke all on sequence public.sales_number_seq,public.sale_cash_entries_id_seq from public,anon,authenticated,service_role;
create policy aw_customer_admin on public.customers for select to authenticated using ((select aw_private.is_active_admin()));
create policy aw_sales_admin on public.sales for select to authenticated using ((select aw_private.is_active_admin()));
create policy aw_lines_admin on public.sale_lines for select to authenticated using ((select aw_private.is_active_admin()));
create policy aw_returns_admin on public.sale_returns for select to authenticated using ((select aw_private.is_active_admin()));
create policy aw_cash_admin on public.sale_cash_entries for select to authenticated using ((select aw_private.is_active_admin()));

create function aw_private.commercial_location() returns uuid language plpgsql stable security invoker set search_path='' as $$
declare loc uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required' using errcode='42501';end if;
 if aw_private.is_active_admin() then return aw_private.stock_depot();end if;
 loc:=aw_private.stock_own_truck();
 if loc is null then raise exception 'No active commercial assignment' using errcode='42501';end if;
 return loc;
end $$;
create function aw_private.commercial_paid(p_sale uuid) returns bigint language sql stable security invoker set search_path='' as $$
 select coalesce(sum(amount_millimes),0)::bigint from public.sale_cash_entries where sale_id=p_sale;
$$;
create function aw_private.commercial_net(p_sale uuid) returns bigint language sql stable security invoker set search_path='' as $$
 select case when s.status='cancelled' then 0 else s.total_millimes-coalesce((select sum(r.amount_millimes) from public.sale_returns r where r.sale_id=s.id),0) end::bigint from public.sales s where s.id=p_sale;
$$;
create function aw_private.commercial_debt(p_customer uuid) returns bigint language sql stable security invoker set search_path='' as $$
 select coalesce(sum(aw_private.commercial_net(s.id)-aw_private.commercial_paid(s.id)),0)::bigint from public.sales s where s.customer_id=p_customer;
$$;
create function aw_private.commercial_cash(p_location uuid) returns bigint language sql stable security invoker set search_path='' as $$
 select coalesce(sum(amount_millimes),0)::bigint from public.sale_cash_entries where location_id=p_location;
$$;
-- Original lot allocation, less all prior returns (including damaged goods).
create function aw_private.commercial_allocations(p_sale uuid)
returns table(lot_id uuid,lot_number bigint,product_id uuid,designation text,sold bigint,remaining bigint,unit_millimes bigint,cost_pack bigint)
language sql stable security invoker set search_path='' as $$
 select e.lot_id,t.lot_number,l.product_id,l.designation,e.packs,
 e.packs-coalesce((select sum(re.packs) from public.sale_returns sr join public.stock_entries re on re.document_id=sr.id where sr.sale_id=p_sale and re.lot_id=e.lot_id and re.phase in ('sale_return','sale_void')),0)::bigint,
 l.unit_millimes, pl.unit_cost_millimes*case when pl.cost_basis='bottle' then pl.bottles_per_pack else 1 end
 from public.stock_entries e join public.purchase_lots t on t.id=e.lot_id join public.purchase_lines pl on pl.id=t.purchase_line_id
 join public.sale_lines l on l.sale_id=p_sale and l.product_id=pl.product_id
 where e.document_id=p_sale and e.phase='sale';
$$;

create function aw_private.commercial_command(p_id uuid,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); loc uuid; admin boolean; req aw_private.commercial_requests%rowtype;
 cid uuid; sid uuid; sale public.sales%rowtype; pr public.products%rowtype; q record; a record;
 line jsonb; lines jsonb; n integer; damaged integer; tier text; price bigint; expected bigint;
 total bigint:=0; paid bigint; remaining bigint; part bigint; refund bigint:=0; note text;
 result jsonb; old_balance bigint; cash_loc uuid; rest bigint; cnt integer;
begin
 perform aw_private.stock_lock();
 loc:=aw_private.commercial_location();admin:=aw_private.is_active_admin();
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
  sid:=(p_data->>'sale_id')::uuid;
  select * into sale from public.sales where id=sid for update;
  if not found or (not admin and sale.location_id<>loc) then raise exception 'Sale forbidden' using errcode='42501';end if;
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

create function aw_private.commercial_overview(p_customer uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare loc uuid:=aw_private.commercial_location(); admin boolean:=aw_private.is_active_admin();
begin
 return jsonb_build_object('location_id',loc,'admin',admin,
 'location_name',(select name from public.locations where id=loc),
 'customers',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'phone',c.phone,'address',c.address,'fiscal_id',c.fiscal_id,'debt_millimes',aw_private.commercial_debt(c.id)) order by lower(c.name),c.id) from public.customers c),'[]'::jsonb),
 'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'brand',p.brand,'code',p.code,'packs',aw_private.stock_quantity(loc,p.id),'normal',p.sale_price_per_pack_millimes,'offer1',p.offer1_pack_millimes,'offer2',p.offer2_pack_millimes) order by p.code) from public.products p where p.active),'[]'::jsonb),
 'sales',coalesce((select jsonb_agg(to_jsonb(q) order by q.number desc) from (
 select s.id,s.number,s.customer_id,s.customer_snapshot->>'name' customer_name,s.location_id,lo.name location_name,s.created_at,s.status,s.cancel_reason,
 s.total_millimes,s.initial_paid_millimes,aw_private.commercial_net(s.id) net_millimes,aw_private.commercial_paid(s.id) paid_millimes,
 aw_private.commercial_net(s.id)-aw_private.commercial_paid(s.id) debt_millimes,
 (s.status='confirmed' and (admin or (not exists(select 1 from public.sale_returns where sale_id=s.id) and not exists(select 1 from public.sale_cash_entries where sale_id=s.id and kind='collection')))) can_void,
 case when admin then aw_private.commercial_net(s.id)-coalesce((select sum((a.remaining+coalesce((select sum(e.packs) from public.sale_returns r join public.stock_entries e on e.document_id=r.id where r.sale_id=s.id and e.lot_id=a.lot_id and e.phase='damage'),0))*a.cost_pack) from aw_private.commercial_allocations(s.id) a),0) else null end margin_millimes,
 coalesce((select jsonb_agg(jsonb_build_object('product_id',l.product_id,'designation',l.designation,'packs',l.packs,'tier',l.tier,'unit_millimes',l.unit_millimes) order by l.designation) from public.sale_lines l where l.sale_id=s.id),'[]'::jsonb) lines,
 coalesce((select jsonb_agg(jsonb_build_object('lot_id',a.lot_id,'lot_number',a.lot_number,'designation',a.designation,'sold',a.sold,'remaining',a.remaining,'unit_millimes',a.unit_millimes) order by a.lot_number) from aw_private.commercial_allocations(s.id) a),'[]'::jsonb) allocations,
 coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'amount_millimes',r.amount_millimes,'refund_millimes',r.refund_millimes,'note',r.note,'created_at',r.created_at) order by r.created_at) from public.sale_returns r where r.sale_id=s.id),'[]'::jsonb) returns
 from public.sales s join public.locations lo on lo.id=s.location_id where (admin or s.location_id=loc) and (p_customer is null or s.customer_id=p_customer) order by s.number desc limit 300
 ) q),'[]'::jsonb),
 'cash',coalesce((select jsonb_agg(jsonb_build_object('location_id',l.id,'name',l.name,'net_millimes',aw_private.commercial_cash(l.id)) order by l.code) from public.locations l where l.kind in ('depot','truck') and l.active and (admin or l.id=loc)),'[]'::jsonb),
 'receipts',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
 select e.request_id,e.kind,e.location_id,lo.name location_name,p.display_name actor_name,s.customer_id,c.name customer_name,sum(e.amount_millimes)::bigint amount_millimes,min(e.created_at) created_at
 from public.sale_cash_entries e join public.sales s on s.id=e.sale_id join public.customers c on c.id=s.customer_id join public.locations lo on lo.id=e.location_id join public.profiles p on p.user_id=e.actor_id
 where (admin or e.location_id=loc) and (p_customer is null or s.customer_id=p_customer)
 group by e.request_id,e.kind,e.location_id,lo.name,p.display_name,s.customer_id,c.name order by min(e.created_at) desc limit 300
 ) q),'[]'::jsonb));
end $$;
revoke all on function aw_private.commercial_location(),aw_private.commercial_paid(uuid),aw_private.commercial_net(uuid),aw_private.commercial_debt(uuid),aw_private.commercial_cash(uuid),aw_private.commercial_allocations(uuid) from public,anon,authenticated,service_role;
revoke all on function aw_private.commercial_command(uuid,text,jsonb),aw_private.commercial_overview(uuid) from public,anon,authenticated,service_role;
grant execute on function aw_private.commercial_command(uuid,text,jsonb),aw_private.commercial_overview(uuid) to authenticated;
create function public.aw_commercial_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$ select aw_private.commercial_command(p_id,p_action,p_data); $$;
create function public.aw_commercial_overview(p_customer uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$ select aw_private.commercial_overview(p_customer); $$;
revoke all on function public.aw_commercial_command(uuid,text,jsonb),public.aw_commercial_overview(uuid) from public,anon,authenticated,service_role;
grant execute on function public.aw_commercial_command(uuid,text,jsonb),public.aw_commercial_overview(uuid) to authenticated;
notify pgrst,'reload schema';

-- Avoid double-counting damaged returned packs in movement summary.
create or replace function aw_private.stock_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_admin boolean:=aw_private.is_active_admin();v_own uuid;v_depot uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  v_own:=aw_private.stock_own_truck();v_depot:=aw_private.stock_depot();
  if not v_admin and v_own is null then raise exception 'No assignment' using errcode='42501'; end if;
  return jsonb_build_object(
    'admin',v_admin,'own',v_own,'depot',v_depot,
    'locations',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'code',code,'kind',kind) order by code) from public.locations where active and (v_admin or kind in ('truck','depot'))),'[]'::jsonb),
    'products',coalesce((select jsonb_agg(jsonb_build_object('id',id,'code',code,'name',name,'brand',brand,'bottles_per_pack',bottles_per_pack,'active',active) order by code) from public.products),'[]'::jsonb),
    'balances',coalesce((select jsonb_agg(to_jsonb(q)) from (
      select b.location_id,l.product_id,sum(b.packs)::bigint packs,aw_private.stock_revision(b.location_id,l.product_id) revision
      from public.stock_balances b join public.purchase_lots t on t.id=b.lot_id join public.purchase_lines l on l.id=t.purchase_line_id
      where v_admin or b.location_id in (v_own,v_depot) group by b.location_id,l.product_id) q),'[]'::jsonb),
    'documents',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
      select d.id,d.kind,d.status,d.source_id,d.destination_id,d.created_at,d.note,
        coalesce((select jsonb_agg(jsonb_build_object('lot_number',t.lot_number,'product_id',l.product_id,'packs',e.packs) order by t.received_on,t.lot_number)
         from public.stock_entries e join public.purchase_lots t on t.id=e.lot_id join public.purchase_lines l on l.id=t.purchase_line_id where e.document_id=d.id and e.phase not in ('receive','reject') and not(d.kind='sale_return' and e.phase='damage')),'[]'::jsonb) allocations
      from public.stock_documents d where v_admin or d.source_id=v_own or d.destination_id=v_own
      order by (d.status='pending') desc,d.created_at desc limit 300) q),'[]'::jsonb),
    'counts',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
      select id,location_id,product_id,expected_packs,counted_packs,status,note,created_at from public.stock_counts where v_admin or location_id=v_own
      order by (status='submitted') desc,created_at desc limit 200) q),'[]'::jsonb)
  );
end $$;

