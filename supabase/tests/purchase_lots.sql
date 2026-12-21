-- AW development/QA only. All fixtures and changes roll back.
begin;
insert into auth.users(id,email) values
 ('4b000000-0000-4000-8000-000000000001','aw-purchase-test-admin@example.invalid'),
 ('4b000000-0000-4000-8000-000000000002','aw-purchase-test-driver@example.invalid'),
 ('4b000000-0000-4000-8000-000000000003','aw-purchase-test-disabled@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values
 ('4b000000-0000-4000-8000-000000000001','aw_purchase_test_admin','Test Admin','admin',true),
 ('4b000000-0000-4000-8000-000000000002','aw_purchase_test_driver','Test Driver','driver',true),
 ('4b000000-0000-4000-8000-000000000003','aw_purchase_test_disabled','Test Disabled','admin',false);
set local role authenticated;
select set_config('request.jwt.claim.sub','4b000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"4b000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
insert into public.products(code,brand,name,size_ml,bottles_per_pack,sale_price_per_pack_millimes) values
 ('TEST-PURCH-P1','Demo','Water',1500,6,700),('TEST-PURCH-P2','Demo','Water small',500,12,400);
insert into public.suppliers(code,name) values ('TEST-PURCH-S1','Test supplier');

do $$
declare
  sid uuid:=(select id from public.suppliers where code='TEST-PURCH-S1');
  pid uuid:=(select id from public.products where code='TEST-PURCH-P1');
  pid2 uuid:=(select id from public.products where code='TEST-PURCH-P2');
  id1 uuid:='4b100000-0000-4000-8000-000000000001';
  id2 uuid:='4b100000-0000-4000-8000-000000000002';
  id3 uuid:='4b100000-0000-4000-8000-000000000003';
  id4 uuid:='4b100000-0000-4000-8000-000000000004';
  id5 uuid:='4b100000-0000-4000-8000-000000000005';
  dd date:=(now() at time zone 'Africa/Tunis')::date;
  lines jsonb:=jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',10,'cost_basis','pack','unit_cost_millimes',3200));
  second jsonb:=jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',10,'cost_basis','bottle','unit_cost_millimes',575),
    jsonb_build_object('product_id',pid2,'bottles_per_pack',12,'packs',2,'cost_basis','pack','unit_cost_millimes',3800));
  bad jsonb:=jsonb_build_array(jsonb_build_object('product_id',pid,'bottles_per_pack',6,'packs',1,'cost_basis','pack','unit_cost_millimes',3000),jsonb_build_object('product_id',pid2,'bottles_per_pack',12,'packs',0.5,'cost_basis','pack','unit_cost_millimes',3800));
begin
  perform public.aw_save_purchase_draft(id1,null,sid,'TEST-PURCH-01',dd,dd,lines);
  if not exists(select 1 from public.purchase_invoices where id=id1 and status='draft' and amount_millimes=32000 and version=1) then raise exception 'draft amount'; end if;
  if exists(select 1 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=id1) then raise exception 'draft created lots'; end if;
  begin
    perform public.aw_save_purchase_draft(id2,null,sid,' test-purch-01 ',dd,dd,lines);
    raise exception 'duplicate accepted';
  exception when unique_violation then null; end;
  begin
    perform public.aw_save_purchase_draft(id1,1,sid,'TEST-PURCH-01',dd,dd,bad);
    raise exception 'invalid line accepted';
  exception when invalid_parameter_value then null; end;
  if not exists(select 1 from public.purchase_invoices where id=id1 and version=1 and amount_millimes=32000)
     or (select count(*) from public.purchase_lines where invoice_id=id1)<>1 then raise exception 'invalid edit did not roll back'; end if;
  perform public.aw_save_purchase_draft(id1,1,sid,'TEST-PURCH-01',dd,dd,lines);
  begin
    perform public.aw_transition_purchase(id1,1,'confirm');
    raise exception 'stale confirm accepted';
  exception when serialization_failure then null; end;
  perform public.aw_transition_purchase(id1,2,'confirm');
  perform public.aw_transition_purchase(id1,2,'confirm'); -- retry
  if (select count(*) from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=id1)<>1 then raise exception 'duplicate lot'; end if;
  begin
    perform public.aw_save_purchase_draft(id1,3,sid,'TEST-PURCH-01',dd,dd,second);
    raise exception 'confirmed edit accepted';
  exception when serialization_failure then null; end;
  begin
    perform public.aw_transition_purchase(id1,3,'cancel');
    raise exception 'confirmed cancel accepted';
  exception when serialization_failure then null; end;
  begin
    update public.purchase_lines set unit_cost_millimes=1 where invoice_id=id1;
    raise exception 'direct admin write accepted';
  exception when insufficient_privilege then null; end;
  begin
    delete from public.purchase_lots;
    raise exception 'direct admin delete accepted';
  exception when insufficient_privilege then null; end;
  perform public.aw_save_purchase_draft(id2,null,sid,'TEST-PURCH-02',dd,dd,second);
  -- Catalogue packaging changes after draft must block all lots, not partially confirm.
  update public.products set bottles_per_pack=10 where id=pid2;
  begin
    perform public.aw_transition_purchase(id2,1,'confirm');
    raise exception 'changed packaging accepted';
  exception when invalid_parameter_value then null; end;
  if (select status from public.purchase_invoices where id=id2)<>'draft'
     or exists(select 1 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=id2) then raise exception 'partial confirmation'; end if;
  update public.products set bottles_per_pack=12 where id=pid2;
  perform public.aw_transition_purchase(id2,1,'confirm');
  if (select count(*) from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=id2)<>2 then raise exception 'multiple lot confirmation'; end if;
  if not exists(select 1 from public.purchase_invoices where id=id2 and amount_millimes=42100 and status='confirmed') then raise exception 'bottle / pack total'; end if;
  update public.products set name='Changed catalogue name',sale_price_per_pack_millimes=900 where id=pid;
  if not exists(select 1 from public.purchase_lines l join public.purchase_lots t on t.purchase_line_id=l.id where l.invoice_id=id1 and l.unit_cost_millimes=3200 and l.cost_basis='pack' and l.amount_millimes=32000 and l.product_name='Water')
     or not exists(select 1 from public.purchase_lines l join public.purchase_lots t on t.purchase_line_id=l.id where l.invoice_id=id2 and l.product_id=pid and l.unit_cost_millimes=575 and l.cost_basis='bottle' and l.amount_millimes=34500) then raise exception 'original batch cost lost'; end if;
  perform public.aw_save_purchase_draft(id3,null,sid,'TEST-PURCH-03',dd,dd,lines);
  perform public.aw_transition_purchase(id3,1,'cancel');
  perform public.aw_transition_purchase(id3,1,'cancel');
  perform public.aw_save_purchase_draft(id4,null,sid,'TEST-PURCH-03',dd,dd,lines);
  if exists(select 1 from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id in (id3,id4)) then raise exception 'cancel/draft lot'; end if;
  begin
    perform public.aw_save_purchase_draft(id5,null,sid,'TEST-PURCH-05',dd,dd,bad);
    raise exception 'invalid create accepted';
  exception when invalid_parameter_value then null; end;
  if exists(select 1 from public.purchase_invoices where id=id5) then raise exception 'partial create'; end if;
end $$;

select set_config('request.jwt.claim.sub','4b000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"4b000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":false}',true);
do $$ begin
  if exists(select 1 from public.purchase_invoices) or exists(select 1 from public.purchase_lines) or exists(select 1 from public.purchase_lots) then raise exception 'driver sees cost'; end if;
  begin perform public.aw_transition_purchase('4b100000-0000-4000-8000-000000000002',1,'confirm'); raise exception 'driver confirms'; exception when insufficient_privilege then null; end;
  begin perform public.aw_save_purchase_draft(null,null,null,null,null,null,null); raise exception 'driver saves'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','4b000000-0000-4000-8000-000000000003',true);
select set_config('request.jwt.claims','{"sub":"4b000000-0000-4000-8000-000000000003","role":"authenticated","is_anonymous":false}',true);
do $$ begin
  if exists(select 1 from public.purchase_lots) or exists(select 1 from public.purchase_lines) then raise exception 'disabled sees costs'; end if;
  begin perform public.aw_transition_purchase(null,null,'confirm'); raise exception 'disabled confirms'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform 1 from public.purchase_lots; raise exception 'anon reads lots'; exception when insufficient_privilege then null; end;
  begin perform public.aw_transition_purchase(null,null,'confirm'); raise exception 'anon RPC'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  if (select count(*) from aw_private.purchase_events where actor_id='4b000000-0000-4000-8000-000000000001')<>8 then raise exception 'audit count'; end if;
  if not exists(select 1 from aw_private.purchase_events where invoice_id='4b100000-0000-4000-8000-000000000001' and action='confirm' and jsonb_array_length(snapshot->'lots')=1) then raise exception 'confirmation audit'; end if;
end $$;
rollback;
select 'PASS: draft/save/edit atomic, duplicates, stale and closed commands denied, two original costs, multiple lots, retry, cancellation, packaging change, all role restrictions and audit; rollback' as result;
