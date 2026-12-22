-- AW QA only, all test devices and documents rolled back; no outbound push.
begin;
insert into auth.users(id,email) values ('6d000000-0000-4000-8000-000000000001','push-admin@example.invalid'),('6d000000-0000-4000-8000-000000000002','push-driver1@example.invalid'),('6d000000-0000-4000-8000-000000000003','push-driver2@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values ('6d000000-0000-4000-8000-000000000001','push_test_admin','Push admin','admin',true),('6d000000-0000-4000-8000-000000000002','push_test_driver1','Push driver 1','driver',true),('6d000000-0000-4000-8000-000000000003','push_test_driver2','Push driver 2','driver',true);
insert into public.trucks(id,code,name) values ('6d100000-0000-4000-8000-000000000001','TEST-PUSH-01','Push truck 1'),('6d100000-0000-4000-8000-000000000002','TEST-PUSH-02','Push truck 2');
insert into public.locations(id,code,name,kind,truck_id) values ('6d200000-0000-4000-8000-000000000001','TEST-PUSH-01','Push truck 1','truck','6d100000-0000-4000-8000-000000000001'),('6d200000-0000-4000-8000-000000000002','TEST-PUSH-02','Push truck 2','truck','6d100000-0000-4000-8000-000000000002');
insert into public.driver_assignments(driver_id,truck_id) values ('6d000000-0000-4000-8000-000000000002','6d100000-0000-4000-8000-000000000001'),('6d000000-0000-4000-8000-000000000003','6d100000-0000-4000-8000-000000000002');
-- Transaction-only replace config if installed; no secret values are returned.
delete from vault.secrets where name in ('aw_push_cron_token','aw_push_public_key','aw_push_private_key');
select vault.create_secret('QA_TOKEN','aw_push_cron_token'),vault.create_secret('QA_PUBLIC','aw_push_public_key'),vault.create_secret('QA_PRIVATE','aw_push_private_key');
set local role authenticated;
select set_config('request.jwt.claim.sub','6d000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"6d000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
select public.aw_push_subscription('https://fcm.googleapis.com/fcm/send/awQAAdmin',repeat('A',87),repeat('B',22),true);
select set_config('request.jwt.claim.sub','6d000000-0000-4000-8000-000000000002',true);
select public.aw_push_subscription('https://fcm.googleapis.com/fcm/send/awQADriver1',repeat('A',87),repeat('B',22),true);
select public.aw_finance_command('6d300000-0000-4000-8000-000000000001','document',jsonb_build_object('location_id','6d200000-0000-4000-8000-000000000001','category','insurance','starts_on',(now() at time zone 'Africa/Tunis')::date,'expires_on',(now() at time zone 'Africa/Tunis')::date+7));
select set_config('request.jwt.claim.sub','6d000000-0000-4000-8000-000000000003',true);
select public.aw_push_subscription('https://fcm.googleapis.com/fcm/send/awQADriver2',repeat('A',87),repeat('B',22),true);
do $$ begin
 begin perform public.aw_push_claim('QA_TOKEN');raise exception 'driver reads push secrets';exception when insufficient_privilege then null;end;
 begin perform public.aw_push_subscription('https://127.0.0.1/private',repeat('A',87),repeat('B',22),true);raise exception 'bad endpoint';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set local role service_role;
do $$ declare jobs jsonb;j jsonb; begin
 begin perform public.aw_push_claim('wrong');raise exception 'bad token accepted';exception when insufficient_privilege then null;end;
 jobs:=public.aw_push_claim('QA_TOKEN')->'jobs';
 if (select count(*) from jsonb_array_elements(jobs) x where x->>'document_id'='6d300000-0000-4000-8000-000000000001')<>2 then raise exception 'Scope or schedule mismatch';end if;
 if exists(select 1 from jsonb_array_elements(jobs) x where x->>'document_id'='6d300000-0000-4000-8000-000000000001' and x->>'endpoint' like '%Driver2') then raise exception 'Cross truck push';end if;
 for j in select x from jsonb_array_elements(jobs) x where x->>'document_id'='6d300000-0000-4000-8000-000000000001' loop perform public.aw_push_ack((j->>'id')::uuid,201);end loop;
 if exists(select 1 from jsonb_array_elements(public.aw_push_claim('QA_TOKEN')->'jobs') x where x->>'document_id'='6d300000-0000-4000-8000-000000000001') then raise exception 'Duplicate push';end if;
end $$;
reset role;
rollback;
select 'PASS push scheduling, scope, token check, endpoint safety, deduplication' result;
