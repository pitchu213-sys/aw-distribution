-- Dedicated AW QA only; all fixtures roll back (sequence gaps possible).
begin;
insert into auth.users(id,email) values ('7d000000-0000-4000-8000-000000000001','supplier-test-admin@example.invalid'),('7d000000-0000-4000-8000-000000000002','supplier-test-driver@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values ('7d000000-0000-4000-8000-000000000001','supplier_test_admin','Supplier admin','admin',true),('7d000000-0000-4000-8000-000000000002','supplier_test_driver','Supplier driver','driver',true);
insert into auth.sessions(id,user_id,created_at) values('7d010000-0000-4000-8000-000000000001','7d000000-0000-4000-8000-000000000001',clock_timestamp());
set local role authenticated;
select set_config('request.jwt.claim.sub','7d000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"7d000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
insert into public.products(code,brand,name,size_ml,bottles_per_pack,sale_price_per_pack_millimes) values ('TEST-SUP-P','Test','Test water',1500,6,5000);
insert into public.suppliers(code,name) values ('TEST-SUP-S','Supplier test');
do $$ declare p uuid:=(select id from public.products where code='TEST-SUP-P');s uuid:=(select id from public.suppliers where code='TEST-SUP-S');i uuid:=gen_random_uuid();old uuid:=gen_random_uuid();q uuid:=gen_random_uuid();c uuid:=gen_random_uuid();r uuid:=gen_random_uuid(); dd date:=(now() at time zone 'Africa/Tunis')::date; initial bigint; base bigint; funding bigint; js jsonb; l jsonb;
begin
 initial:=(public.aw_supplier_overview()->>'cash_millimes')::bigint;
 l:=jsonb_build_array(jsonb_build_object('product_id',p,'bottles_per_pack',6,'packs',25,'cost_basis','pack','unit_cost_millimes',3600),jsonb_build_object('product_id',p,'bottles_per_pack',6,'packs',84,'cost_basis','pack','unit_cost_millimes',4000),jsonb_build_object('product_id',p,'bottles_per_pack',6,'packs',18,'cost_basis','pack','unit_cost_millimes',4500),jsonb_build_object('product_id',p,'bottles_per_pack',6,'packs',64,'cost_basis','pack','unit_cost_millimes',4300),jsonb_build_object('product_id',p,'bottles_per_pack',6,'packs',84,'cost_basis','pack','unit_cost_millimes',3800));
 perform public.aw_supplier_save_draft(i,null,s,'TEST-SUP-NEW',dd,dd,l,jsonb_build_object('stamp_millimes',1000,'due_date',dd+7));
 if (public.aw_supplier_detail(i)->>'total_millimes')::bigint<>1102400 then raise exception 'Invoice total';end if;
 if initial<1102400 then
 begin perform public.aw_supplier_command(gen_random_uuid(),'confirm',jsonb_build_object('invoice_id',i,'version',1,'payment',jsonb_build_object('amount_millimes',1102400,'method','cash')));raise exception 'Overspend accepted';exception when invalid_parameter_value then null;end;
 if (select status from public.purchase_invoices where id=i)<>'draft' or exists(select 1 from public.purchase_lots pl join public.purchase_lines x on x.id=pl.purchase_line_id where x.invoice_id=i) then raise exception 'Partial confirmation';end if;
 end if;
 funding:=greatest(1103400,1103400-initial);
 perform set_config('request.jwt.claims',jsonb_build_object('sub','7d000000-0000-4000-8000-000000000001','role','authenticated','session_id','7d010000-0000-4000-8000-000000000001','amr',jsonb_build_array(jsonb_build_object('method','password','timestamp',extract(epoch from clock_timestamp())::bigint)))::text,true);
 perform public.aw_global_command(gen_random_uuid(),'capital',jsonb_build_object('kind',case when public.aw_global_overview()->>'initial_millimes' is null then 'initial' else 'addition' end,'amount_millimes',funding,'note','QA'));
 base:=initial+funding;
 js:=jsonb_build_object('invoice_id',i,'version',1,'payment',jsonb_build_object('amount_millimes',300000,'method','cash'));
 perform public.aw_supplier_command(q,'confirm',js);perform public.aw_supplier_command(q,'confirm',js);
 if (public.aw_supplier_overview()->>'cash_millimes')::bigint<>base-300000 then raise exception 'Cash debit/double debit';end if;
 if (select count(*) from public.purchase_lots pl join public.purchase_lines x on x.id=pl.purchase_line_id where x.invoice_id=i)<>5 then raise exception 'Lot count';end if;
 if (select sum(amount_millimes) from public.purchase_lines where invoice_id=i)<>1101400 then raise exception 'Original cost changed';end if;
 perform public.aw_supplier_command(c,'pay',jsonb_build_object('invoice_id',i,'payment',jsonb_build_object('amount_millimes',500000,'method','cheque','reference','QA-CHEQUE-7','cheque_date',dd,'cheque_due',dd+7)));
 js:=public.aw_supplier_detail(i);if (js->>'paid_millimes')::bigint<>300000 or (js->>'pending_millimes')::bigint<>500000 then raise exception 'Pending cheque treated as paid';end if;
 begin perform public.aw_supplier_command(gen_random_uuid(),'pay',jsonb_build_object('invoice_id',i,'payment',jsonb_build_object('amount_millimes',302401,'method','transfer')));raise exception 'Overpaid';exception when invalid_parameter_value then null;end;
 perform public.aw_supplier_command(gen_random_uuid(),'review_cheque',jsonb_build_object('payment_id',c,'decision','rejected','note','QA'));
 perform public.aw_supplier_command(r,'pay',jsonb_build_object('invoice_id',i,'payment',jsonb_build_object('amount_millimes',500000,'method','cheque','reference','QA-CHEQUE-8','cheque_date',dd,'cheque_due',dd+7)));
 perform public.aw_supplier_command(gen_random_uuid(),'review_cheque',jsonb_build_object('payment_id',r,'decision','cleared'));
 perform public.aw_supplier_command(gen_random_uuid(),'pay',jsonb_build_object('invoice_id',i,'payment',jsonb_build_object('amount_millimes',302400,'method','transfer')));
 js:=public.aw_supplier_detail(i);if (js->>'paid_millimes')::bigint<>1102400 or (js->>'pending_millimes')::bigint<>0 or (public.aw_supplier_overview()->>'cash_millimes')::bigint<>base-1102400 then raise exception 'Bank or payment balance wrong';end if;
 perform public.aw_save_purchase_draft(old,null,s,'TEST-SUP-OLD',dd,dd,l);perform public.aw_transition_purchase(old,1,'confirm');
 if (public.aw_supplier_detail(old)->>'regularized')::boolean then raise exception 'Legacy debt invented';end if;
 perform public.aw_supplier_command(gen_random_uuid(),'regularize',jsonb_build_object('invoice_id',old,'historical_paid_millimes',1101400,'terms','{}'::jsonb));
 if (public.aw_supplier_overview()->>'cash_millimes')::bigint<>base-1102400 then raise exception 'Historical debit';end if;
 if jsonb_array_length(public.aw_supplier_overview(dd,dd,s)->'invoices')<>2 then raise exception 'Filter';end if;
 perform public.aw_supplier_save_draft('7d100000-0000-4000-8000-000000000001',null,s,'TEST-SUP-DUE',dd,dd,l,jsonb_build_object('due_date',dd+7));
 perform public.aw_supplier_command(gen_random_uuid(),'confirm',jsonb_build_object('invoice_id','7d100000-0000-4000-8000-000000000001','version',1));
 perform public.aw_supplier_command('7d200000-0000-4000-8000-000000000001','pay',jsonb_build_object('invoice_id','7d100000-0000-4000-8000-000000000001','payment',jsonb_build_object('amount_millimes',1000,'method','cheque','reference','QA-CHEQUE-DUE','cheque_date',dd,'cheque_due',dd+3)));
 perform set_config('request.jwt.claim.sub','7d000000-0000-4000-8000-000000000002',true);
 begin perform public.aw_supplier_overview();raise exception 'Driver reads suppliers';exception when insufficient_privilege then null;end;
 begin perform public.aw_supplier_command(gen_random_uuid(),'pay',jsonb_build_object('invoice_id',i,'payment',jsonb_build_object('amount_millimes',1,'method','cash')));raise exception 'Driver pays';exception when insufficient_privilege then null;end;
end $$;
reset role;
-- No HTTP sent: inspect and acknowledge fixture-only jobs inside this rolled-back transaction.
insert into aw_private.push_subscriptions(endpoint,actor_id,p256dh,auth_secret) values
 ('https://fcm.googleapis.com/fcm/send/awQASupplierAdmin','7d000000-0000-4000-8000-000000000001',repeat('A',87),repeat('B',22)),
 ('https://fcm.googleapis.com/fcm/send/awQASupplierDriver','7d000000-0000-4000-8000-000000000002',repeat('A',87),repeat('B',22));
do $$ declare token text; jobs jsonb; v_job jsonb; begin
 select decrypted_secret into token from vault.decrypted_secrets where name='aw_push_cron_token';
 if token is null then raise exception 'Missing push config';end if;
 begin perform aw_private.supplier_push_claim('wrong');raise exception 'Invalid token accepted';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','public.aw_supplier_push_claim(text)','execute') then raise exception 'Public push claim';end if;
 jobs:=aw_private.supplier_push_claim(token)->'jobs';
 if (select count(*) from jsonb_array_elements(jobs) x where x->>'endpoint'='https://fcm.googleapis.com/fcm/send/awQASupplierAdmin' and x->>'document_id' in ('7d100000-0000-4000-8000-000000000001','7d200000-0000-4000-8000-000000000001'))<>2 then raise exception 'Missing due reminders';end if;
 if exists(select 1 from jsonb_array_elements(jobs) x where x->>'endpoint'='https://fcm.googleapis.com/fcm/send/awQASupplierDriver') then raise exception 'Driver reminder leak';end if;
 for v_job in select j from jsonb_array_elements(jobs) j where j->>'endpoint'='https://fcm.googleapis.com/fcm/send/awQASupplierAdmin' loop perform aw_private.supplier_push_ack((v_job->>'id')::uuid,201);end loop;
 if exists(select 1 from jsonb_array_elements(aw_private.supplier_push_claim(token)->'jobs') j where j->>'endpoint'='https://fcm.googleapis.com/fcm/send/awQASupplierAdmin') then raise exception 'Repeated reminder';end if;
end $$;
rollback;
select 'PASS supplier: exact invoice stamp, original lots, atomic cash, historical, cheques, transfer, overpayment, roles, date filter, reminders' result;
