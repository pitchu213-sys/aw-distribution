-- Rollback-only: synthetic accounts and a temporary central cash credit.
begin;
select aw_private.stock_lock();
insert into auth.users(id,email) values ('5f000000-0000-4000-8000-000000000001','fund-admin@example.invalid'),('5f000000-0000-4000-8000-000000000002','fund-driver1@example.invalid'),('5f000000-0000-4000-8000-000000000003','fund-driver2@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values
('5f000000-0000-4000-8000-000000000001','fund_test_admin','Fund QA manager','admin',true),
('5f000000-0000-4000-8000-000000000002','fund_test_driver1','Fund QA driver 1','driver',true),
('5f000000-0000-4000-8000-000000000003','fund_test_driver2','Fund QA driver 2','driver',true);
insert into public.trucks(id,code,name) values ('5f100000-0000-4000-8000-000000000001','TEST-FUND-01','Fund QA truck 1'),('5f100000-0000-4000-8000-000000000002','TEST-FUND-02','Fund QA truck 2');
insert into public.locations(id,code,name,kind,truck_id) values
('5f200000-0000-4000-8000-000000000001','TEST-FUND-01','Fund QA truck 1','truck','5f100000-0000-4000-8000-000000000001'),
('5f200000-0000-4000-8000-000000000002','TEST-FUND-02','Fund QA truck 2','truck','5f100000-0000-4000-8000-000000000002');
insert into public.driver_assignments(driver_id,truck_id) values
('5f000000-0000-4000-8000-000000000002','5f100000-0000-4000-8000-000000000001'),
('5f000000-0000-4000-8000-000000000003','5f100000-0000-4000-8000-000000000002');
insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note)
values(gen_random_uuid(),aw_private.stock_depot(),'5f000000-0000-4000-8000-000000000001','funding',greatest(1000000,1000000-aw_private.commercial_cash(aw_private.stock_depot())),'Temporary QA credit; rolled back');
-- Exercising public RPC with actual JWT authorization and role.
set local role authenticated;
do $$
declare
 admin uuid:='5f000000-0000-4000-8000-000000000001'; driver1 uuid:='5f000000-0000-4000-8000-000000000002'; driver2 uuid:='5f000000-0000-4000-8000-000000000003';
 a uuid:='5f200000-0000-4000-8000-000000000001';b uuid:='5f200000-0000-4000-8000-000000000002';
 req uuid:=gen_random_uuid(); approval uuid:=gen_random_uuid(); direct uuid:=gen_random_uuid(); refusal uuid:=gen_random_uuid(); expense uuid:=gen_random_uuid(); closure uuid:=gen_random_uuid();
 session_a uuid:=gen_random_uuid();session_b uuid:=gen_random_uuid();session_a2 uuid:=gen_random_uuid();closure2 uuid:=gen_random_uuid();direct2 uuid:=gen_random_uuid();
 base bigint; j jsonb; p jsonb; r jsonb;
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated','is_anonymous',false)::text,true);
 perform set_config('request.jwt.claim.sub',admin::text,true);
 base:=(public.aw_truck_fund_overview(null)->>'central_available_millimes')::bigint;
 perform public.aw_finance_command(session_b,'open',jsonb_build_object('location_id',b));
 if (select (x->>'closed')::boolean from jsonb_array_elements(public.aw_finance_overview()->'locations') x where x->>'id'=a::text) is distinct from true then raise exception 'new truck must explicitly open';end if;
 perform set_config('request.jwt.claim.sub',driver1::text,true);
 begin perform public.aw_finance_command(gen_random_uuid(),'open',jsonb_build_object('location_id',b));raise exception 'driver cross-truck open';exception when insufficient_privilege then null;end;
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'request',jsonb_build_object('location_id',a,'amount_millimes',1000));raise exception 'fund before open';exception when invalid_parameter_value then null;end;
 perform public.aw_finance_command(session_a,'open',jsonb_build_object('location_id',a));
 perform public.aw_finance_command(session_a,'open',jsonb_build_object('location_id',a));
 begin perform public.aw_finance_command(gen_random_uuid(),'open',jsonb_build_object('location_id',a));raise exception 'two open sessions';exception when invalid_parameter_value then null;end;
 p:=jsonb_build_object('location_id',a,'amount_millimes',100000,'note','QA fuel');
 r:=public.aw_truck_fund_command(req,'request',p);
 if r->>'status'<>'pending' then raise exception 'request state';end if;
 perform public.aw_truck_fund_command(req,'request',p);
 j:=public.aw_truck_fund_overview(null);
 if j->>'central_available_millimes' is not null or (j->>'pending_count')::int<>1 or (j->>'funded_today_millimes')::bigint<>0 then raise exception 'request privacy or no-credit failure';end if;
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'direct',p);raise exception 'driver direct';exception when insufficient_privilege then null;end;
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'request',jsonb_set(p,'{location_id}',to_jsonb(b)));raise exception 'cross truck request';exception when insufficient_privilege then null;end;
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'approve',jsonb_build_object('fund_id',req,'location_id',a));raise exception 'driver approves';exception when insufficient_privilege then null;end;
 begin perform public.aw_truck_fund_overview(b);raise exception 'cross truck read';exception when insufficient_privilege then null;end;
 begin perform public.aw_truck_fund_command(req,'request',jsonb_set(p,'{amount_millimes}','200000'));raise exception 'modified retry';exception when serialization_failure then null;end;
 perform set_config('request.jwt.claim.sub',driver2::text,true);
 if jsonb_array_length(public.aw_truck_fund_overview(null)->'requests')<>0 then raise exception 'cross truck list';end if;
 perform set_config('request.jwt.claim.sub',admin::text,true);
 if (public.aw_truck_fund_overview(null)->>'central_available_millimes')::bigint<>base then raise exception 'pending moved cash';end if;
 p:=jsonb_build_object('fund_id',req,'location_id',a,'note','QA confirmation');
 perform public.aw_truck_fund_command(approval,'approve',p);perform public.aw_truck_fund_command(approval,'approve',p);
 j:=public.aw_truck_fund_overview(a);
 if (j->>'central_available_millimes')::bigint<>base-100000 or (j->>'funded_today_millimes')::bigint<>100000 then raise exception 'approval cash or retry';end if;
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'approve',p);raise exception 'double approval';exception when invalid_parameter_value then null;end;
 p:=jsonb_build_object('location_id',b,'amount_millimes',50000,'note','QA direct');
 perform public.aw_truck_fund_command(direct,'direct',p);perform public.aw_truck_fund_command(direct,'direct',p);
 if (public.aw_truck_fund_overview(b)->>'central_available_millimes')::bigint<>base-150000 then raise exception 'direct cash';end if;
 if base<999999999999 then
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'direct',jsonb_set(p,'{amount_millimes}',to_jsonb(base+1)));raise exception 'overspend';exception when invalid_parameter_value then null;end;
 end if;
 perform set_config('request.jwt.claim.sub',driver1::text,true);
 j:=public.aw_finance_overview();
 if (j->'locations'->0->'metrics'->>'available_millimes')::bigint<>100000 or (j->'locations'->0->'metrics'->>'expenses_millimes')::bigint<>0 then raise exception 'truck funding not cash or counted expense';end if;
 perform public.aw_truck_fund_command(refusal,'request',jsonb_build_object('location_id',a,'amount_millimes',20000));
 perform public.aw_finance_command(expense,'expense',jsonb_build_object('location_id',a,'category','fuel','amount_millimes',40000,'source','truck','note','QA fuel'));
 if (public.aw_finance_overview()->'locations'->0->'metrics'->>'available_millimes')::bigint<>60000 then raise exception 'fuel spending incorrect';end if;
 perform public.aw_finance_command(closure,'close',jsonb_build_object('location_id',a,'cash_session_id',session_a,'expected_millimes',60000,'declared_millimes',60000,'note',''));
 perform set_config('request.jwt.claim.sub',admin::text,true);
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'direct',jsonb_build_object('location_id',a,'amount_millimes',1000));raise exception 'fund closed day';exception when invalid_parameter_value then null;end;
 -- Closing automatically cancels the still-pending advance. No money is posted.
 if not exists(select 1 from jsonb_array_elements(public.aw_truck_fund_overview(a)->'requests') x where x->>'id'=refusal::text and x->>'status'='rejected') then raise exception 'pending request not cancelled';end if;
 -- Second session same day while the first remittance is awaiting receipt.
 perform public.aw_finance_command(session_a2,'open',jsonb_build_object('location_id',a,'truck_mode_location_id',a));
 j:=public.aw_finance_overview();
 select x into r from jsonb_array_elements(j->'locations') x where x->>'id'=a::text;
 if (r->'session'->>'id')::uuid<>session_a2 or (r->'session'->>'number')::int<>2 or (r->'session'->>'opening_millimes')::bigint<>0 then raise exception 'second session opening';end if;
 begin perform public.aw_finance_command(gen_random_uuid(),'close',jsonb_build_object('truck_mode_location_id',a,'location_id',a,'cash_session_id',session_a,'expected_millimes',0,'declared_millimes',0));raise exception 'stale closure accepted';exception when serialization_failure then null;end;
 begin perform public.aw_truck_fund_command(gen_random_uuid(),'approve',jsonb_build_object('location_id',a,'fund_id',refusal));raise exception 'closed session approval accepted';exception when invalid_parameter_value then null;end;
 perform public.aw_truck_fund_command(direct2,'direct',jsonb_build_object('location_id',a,'cash_session_id',session_a2,'amount_millimes',25000,'note','QA session 2'));
 if (public.aw_truck_fund_overview(a)->>'funded_session_millimes')::bigint<>25000 or (public.aw_truck_fund_overview(a)->>'funded_today_millimes')::bigint<>125000 then raise exception 'session vs daily funding';end if;
 perform public.aw_finance_command(closure2,'close',jsonb_build_object('truck_mode_location_id',a,'location_id',a,'cash_session_id',session_a2,'expected_millimes',25000,'declared_millimes',25000));

 perform public.aw_finance_command(gen_random_uuid(),'review_expense',jsonb_build_object('expense_id',expense,'decision','approve'));
 perform public.aw_finance_command(gen_random_uuid(),'review_close',jsonb_build_object('closure_id',closure,'actual_millimes',60000));
 perform public.aw_finance_command(gen_random_uuid(),'review_close',jsonb_build_object('closure_id',closure2,'actual_millimes',25000));
 j:=public.aw_finance_overview();
 if not exists(select 1 from jsonb_array_elements(j->'closures') x where x->>'id'=closure::text and (x->'snapshot'->>'funds_millimes')::bigint=100000 and (x->'snapshot'->>'expenses_millimes')::bigint=40000) then raise exception 'session one snapshot';end if;
 if not exists(select 1 from jsonb_array_elements(j->'closures') x where x->>'id'=closure2::text and (x->'snapshot'->>'funds_millimes')::bigint=25000 and (x->'snapshot'->>'expenses_millimes')::bigint=0) then raise exception 'session two snapshot';end if;
 j:=public.aw_truck_fund_overview(null);
 if (j->>'central_available_millimes')::bigint<>base-90000 then raise exception 'end of day return incorrect';end if;
 if not exists(select 1 from jsonb_array_elements(j->'requests') x where x->>'id'=refusal::text and x->>'status'='rejected') then raise exception 'rejected state missing';end if;
end $$;
reset role;
do $$
begin
 if (select count(*) from aw_private.cash_movements where kind in ('truck_fund_out','truck_fund_in') and actor_id='5f000000-0000-4000-8000-000000000001')<>6 or (select sum(amount_millimes) from aw_private.cash_movements where kind in ('truck_fund_out','truck_fund_in') and actor_id='5f000000-0000-4000-8000-000000000001')<>0 then raise exception 'transfer not balanced';end if;
 if has_function_privilege('anon','public.aw_truck_fund_command(uuid,text,jsonb)','EXECUTE') or has_table_privilege('authenticated','aw_private.truck_funds','INSERT') then raise exception 'fund grants';end if;
end $$;
rollback;
select 'PASS: two same-day sessions, authorization, independent snapshots, funding, fuel, handovers, replay, cancellation and rollback' as result;
