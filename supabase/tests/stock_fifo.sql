-- Isolated AW development/QA only; all fixtures roll back (technical sequences may gap).
begin;
insert into auth.users(id,email) values ('4c000000-0000-4000-8000-000000000001','stock-admin@example.invalid'),('4c000000-0000-4000-8000-000000000002','stock-driver1@example.invalid'),('4c000000-0000-4000-8000-000000000003','stock-driver2@example.invalid'),('4c000000-0000-4000-8000-000000000004','stock-disabled@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values
('4c000000-0000-4000-8000-000000000001','stock_test_admin','Admin stock test','admin',true),
('4c000000-0000-4000-8000-000000000002','stock_test_driver1','Driver stock test 1','driver',true),
('4c000000-0000-4000-8000-000000000003','stock_test_driver2','Driver stock test 2','driver',true),
('4c000000-0000-4000-8000-000000000004','stock_test_disabled','Disabled stock test','admin',false);
insert into public.trucks(id,code,name) values ('4c100000-0000-4000-8000-000000000001','TEST-STOCK-01','Stock test truck 1'),('4c100000-0000-4000-8000-000000000002','TEST-STOCK-02','Stock test truck 2');
insert into public.locations(id,code,name,kind,truck_id) values
('4c200000-0000-4000-8000-000000000001','TEST-STOCK-01','Stock test truck 1','truck','4c100000-0000-4000-8000-000000000001'),
('4c200000-0000-4000-8000-000000000002','TEST-STOCK-02','Stock test truck 2','truck','4c100000-0000-4000-8000-000000000002');
insert into public.driver_assignments(driver_id,truck_id) values
('4c000000-0000-4000-8000-000000000002','4c100000-0000-4000-8000-000000000001'),
('4c000000-0000-4000-8000-000000000003','4c100000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"4c000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
insert into public.products(code,brand,name,size_ml,bottles_per_pack,sale_price_per_pack_millimes) values ('TEST-STOCK-P','Test','Test water',1500,6,4200);
insert into public.suppliers(code,name) values ('TEST-STOCK-S','Stock test supplier');
do $$
declare
  pid uuid:=(select id from public.products where code='TEST-STOCK-P'); sid uuid:=(select id from public.suppliers where code='TEST-STOCK-S');
  dep uuid:=(select id from public.locations where code='DEPOT'); tr uuid:=(select id from public.locations where code='TRANSIT');
  a uuid:='4c200000-0000-4000-8000-000000000001'; b uuid:='4c200000-0000-4000-8000-000000000002';
  i1 uuid:='4c300000-0000-4000-8000-000000000001'; i2 uuid:='4c300000-0000-4000-8000-000000000002';
  m1 uuid:='4c400000-0000-4000-8000-000000000001'; m2 uuid:='4c400000-0000-4000-8000-000000000002';
  m3 uuid:='4c400000-0000-4000-8000-000000000003'; m4 uuid:='4c400000-0000-4000-8000-000000000004';
  m5 uuid:='4c400000-0000-4000-8000-000000000005'; m6 uuid:='4c400000-0000-4000-8000-000000000006';
  m7 uuid:='4c400000-0000-4000-8000-000000000007'; m8 uuid:='4c400000-0000-4000-8000-000000000008';
  c1 uuid:='4c500000-0000-4000-8000-000000000001'; c2 uuid:='4c500000-0000-4000-8000-000000000002'; c3 uuid:='4c500000-0000-4000-8000-000000000003';
  d date:=(now() at time zone 'Africa/Tunis')::date; l1 uuid; l2 uuid; snap jsonb; rev bigint;
  one jsonb:=jsonb_build_array(jsonb_build_object('product_id',pid,'packs',1));
begin
  perform public.aw_save_purchase_draft(i1,null,sid,'STOCK-TEST-A',d-1,d-1,jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',60,'cost_basis','pack','unit_cost_millimes',3200)));
  perform public.aw_save_purchase_draft(i2,null,sid,'STOCK-TEST-B',d,d,jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',40,'cost_basis','bottle','unit_cost_millimes',575)));
  if exists(select 1 from public.stock_balances z join public.purchase_lots t on t.id=z.lot_id join public.purchase_lines l on l.id=t.purchase_line_id where l.product_id=pid) then raise exception 'draft creates stock'; end if;
  perform public.aw_transition_purchase(i1,1,'confirm'); perform public.aw_transition_purchase(i1,1,'confirm'); perform public.aw_transition_purchase(i2,1,'confirm');
  select t.id into l1 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=i1;
  select t.id into l2 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=i2;
  if (select packs from public.stock_balances where location_id=dep and lot_id=l1)<>60 or (select packs from public.stock_balances where location_id=dep and lot_id=l2)<>40 then raise exception 'receipt stock'; end if;
  begin update public.products set bottles_per_pack=12 where id=pid; raise exception 'packaging changed'; exception when invalid_parameter_value then null;end;
  -- Change actor, and verify driver cannot read purchase or other truck stock.
  perform set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000002',true);
  perform set_config('request.jwt.claims','{"sub":"4c000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":false}',true);
  snap:=public.aw_stock_overview();
  if snap->>'own'<>a::text or snap::text like '%unit_cost_millimes%' or exists(select 1 from jsonb_array_elements(snap->'balances') j where j->>'location_id'=b::text) or exists(select 1 from public.stock_balances) or exists(select 1 from public.purchase_lines) then raise exception 'driver data leaked'; end if;
  begin perform public.aw_stock_move(m1,'load',dep,b,one,'');raise exception 'other truck load';exception when insufficient_privilege then null;end;
  perform public.aw_stock_move(m1,'load',dep,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',70)),'');
  perform public.aw_stock_move(m1,'load',dep,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',70)),'');
  begin perform public.aw_stock_move(m1,'load',dep,a,one,'');raise exception 'changed replay';exception when serialization_failure then null;end;
  perform public.aw_stock_move(m2,'load',dep,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',10)),'extra');
  begin perform public.aw_stock_move(m3,'load',dep,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',21)),'');raise exception 'negative stock permitted';exception when invalid_parameter_value then null;end;
  perform public.aw_stock_move(m3,'return',a,dep,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',5)),'');
  perform public.aw_stock_move(m4,'transfer',a,b,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',65)),'');
  begin perform public.aw_stock_finish_transfer(m4,true);raise exception 'sender approves';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000001',true);
  snap:=public.aw_stock_overview();
  if (select packs from public.stock_balances where location_id=tr and lot_id=l1)<>55 or (select packs from public.stock_balances where location_id=tr and lot_id=l2)<>10
     or exists(select 1 from public.stock_balances where location_id=b and lot_id in(l1,l2) and packs>0)
     or (select packs from public.stock_balances where location_id=a and lot_id=l2)<>10 then raise exception 'FIFO or pending transit wrong';end if;
  perform set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000003',true);
  snap:=public.aw_stock_overview();
  if not exists(select 1 from jsonb_array_elements(snap->'documents') j where j->>'id'=m4::text and j->>'status'='pending') then raise exception 'recipient cannot see transfer';end if;
  perform public.aw_stock_finish_transfer(m4,true); perform public.aw_stock_finish_transfer(m4,true);
  perform public.aw_stock_move(m5,'transfer',b,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',7)),'');
  perform set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000002',true);
  perform public.aw_stock_finish_transfer(m5,false);
  perform public.aw_stock_finish_transfer(m5,false);
  snap:=public.aw_stock_overview();
  select (j->>'revision')::bigint into rev from jsonb_array_elements(snap->'balances') j where j->>'location_id'=a::text and j->>'product_id'=pid::text;
  perform public.aw_stock_submit_count(c1,a,pid,8,10,rev,'test shortage');
  begin perform public.aw_stock_review_count(c1,true);raise exception 'driver approves count';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000003',true);
  perform public.aw_stock_move(m6,'damage',b,null,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',2)),'breakage');
  perform set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000001',true);
  perform public.aw_stock_review_count(c1,true);perform public.aw_stock_review_count(c1,true);
  if (select packs from public.stock_balances where location_id=a and lot_id=l2)<>8 or (select packs from public.stock_balances where location_id=b and lot_id=l1)<>53 then raise exception 'damage/count incorrect';end if;
  snap:=public.aw_stock_overview();
  select (j->>'revision')::bigint into rev from jsonb_array_elements(snap->'balances') j where j->>'location_id'=a::text and j->>'product_id'=pid::text;
  perform public.aw_stock_submit_count(c2,a,pid,10,8,rev,'surplus');
  perform public.aw_stock_review_count(c2,true);
  if (select status from public.stock_counts where id=c2)<>'surplus' or (select packs from public.stock_balances where location_id=a and lot_id=l2)<>8 then raise exception 'invented surplus cost';end if;
  perform public.aw_stock_submit_count(c3,a,pid,8,8,rev,'stale');
  perform public.aw_stock_move(m7,'return',a,dep,one,'');
  perform public.aw_stock_move(m8,'load',dep,a,one,'');
  begin perform public.aw_stock_review_count(c3,true);raise exception 'stale count accepted';exception when serialization_failure then null;end;
  perform public.aw_stock_review_count(c3,false);
  if (select sum(packs) from public.stock_balances where lot_id in(l1,l2))<>96 or (select sum(packs) from public.stock_balances where location_id=tr and lot_id in(l1,l2))<>0 then raise exception 'stock conservation';end if;
  if not exists(select 1 from public.purchase_lines where invoice_id=i1 and unit_cost_millimes=3200 and cost_basis='pack')
     or not exists(select 1 from public.purchase_lines where invoice_id=i2 and unit_cost_millimes=575 and cost_basis='bottle') then raise exception 'cost changed';end if;
  if exists(select 1 from public.stock_balances z where z.lot_id in(l1,l2) and z.packs<>coalesce((select sum(case when e.to_id=z.location_id then e.packs else -e.packs end) from public.stock_entries e where e.lot_id=z.lot_id and (e.to_id=z.location_id or e.from_id=z.location_id)),0)) then raise exception 'journal/balance mismatch';end if;
  begin update public.stock_balances set packs=999 where location_id=a;raise exception 'direct admin update';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','4c000000-0000-4000-8000-000000000004',true);
do $$ begin
  begin perform public.aw_stock_overview();raise exception 'disabled read';exception when insufficient_privilege then null;end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform public.aw_stock_overview();raise exception 'anon read';exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
select 'PASS: receipt idempotence, FIFO two original costs, extra load, rollback insufficient stock, return, transfer transit/accept/reject retry, damage, count approval/surplus/stale, conservation and journal, RLS' result;
