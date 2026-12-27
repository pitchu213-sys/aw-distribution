-- Isolated AW development/QA only; all fixtures roll back (technical sequences may gap).
begin;
insert into auth.users(id,email) values ('5d000000-0000-4000-8000-000000000001','sale-admin@example.invalid'),('5d000000-0000-4000-8000-000000000002','sale-driver1@example.invalid'),('5d000000-0000-4000-8000-000000000003','sale-driver2@example.invalid'),('5d000000-0000-4000-8000-000000000004','sale-disabled@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values
('5d000000-0000-4000-8000-000000000001','sale_test_admin','Admin stock test','admin',true),
('5d000000-0000-4000-8000-000000000002','sale_test_driver1','Driver stock test 1','driver',true),
('5d000000-0000-4000-8000-000000000003','sale_test_driver2','Driver stock test 2','driver',true),
('5d000000-0000-4000-8000-000000000004','sale_test_disabled','Disabled stock test','admin',false);
insert into public.trucks(id,code,name) values ('5d100000-0000-4000-8000-000000000001','TEST-SALE-01','Sale test truck 1'),('5d100000-0000-4000-8000-000000000002','TEST-SALE-02','Sale test truck 2');
insert into public.locations(id,code,name,kind,truck_id) values
('5d200000-0000-4000-8000-000000000001','TEST-SALE-01','Sale test truck 1','truck','5d100000-0000-4000-8000-000000000001'),
('5d200000-0000-4000-8000-000000000002','TEST-SALE-02','Sale test truck 2','truck','5d100000-0000-4000-8000-000000000002');
insert into public.driver_assignments(driver_id,truck_id) values
('5d000000-0000-4000-8000-000000000002','5d100000-0000-4000-8000-000000000001'),
('5d000000-0000-4000-8000-000000000003','5d100000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"5d000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
insert into public.products(code,brand,name,size_ml,bottles_per_pack,sale_price_per_pack_millimes,offer1_pack_millimes,offer2_pack_millimes) values ('TEST-SALE-P','Test','Test water',1500,6,3000,2500,2200);
insert into public.suppliers(code,name) values ('TEST-SALE-S','Sale test supplier');
do $$
declare
 pid uuid:=(select id from public.products where code='TEST-SALE-P'); sid uuid:=(select id from public.suppliers where code='TEST-SALE-S');
 dep uuid:=(select id from public.locations where code='DEPOT');
 a uuid:='5d200000-0000-4000-8000-000000000001'; b uuid:='5d200000-0000-4000-8000-000000000002';
 i1 uuid:=gen_random_uuid();i2 uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); s1 uuid:=gen_random_uuid(); s2 uuid:=gen_random_uuid();s3 uuid:=gen_random_uuid();
 collect1 uuid:=gen_random_uuid();r1 uuid:=gen_random_uuid();r2 uuid:=gen_random_uuid();v1 uuid:=gen_random_uuid();l1 uuid;l2 uuid;
 session_a uuid:=gen_random_uuid(); session_b uuid:=gen_random_uuid();
 d date:=(now() at time zone 'Africa/Tunis')::date; payload jsonb; snap jsonb; sale jsonb;
begin
 perform public.aw_finance_command(session_a,'open',jsonb_build_object('location_id',a));
 perform public.aw_finance_command(session_b,'open',jsonb_build_object('location_id',b));
 perform public.aw_save_purchase_draft(i1,null,sid,'SALE-QA-A',d-1,d-1,jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',5,'cost_basis','pack','unit_cost_millimes',1000)));
 perform public.aw_save_purchase_draft(i2,null,sid,'SALE-QA-B',d,d,jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',15,'cost_basis','bottle','unit_cost_millimes',300)));
 perform public.aw_transition_purchase(i1,1,'confirm');perform public.aw_transition_purchase(i2,1,'confirm');
 select t.id into l1 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=i1;
 select t.id into l2 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=i2;
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000002',true);
 perform public.aw_stock_move(gen_random_uuid(),'load',dep,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',10)),'');
 perform public.aw_commercial_command(c,'customer','{"name":"Commercial QA Customer","phone":"00000000"}');
 perform public.aw_commercial_command(c,'customer','{"name":"Commercial QA Customer","phone":"00000000"}');
 begin perform public.aw_commercial_command(gen_random_uuid(),'customer','{"name":"Commercial QA Customer","phone":"00000000"}');raise exception 'duplicate customer accepted';exception when unique_violation then null;end;
 payload:=jsonb_build_object('location_id',a,'customer_id',c,'paid_millimes',5000,'lines',jsonb_build_array(jsonb_build_object('product_id',pid,'packs',8,'tier','offer1','unit_millimes',2500)));
 begin perform public.aw_commercial_command(gen_random_uuid(),'sale',jsonb_set(payload,'{lines,0,unit_millimes}','1'));raise exception 'forged price accepted';exception when serialization_failure then null;end;
 begin perform public.aw_commercial_command(gen_random_uuid(),'sale',jsonb_set(payload,'{lines,0,packs}','11'));raise exception 'insufficient sale accepted';exception when invalid_parameter_value then null;end;
 perform public.aw_commercial_command(s1,'sale',payload);perform public.aw_commercial_command(s1,'sale',payload);
 begin perform public.aw_commercial_command(s1,'sale',jsonb_set(payload,'{paid_millimes}','4000'));raise exception 'changed replay accepted';exception when serialization_failure then null;end;
 snap:=public.aw_commercial_overview(c);
 if (snap->'sales'->0->>'total_millimes')::bigint<>20000 or (snap->'sales'->0->>'debt_millimes')::bigint<>15000 or snap->'sales'->0->>'margin_millimes' is not null or exists(select 1 from public.sales) or snap::text like '%cost_pack%' then raise exception 'driver totals or privacy';end if;
 if (select (j->>'remaining')::bigint from jsonb_array_elements(snap->'sales'->0->'allocations') j where j->>'lot_id'=l1::text)<>5 then raise exception 'FIFO sale allocation';end if;
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000001',true);
 snap:=public.aw_commercial_overview(c);
 if (snap->'sales'->0->>'margin_millimes')::bigint<>9600 then raise exception 'original lot cost incorrect';end if;
 perform public.aw_commercial_command(s2,'sale',jsonb_build_object('location_id',dep,'customer_id',c,'paid_millimes',0,'lines',jsonb_build_array(jsonb_build_object('product_id',pid,'packs',2,'tier','normal','unit_millimes',3000))));
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000003',true);
 snap:=public.aw_commercial_overview(c);
 if jsonb_array_length(snap->'sales')<>0 or not exists(select 1 from jsonb_array_elements(snap->'customers') j where j->>'id'=c::text and (j->>'debt_millimes')::bigint=21000) then raise exception 'cross-truck scope or shared debt';end if;
 begin perform public.aw_commercial_command(gen_random_uuid(),'void',jsonb_build_object('sale_id',s1,'note','wrong truck','refund_millimes',5000));raise exception 'cross truck void';exception when insufficient_privilege then null;end;
 payload:=jsonb_build_object('location_id',b,'customer_id',c,'paid_millimes',6000);
 perform public.aw_commercial_command(collect1,'collect',payload);perform public.aw_commercial_command(collect1,'collect',payload);
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000002',true);
 begin perform public.aw_commercial_command(gen_random_uuid(),'void',jsonb_build_object('sale_id',s1,'note','linked collection','refund_millimes',11000));raise exception 'driver void after payment';exception when insufficient_privilege then null;end;
 payload:=jsonb_build_object('sale_id',s1,'note','two packs, one damaged','refund_millimes',0,'lines',jsonb_build_array(jsonb_build_object('lot_id',l1,'packs',2,'damaged_packs',1)));
 perform public.aw_commercial_command(r1,'return',payload);perform public.aw_commercial_command(r1,'return',payload);
 begin perform public.aw_commercial_command(gen_random_uuid(),'return',jsonb_set(payload,'{lines,0,packs}','4'));raise exception 'excess lot return';exception when invalid_parameter_value then null;end;
 payload:=jsonb_build_object('sale_id',s1,'note','return remaining lot 2','refund_millimes',3500,'lines',jsonb_build_array(jsonb_build_object('lot_id',l2,'packs',3,'damaged_packs',0)));
 begin perform public.aw_commercial_command(gen_random_uuid(),'return',jsonb_set(payload,'{refund_millimes}','0'));raise exception 'wrong refund accepted';exception when serialization_failure then null;end;
 perform public.aw_commercial_command(r2,'return',payload);
 perform public.aw_commercial_command(s3,'sale',jsonb_build_object('location_id',a,'customer_id',c,'paid_millimes',2200,'lines',jsonb_build_array(jsonb_build_object('product_id',pid,'packs',1,'tier','offer2','unit_millimes',2200))));
 payload:=jsonb_build_object('sale_id',s3,'note','entry error, goods recovered','refund_millimes',2200);
 perform public.aw_commercial_command(v1,'void',payload);perform public.aw_commercial_command(v1,'void',payload);
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000001',true);
 snap:=public.aw_commercial_overview(c);
 select j into sale from jsonb_array_elements(snap->'sales') j where j->>'id'=s1::text;
 if (sale->>'net_millimes')::bigint<>7500 or (sale->>'paid_millimes')::bigint<>7500 or (sale->>'margin_millimes')::bigint<>3500 then raise exception 'return/refund/margin incorrect: %',sale;end if;
 if not exists(select 1 from public.sales where id=s3 and status='cancelled') then raise exception 'void history lost';end if;
 if not exists(select 1 from jsonb_array_elements(snap->'customers') j where j->>'id'=c::text and (j->>'debt_millimes')::bigint=6000) then raise exception 'shared account mismatch';end if;
 if (select sum(packs) from public.stock_balances where lot_id in(l1,l2))<>14 then raise exception 'stock conservation mismatch';end if;
 if (select sum(amount_millimes) from public.sale_cash_entries where location_id=a)<>1500 or (select sum(amount_millimes) from public.sale_cash_entries where location_id=b)<>6000 then raise exception 'cash wrong location';end if;
 if exists(select 1 from public.stock_balances z where z.lot_id in(l1,l2) and z.packs<>coalesce((select sum(case when e.to_id=z.location_id then e.packs else -e.packs end) from public.stock_entries e where e.lot_id=z.lot_id and (e.to_id=z.location_id or e.from_id=z.location_id)),0)) then raise exception 'stock journal mismatch';end if;
 -- Administrator may void the remaining physical sale after linked collection/returns.
 perform public.aw_commercial_command(gen_random_uuid(),'collect',jsonb_build_object('location_id',dep,'customer_id',c,'paid_millimes',6000));
 perform public.aw_commercial_command(gen_random_uuid(),'sale',jsonb_build_object('location_id',dep,'customer_id',c,'paid_millimes',3000,'lines',jsonb_build_array(jsonb_build_object('product_id',pid,'packs',1,'tier','normal','unit_millimes',3000))));
 perform public.aw_commercial_command(gen_random_uuid(),'void',jsonb_build_object('sale_id',s1,'note','admin recovery of remaining packs','refund_millimes',7500));
 snap:=public.aw_commercial_overview(c);
 select j into sale from jsonb_array_elements(snap->'sales') j where j->>'id'=s1::text;
 if sale->>'status'<>'cancelled' or (sale->>'net_millimes')::bigint<>0 or (sale->>'paid_millimes')::bigint<>0 or (sale->>'margin_millimes')::bigint<>-1000 then raise exception 'admin void after returns failed: %',sale;end if;
 if (select sum(packs) from public.stock_balances where lot_id in(l1,l2))<>16 then raise exception 'void after returns stock wrong';end if;
 if (select sum(amount_millimes) from public.sale_cash_entries where location_id=dep)<>1500 then raise exception 'admin refund caisse wrong';end if;
 -- Finance: expense, closure, review, no duplicate and no cross-truck access.
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000002',true);
 payload:=jsonb_build_object('location_id',a,'category','fuel','amount_millimes',500,'source','truck','note','QA fuel','odometer',100);
 perform public.aw_finance_command(r1,'expense',payload);perform public.aw_finance_command(r1,'expense',payload);
 snap:=public.aw_finance_overview();
 if (snap->'locations'->0->'metrics'->>'available_millimes')::bigint<>1000 or jsonb_array_length(snap->'expenses')<>1 then raise exception 'expense balance or duplicate: %',snap;end if;
 begin perform public.aw_finance_command(gen_random_uuid(),'expense',jsonb_set(payload,'{location_id}',to_jsonb(b)));raise exception 'cross truck expense';exception when insufficient_privilege then null;end;
 begin perform public.aw_finance_command(gen_random_uuid(),'expense',jsonb_set(payload,'{amount_millimes}','1001'));raise exception 'overspending';exception when invalid_parameter_value then null;end;
 perform public.aw_finance_command(gen_random_uuid(),'document',jsonb_build_object('location_id',a,'category','insurance','starts_on',d,'expires_on',d+30));
 if (public.aw_finance_overview()->'documents'->0->>'days_left')::integer<>30 then raise exception 'document expiry';end if;
 payload:=jsonb_build_object('location_id',a,'cash_session_id',session_a,'expected_millimes',1000,'declared_millimes',900,'note','QA discrepancy');
 perform public.aw_finance_command(r2,'close',payload);perform public.aw_finance_command(r2,'close',payload);
 if (public.aw_finance_overview()->'locations'->0->'metrics'->>'available_millimes')::bigint<>0 then raise exception 'close reserve';end if;
 begin perform public.aw_commercial_command(gen_random_uuid(),'sale',jsonb_build_object('location_id',a,'customer_id',c,'paid_millimes',0,'lines',jsonb_build_array(jsonb_build_object('product_id',pid,'packs',1,'tier','normal','unit_millimes',3000))));raise exception 'sale after close';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000003',true);
 snap:=public.aw_finance_overview();
 if jsonb_array_length(snap->'expenses')<>0 or jsonb_array_length(snap->'documents')<>0 or jsonb_array_length(snap->'closures')<>0 then raise exception 'cross truck finance read';end if;
 begin perform public.aw_finance_command(gen_random_uuid(),'review_close',jsonb_build_object('closure_id',r2,'actual_millimes',900));raise exception 'driver approves';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000001',true);
 begin perform public.aw_finance_command(gen_random_uuid(),'review_close',jsonb_build_object('closure_id',r2,'actual_millimes',900,'note','QA'));raise exception 'unreviewed expenses';exception when invalid_parameter_value then null;end;
 perform public.aw_finance_command(gen_random_uuid(),'review_expense',jsonb_build_object('expense_id',r1,'decision','approve'));
 perform public.aw_finance_command(v1,'review_close',jsonb_build_object('closure_id',r2,'actual_millimes',900,'note','QA verified discrepancy'));
 perform public.aw_finance_command(v1,'review_close',jsonb_build_object('closure_id',r2,'actual_millimes',900,'note','QA verified discrepancy'));
 if not exists(select 1 from jsonb_array_elements(public.aw_finance_overview()->'closures') j where j->>'id'=r2::text and (j->>'actual_millimes')::bigint=900) then raise exception 'close acknowledgement';end if;
 if not exists(select 1 from jsonb_array_elements(public.aw_finance_overview()->'movements') j where j->>'id'=r2::text and j->>'kind'='handover_in' and (j->>'amount_millimes')::bigint=900) then raise exception 'receipt not credited';end if;
 begin update public.sales set total_millimes=1 where id=s1;raise exception 'direct sales mutation';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','5d000000-0000-4000-8000-000000000004',true);
do $$ begin
 begin perform public.aw_commercial_overview();raise exception 'disabled read';exception when insufficient_privilege then null;end;
end $$;
reset role;
set local role anon;
do $$ begin
 begin perform public.aw_commercial_overview();raise exception 'anonymous read';exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
select 'PASS finance: commercial regression, expenses and close, review, isolation, idempotence, balance and document expiry' result;
