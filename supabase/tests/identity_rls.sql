-- Run only in AW's development / QA database, as postgres. This transaction
-- uses synthetic Auth rows with no login credentials and rolls back everything.
-- These tests exercise PostgreSQL role/JWT contexts, NOT a real sign-in.
begin;

insert into auth.users (id,email) values
('3a000000-0000-4000-8000-000000000001','aw-rls-admin@example.invalid'),
('3a000000-0000-4000-8000-000000000002','aw-rls-driver1@example.invalid'),
('3a000000-0000-4000-8000-000000000003','aw-rls-driver2@example.invalid'),
('3a000000-0000-4000-8000-000000000004','aw-rls-disabled@example.invalid'),
('3a000000-0000-4000-8000-000000000005','aw-rls-unassigned@example.invalid');

insert into public.profiles(user_id,username,display_name,role,active) values
('3a000000-0000-4000-8000-000000000001','aw_test_admin','Test Admin','admin',true),
('3a000000-0000-4000-8000-000000000002','aw_test_driver1','Test Driver 1','driver',true),
('3a000000-0000-4000-8000-000000000003','aw_test_driver2','Test Driver 2','driver',true),
('3a000000-0000-4000-8000-000000000004','aw_test_disabled','Test Disabled','driver',false),
('3a000000-0000-4000-8000-000000000005','aw_test_unassigned','Test Unassigned','driver',true);

insert into public.trucks(id,code,name) values
('3b000000-0000-4000-8000-000000000001','TEST-RLS-01','Test Truck 1'),
('3b000000-0000-4000-8000-000000000002','TEST-RLS-02','Test Truck 2'),
('3b000000-0000-4000-8000-000000000003','TEST-RLS-03','Test Disabled Driver Truck');

insert into public.locations(code,name,kind,truck_id)
select code,name,'truck',id from public.trucks where code like 'TEST-RLS-%';

-- Closed history for driver 1 in truck 2, then one current assignment each.
insert into public.driver_assignments(driver_id,truck_id,started_at,ended_at)
values ('3a000000-0000-4000-8000-000000000002','3b000000-0000-4000-8000-000000000002',now()-interval '2 days',now()-interval '1 day');
insert into public.driver_assignments(driver_id,truck_id) values
('3a000000-0000-4000-8000-000000000002','3b000000-0000-4000-8000-000000000001'),
('3a000000-0000-4000-8000-000000000003','3b000000-0000-4000-8000-000000000002'),
('3a000000-0000-4000-8000-000000000004','3b000000-0000-4000-8000-000000000003');

-- Business constraints: simultaneous open assignment, administrator assigned
-- as driver, and invalid physical location must all be rejected.
do $$
begin
  begin
    insert into public.driver_assignments(driver_id,truck_id)
    values ('3a000000-0000-4000-8000-000000000002','3b000000-0000-4000-8000-000000000003');
    raise exception 'duplicate open driver assignment was accepted';
  exception when unique_violation then null;
  end;
  begin
    insert into public.driver_assignments(driver_id,truck_id)
    values ('3a000000-0000-4000-8000-000000000005','3b000000-0000-4000-8000-000000000001');
    raise exception 'duplicate open truck assignment was accepted';
  exception when unique_violation then null;
  end;
  begin
    insert into public.driver_assignments(driver_id,truck_id)
    values ('3a000000-0000-4000-8000-000000000001',(select id from public.trucks where code='CAM-01'));
    raise exception 'admin assignment was accepted';
  exception when foreign_key_violation then null;
  end;
  begin
    insert into public.locations(code,name,kind) values ('TEST-NO-TRUCK','Invalid','truck');
    raise exception 'truck location without truck was accepted';
  exception when check_violation then null;
  end;
end $$;

set local role anon;
do $$
begin
  if has_table_privilege(current_user,'public.profiles','SELECT') then raise exception 'anon profile grant'; end if;
  if has_table_privilege(current_user,'public.trucks','SELECT') then raise exception 'anon truck grant'; end if;
  if has_table_privilege(current_user,'public.locations','SELECT') then raise exception 'anon location grant'; end if;
  if has_table_privilege(current_user,'public.driver_assignments','SELECT') then raise exception 'anon assignment grant'; end if;
  if has_schema_privilege(current_user,'aw_private','USAGE') then raise exception 'anon helper schema grant'; end if;
  begin
    perform 1 from public.trucks;
    raise exception 'anon read unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','3a000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"3a000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);
