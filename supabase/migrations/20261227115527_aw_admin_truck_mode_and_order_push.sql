-- Mission 12: explicit admin truck context; actual actor remains auth.uid().
create function aw_private.admin_truck_location(p_location uuid) returns uuid
language plpgsql stable security invoker set search_path='' as $$
begin
 if not aw_private.is_active_admin() or p_location is null or not exists(
  select 1 from public.locations l join public.trucks t on t.id=l.truck_id
  where l.id=p_location and l.kind='truck' and l.active and t.active)
 then raise exception 'Camion non autorisé' using errcode='42501';end if;
 return p_location;
end $$;
revoke all on function aw_private.admin_truck_location(uuid) from public,anon,authenticated,service_role;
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
create or replace function aw_private.admin_truck_commercial_overview(p_location uuid,p_customer uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare loc uuid:=aw_private.admin_truck_location(p_location); admin boolean:=false;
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
create or replace function aw_private.admin_truck_daily(p_location uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare loc uuid:=aw_private.admin_truck_location(p_location); day_start timestamptz:=date_trunc('day',now() at time zone 'Africa/Tunis') at time zone 'Africa/Tunis'; day_end timestamptz:=(date_trunc('day',now() at time zone 'Africa/Tunis')+interval '1 day') at time zone 'Africa/Tunis';
begin
 return jsonb_build_object('location_id',loc,'sales_count',(select count(*) from public.sales s where s.location_id=loc and s.status='confirmed' and s.created_at>=day_start and s.created_at<day_end),
 'sales_millimes',(select coalesce(sum(aw_private.commercial_net(s.id)),0) from public.sales s where s.location_id=loc and s.status='confirmed' and s.created_at>=day_start and s.created_at<day_end),
 'cash_millimes',(select coalesce(sum(e.amount_millimes),0) from public.sale_cash_entries e where e.location_id=loc and e.created_at>=day_start and e.created_at<day_end),
 'packs',(select coalesce(sum(packs),0) from public.stock_balances where location_id=loc));
end $$;
create or replace function aw_private.finance_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); own uuid; admin boolean; dep uuid; scoped boolean;
 loc uuid; payer uuid; amount bigint; expected bigint; actual bigint; category text; note text; day date:=aw_private.finance_day();
 expense aw_private.vehicle_expenses%rowtype; closing aw_private.cash_closures%rowtype; request aw_private.finance_requests%rowtype;
 result jsonb; starts date; expires date; approved boolean; posted boolean; odometer integer;
begin
 perform aw_private.stock_lock();
 own:=aw_private.commercial_location(); admin:=aw_private.is_active_admin();dep:=aw_private.stock_depot();
 scoped:=p_data ? 'truck_mode_location_id';
 if scoped then
  own:=aw_private.admin_truck_location((p_data->>'truck_mode_location_id')::uuid);
  if p_action not in ('expense','document','close') or (p_data->>'location_id')::uuid is distinct from own then raise exception 'Camion non autorisé' using errcode='42501'; end if;
 end if;
 if actor is null or p_id is null or p_action is null or p_action not in ('expense','review_expense','document','close','review_close','fund') or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid finance request' using errcode='22023';end if;
 select * into request from aw_private.finance_requests where id=p_id;
 if found then
 if request.actor_id=actor and request.action=p_action and request.payload=p_data then return request.result;end if;
 raise exception 'Request id already used' using errcode='40001';end if;
 note:=btrim(coalesce(p_data->>'note',''));if char_length(note)>500 then raise exception 'Note too long' using errcode='22023';end if;
 if p_action in ('expense','document','close') then
 loc:=(p_data->>'location_id')::uuid;
 if loc is null or (not admin and loc<>own) or not exists(select 1 from public.locations l where l.id=loc and l.kind='truck' and l.active) then raise exception 'Camion non autorisé' using errcode='42501';end if;
 end if;
 if p_action='expense' then
 perform aw_private.finance_assert_open(loc);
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
 expected:=aw_private.commercial_cash(loc);
 actual:=aw_private.finance_amount(p_data->>'declared_millimes',true);
 if expected<0 or expected<>aw_private.finance_amount(p_data->>'expected_millimes',true) then raise exception 'Solde modifié : actualisez' using errcode='40001';end if;
 if actual<>expected and note='' then raise exception 'Expliquez l’écart de caisse' using errcode='22023';end if;
 insert into aw_private.cash_closures(id,location_id,actor_id,day,expected_millimes,declared_millimes,note,snapshot) values(p_id,loc,actor,day,expected,actual,note,aw_private.finance_metrics(loc,day));
 -- Reserve the whole theoretical balance, never credit the depot until receipt is confirmed.
 if expected>0 then insert into aw_private.cash_movements values(p_id,loc,actor,'handover_out',-expected,note,clock_timestamp());end if;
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

revoke all on function aw_private.admin_truck_commercial_overview(uuid,uuid),aw_private.admin_truck_daily(uuid) from public,anon,authenticated,service_role;
grant execute on function aw_private.admin_truck_commercial_overview(uuid,uuid),aw_private.admin_truck_daily(uuid) to authenticated;
create function public.aw_admin_truck_commercial_overview(p_location uuid,p_customer uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.admin_truck_commercial_overview(p_location,p_customer)$$;
create function public.aw_admin_truck_daily(p_location uuid) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.admin_truck_daily(p_location)$$;
revoke all on function public.aw_admin_truck_commercial_overview(uuid,uuid),public.aw_admin_truck_daily(uuid) from public,anon,authenticated,service_role;
grant execute on function public.aw_admin_truck_commercial_overview(uuid,uuid),public.aw_admin_truck_daily(uuid) to authenticated;
notify pgrst,'reload schema';
-- Web order push: reuse existing admin browser subscriptions and VAPID config.
create table aw_private.order_push_deliveries(
 id uuid primary key default gen_random_uuid(),
 endpoint text not null references aw_private.push_subscriptions(endpoint) on delete cascade,
 order_id uuid not null references public.website_orders(id) on delete cascade,
 attempted_at timestamptz not null default clock_timestamp(),
 sent_at timestamptz,
 unique(endpoint,order_id)
);
alter table aw_private.order_push_deliveries enable row level security;
revoke all on aw_private.order_push_deliveries from public,anon,authenticated,service_role;
create index order_push_order_idx on aw_private.order_push_deliveries(order_id);
create function aw_private.order_push_claim(p_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare secret text; key_pub text; key_priv text; jobs jsonb;
begin
 select decrypted_secret into secret from vault.decrypted_secrets where name='aw_push_cron_token';
 if secret is null or p_token is distinct from secret then raise exception 'Unauthorized' using errcode='42501';end if;
 select decrypted_secret into key_pub from vault.decrypted_secrets where name='aw_push_public_key';
 select decrypted_secret into key_priv from vault.decrypted_secrets where name='aw_push_private_key';
 if key_pub is null or key_priv is null then raise exception 'Push not configured';end if;
 with due as (
  select o.id order_id,s.endpoint from public.website_orders o
  join aw_private.push_subscriptions s on o.created_at>=s.updated_at
  join public.profiles p on p.user_id=s.actor_id and p.active and p.role='admin'
  left join aw_private.order_push_deliveries d on d.order_id=o.id and d.endpoint=s.endpoint
  where o.status='pending' and o.created_at>=now()-interval '24 hours'
  and (d.id is null or (d.sent_at is null and d.attempted_at<now()-interval '2 minutes'))
  order by o.created_at,s.endpoint limit 20
 ), queued as (
  insert into aw_private.order_push_deliveries(endpoint,order_id)
  select endpoint,order_id from due
  on conflict(endpoint,order_id) do update set attempted_at=clock_timestamp()
  where aw_private.order_push_deliveries.sent_at is null and aw_private.order_push_deliveries.attempted_at<clock_timestamp()-interval '2 minutes'
  returning id,endpoint,order_id
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'order_id',q.order_id,'endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth_secret)),'[]'::jsonb)
 into jobs from queued q join aw_private.push_subscriptions s on s.endpoint=q.endpoint;
 return jsonb_build_object('public_key',key_pub,'private_key',key_priv,'jobs',jobs);
end $$;
create function aw_private.order_push_ack(p_id uuid,p_status integer) returns void
language plpgsql security definer set search_path='' as $$
begin
 if p_status>=200 and p_status<300 then update aw_private.order_push_deliveries set sent_at=clock_timestamp() where id=p_id;
 elsif p_status in (404,410) then delete from aw_private.push_subscriptions where endpoint=(select endpoint from aw_private.order_push_deliveries where id=p_id);end if;
end $$;
-- Only invoke the worker if at least one eligible pending delivery exists.
create function aw_private.order_push_tick() returns bigint
language plpgsql security definer set search_path='' as $$
declare token text; endpoint text; req bigint;
begin
 if not exists(select 1 from public.website_orders o
 join aw_private.push_subscriptions s on o.created_at>=s.updated_at
 join public.profiles p on p.user_id=s.actor_id and p.active and p.role='admin'
 left join aw_private.order_push_deliveries d on d.order_id=o.id and d.endpoint=s.endpoint
 where o.status='pending' and o.created_at>=now()-interval '24 hours'
 and (d.id is null or (d.sent_at is null and d.attempted_at<now()-interval '2 minutes'))) then return null; end if;
 select decrypted_secret into token from vault.decrypted_secrets where name='aw_push_cron_token';
 select regexp_replace(decrypted_secret,'aw-vehicle-reminders/?$','aw-order-alerts') into endpoint from vault.decrypted_secrets where name='aw_push_function_url';
 if token is null or endpoint is null or endpoint !~ '/aw-order-alerts$' then return null;end if;
 select net.http_post(url:=endpoint,headers:=jsonb_build_object('Content-Type','application/json','x-aw-cron-token',token),body:='{}'::jsonb,timeout_milliseconds:=30000) into req;
 return req;
end $$;
revoke all on function aw_private.order_push_claim(text),aw_private.order_push_ack(uuid,integer),aw_private.order_push_tick() from public,anon,authenticated,service_role;
grant execute on function aw_private.order_push_claim(text),aw_private.order_push_ack(uuid,integer) to service_role;
create function public.aw_order_push_claim(p_token text) returns jsonb language sql security invoker set search_path='' as $$select aw_private.order_push_claim(p_token)$$;
create function public.aw_order_push_ack(p_id uuid,p_status integer) returns void language sql security invoker set search_path='' as $$select aw_private.order_push_ack(p_id,p_status)$$;
revoke all on function public.aw_order_push_claim(text),public.aw_order_push_ack(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.aw_order_push_claim(text),public.aw_order_push_ack(uuid,integer) to service_role;
-- No checkout dependency: worker failures cannot prevent order placement.
select cron.schedule('aw-order-alerts','* * * * *','select aw_private.order_push_tick();');
notify pgrst,'reload schema';
