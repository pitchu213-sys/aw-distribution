-- Isolated AW development/QA only; all fixtures roll back (technical sequences may gap).
begin;
insert into auth.users(id,email) values ('6e000000-0000-4000-8000-000000000001','ui-admin@example.invalid'),('6e000000-0000-4000-8000-000000000002','ui-driver1@example.invalid'),('6e000000-0000-4000-8000-000000000003','ui-driver2@example.invalid'),('6e000000-0000-4000-8000-000000000004','ui-disabled@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values
('6e000000-0000-4000-8000-000000000001','ui_test_admin','Admin stock test','admin',true),
('6e000000-0000-4000-8000-000000000002','ui_test_driver1','Driver stock test 1','driver',true),
('6e000000-0000-4000-8000-000000000003','ui_test_driver2','Driver stock test 2','driver',true),
('6e000000-0000-4000-8000-000000000004','ui_test_disabled','Disabled stock test','admin',false);
insert into public.trucks(id,code,name) values ('6e100000-0000-4000-8000-000000000001','TEST-UI-01','Sale test truck 1'),('6e100000-0000-4000-8000-000000000002','TEST-UI-02','Sale test truck 2');
insert into public.locations(id,code,name,kind,truck_id) values
('6e200000-0000-4000-8000-000000000001','TEST-UI-01','Sale test truck 1','truck','6e100000-0000-4000-8000-000000000001'),
('6e200000-0000-4000-8000-000000000002','TEST-UI-02','Sale test truck 2','truck','6e100000-0000-4000-8000-000000000002');
insert into public.driver_assignments(driver_id,truck_id) values
('6e000000-0000-4000-8000-000000000002','6e100000-0000-4000-8000-000000000001'),
('6e000000-0000-4000-8000-000000000003','6e100000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','6e000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"6e000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
insert into public.products(code,brand,name,size_ml,bottles_per_pack,sale_price_per_pack_millimes,offer1_pack_millimes,offer2_pack_millimes) values ('TEST-UI-P','Test','Test water',1500,6,3000,2500,2200);
insert into public.suppliers(code,name) values ('TEST-UI-S','Sale test supplier');
do $$
declare pid uuid:=(select id from public.products where code='TEST-UI-P'); sid uuid:=(select id from public.suppliers where code='TEST-UI-S'); dep uuid:=(select id from public.locations where code='DEPOT'); a uuid:='6e200000-0000-4000-8000-000000000001'; i uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); d date:=(now() at time zone 'Africa/Tunis')::date; j jsonb;
begin
 perform public.aw_finance_command(gen_random_uuid(),'open',jsonb_build_object('location_id',a));
 insert into public.product_photos(product_id,image_data) values(pid,'data:image/jpeg;base64,'||repeat('A',80));
 update public.product_photos set image_data='data:image/webp;base64,'||repeat('B',80) where product_id=pid;
 perform public.aw_save_purchase_draft(i,null,sid,'UI-QA',d,d,jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',20,'cost_basis','pack','unit_cost_millimes',1000)));
 perform public.aw_transition_purchase(i,1,'confirm');
 perform set_config('request.jwt.claim.sub','6e000000-0000-4000-8000-000000000002',true);
 if not exists(select 1 from public.product_photos where product_id=pid) then raise exception 'driver photo read denied';end if;
 begin insert into public.product_photos(product_id,image_data) values(pid,'data:image/jpeg;base64,'||repeat('A',80));raise exception 'driver photo insert allowed';exception when insufficient_privilege then null;end;
 update public.product_photos set image_data='data:image/jpeg;base64,'||repeat('C',80) where product_id=pid;
 if found then raise exception 'driver photo changed';end if;
 perform public.aw_stock_move(gen_random_uuid(),'load',dep,a,jsonb_build_array(jsonb_build_object('product_id',pid,'packs',10)),'');
 perform public.aw_commercial_command(c,'customer','{"name":"QA UI Customer"}');
 perform public.aw_commercial_command(s,'sale',jsonb_build_object('location_id',a,'customer_id',c,'paid_millimes',3000,'lines',jsonb_build_array(jsonb_build_object('product_id',pid,'packs',2,'tier','normal','unit_millimes',3000))));
 j:=public.aw_driver_daily();
 if (j->>'sales_count')::int<>1 or (j->>'sales_millimes')::bigint<>6000 or (j->>'cash_millimes')::bigint<>3000 or (j->>'packs')::int<>8 then raise exception 'daily metrics wrong';end if;
 j:=public.aw_commercial_document(s);
 if j->>'status'<>'confirmed' or (j->>'total_millimes')::bigint<>6000 or j->'customer'->>'name'<>'QA UI Customer' or j::text like '%cost%' then raise exception 'document snapshot wrong';end if;
 perform set_config('request.jwt.claim.sub','6e000000-0000-4000-8000-000000000003',true);
 begin perform public.aw_commercial_document(s);raise exception 'cross-truck invoice';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','6e000000-0000-4000-8000-000000000004',true);
 if exists(select 1 from public.product_photos) then raise exception 'disabled reads photo';end if;
 begin perform public.aw_driver_daily();raise exception 'disabled daily';exception when insufficient_privilege then null;end;
end $$;
reset role;set local role anon;
do $$ begin begin perform public.aw_driver_daily();raise exception 'anonymous daily';exception when insufficient_privilege then null;end;end $$;
reset role;rollback;
select 'PASS: admin images, driver read-only, authenticated scoped daily figures, immutable original sale document, denied cross-truck/disabled/anon' result;