do $$
begin
  if (select count(*) from public.profiles where username like 'aw_test_%') <> 5 then raise exception 'admin profile visibility'; end if;
  if (select count(*) from public.trucks where code like 'TEST-RLS-%') <> 3 then raise exception 'admin truck visibility'; end if;
  if (select count(*) from public.locations where code like 'TEST-RLS-%') <> 3 then raise exception 'admin location visibility'; end if;
  if (select count(*) from public.driver_assignments where driver_id::text like '3a000000-%') <> 4 then raise exception 'admin assignment history'; end if;
  if has_table_privilege(current_user,'public.profiles','UPDATE') or has_table_privilege(current_user,'public.trucks','INSERT') then raise exception 'admin direct write grant'; end if;
end $$;

select set_config('request.jwt.claim.sub','3a000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"3a000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":false}',true);
do $$
begin
  if (select count(*) from public.profiles) <> 1 then raise exception 'driver 1 profile scope'; end if;
  if (select count(*) from public.trucks) <> 1 or not exists(select 1 from public.trucks where code='TEST-RLS-01') then raise exception 'driver 1 truck scope'; end if;
  if (select count(*) from public.locations) <> 1 or not exists(select 1 from public.locations where code='TEST-RLS-01') then raise exception 'driver 1 location scope'; end if;
  if (select count(*) from public.driver_assignments) <> 1 then raise exception 'driver 1 assignment scope/history'; end if;
  if aw_private.is_active_admin() or aw_private.can_read_truck('3b000000-0000-4000-8000-000000000002') then raise exception 'driver 1 scope helper'; end if;
  begin
    update public.profiles set role='admin' where user_id=auth.uid();
    raise exception 'driver role escalation accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.driver_assignments set truck_id='3b000000-0000-4000-8000-000000000002' where driver_id=auth.uid();
    raise exception 'driver reassignment accepted';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub','3a000000-0000-4000-8000-000000000003',true);
select set_config('request.jwt.claims','{"sub":"3a000000-0000-4000-8000-000000000003","role":"authenticated","is_anonymous":false}',true);
do $$
begin
  if (select count(*) from public.profiles) <> 1 then raise exception 'driver 2 profile scope'; end if;
  if (select count(*) from public.trucks) <> 1 or not exists(select 1 from public.trucks where code='TEST-RLS-02') then raise exception 'driver 2 truck scope'; end if;
  if (select count(*) from public.locations) <> 1 or not exists(select 1 from public.locations where code='TEST-RLS-02') then raise exception 'driver 2 location scope'; end if;
  if (select count(*) from public.driver_assignments) <> 1 then raise exception 'driver 2 assignment scope'; end if;
  if aw_private.can_read_truck('3b000000-0000-4000-8000-000000000001') then raise exception 'driver 2 cross truck helper'; end if;
end $$;

select set_config('request.jwt.claim.sub','3a000000-0000-4000-8000-000000000004',true);
select set_config('request.jwt.claims','{"sub":"3a000000-0000-4000-8000-000000000004","role":"authenticated","is_anonymous":false}',true);
do $$
begin
  if (select count(*) from public.profiles) <> 0 or (select count(*) from public.trucks) <> 0 or
     (select count(*) from public.locations) <> 0 or (select count(*) from public.driver_assignments) <> 0 then raise exception 'disabled account still sees rows'; end if;
end $$;

select set_config('request.jwt.claim.sub','3a000000-0000-4000-8000-000000000005',true);
select set_config('request.jwt.claims','{"sub":"3a000000-0000-4000-8000-000000000005","role":"authenticated","is_anonymous":false}',true);
do $$
begin
  if (select count(*) from public.profiles) <> 1 or (select count(*) from public.trucks) <> 0 or
     (select count(*) from public.locations) <> 0 or (select count(*) from public.driver_assignments) <> 0 then raise exception 'unassigned driver scope'; end if;
end $$;

-- Even if a subject happened to match an existing profile, an anonymous Auth
-- session must never see the profile or its truck.
select set_config('request.jwt.claim.sub','3a000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"3a000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":true}',true);
do $$
begin
  if (select count(*) from public.profiles) <> 0 or (select count(*) from public.trucks) <> 0 or
     (select count(*) from public.locations) <> 0 or (select count(*) from public.driver_assignments) <> 0 then raise exception 'anonymous Auth scope'; end if;
end $$;
reset role;

rollback;
select 'PASS: identity constraints, admin, 2 isolated drivers, disabled, unassigned, anonymous, escalation denied; fixtures rolled back' as result;
