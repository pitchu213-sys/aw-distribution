-- Mission 02-A. Dedicated AW Distribution development database only.
-- No purchase, payment, inventory movement or real personal data is introduced.
create schema aw_private;
revoke all on schema aw_private from public, anon, authenticated, service_role;
grant usage on schema aw_private to authenticated;

create table public.profiles (
  user_id uuid primary key references auth.users(id) on delete restrict,
  username text not null unique check (username ~ '^[a-z0-9][a-z0-9_.-]{2,39}$'),
  display_name text not null check (char_length(btrim(display_name)) between 1 and 100),
  role text not null check (role in ('admin', 'driver')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (user_id, role)
);

create table public.trucks (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9][A-Z0-9-]{1,19}$'),
  name text not null check (char_length(btrim(name)) between 1 and 100),
  registration text check (registration is null or char_length(btrim(registration)) between 1 and 50),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Driver identities are separate from the truck; a closed assignment is history.
create table public.driver_assignments (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null,
  driver_role text not null default 'driver' check (driver_role = 'driver'),
  truck_id uuid not null references public.trucks(id) on delete restrict,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (driver_id, driver_role) references public.profiles(user_id, role) on delete restrict,
  check (ended_at is null or ended_at >= started_at)
);
create unique index driver_assignments_one_open_driver on public.driver_assignments(driver_id) where ended_at is null;
create unique index driver_assignments_one_open_truck on public.driver_assignments(truck_id) where ended_at is null;
create index driver_assignments_driver_history on public.driver_assignments(driver_id, started_at desc);
create index driver_assignments_truck_history on public.driver_assignments(truck_id, started_at desc);

create table public.locations (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9][A-Z0-9-]{1,29}$'),
  name text not null check (char_length(btrim(name)) between 1 and 100),
  kind text not null check (kind in ('depot','truck','transit')),
  truck_id uuid unique references public.trucks(id) on delete restrict,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check ((kind = 'truck') = (truck_id is not null))
);

-- The helpers need to see authorization rows unaffected by the policies which
-- invoke them. Keep them in a non-exposed schema, with a fixed search path,
-- fully-qualified references and no user-supplied identity. They only return
-- booleans for the current authenticated subject. No general-purpose RPC.
create function aw_private.is_active_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and coalesce((select auth.jwt())->>'is_anonymous','false') <> 'true'
    and exists (
      select 1 from public.profiles p
      where p.user_id = (select auth.uid()) and p.active and p.role = 'admin'
    );
$$;

create function aw_private.can_read_truck(p_truck_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and coalesce((select auth.jwt())->>'is_anonymous','false') <> 'true'
    and exists (
      select 1 from public.profiles p
      join public.driver_assignments a on a.driver_id = p.user_id
      join public.trucks t on t.id = a.truck_id
      where p.user_id = (select auth.uid()) and p.active and p.role = 'driver'
        and t.active and a.truck_id = p_truck_id
        and a.ended_at is null and a.started_at <= now()
    );
$$;
revoke all on function aw_private.is_active_admin() from public, anon, authenticated, service_role;
revoke all on function aw_private.can_read_truck(uuid) from public, anon, authenticated, service_role;
grant execute on function aw_private.is_active_admin() to authenticated;
grant execute on function aw_private.can_read_truck(uuid) to authenticated;

alter table public.profiles enable row level security;
alter table public.trucks enable row level security;
alter table public.driver_assignments enable row level security;
alter table public.locations enable row level security;

-- No direct browser/mobile writes, even for an authenticated admin. Future
-- server-only mutations need a validated session, admin/driver scope, and audit.
revoke all on table public.profiles, public.trucks, public.driver_assignments, public.locations
  from public, anon, authenticated, service_role;
grant select on table public.profiles, public.trucks, public.driver_assignments, public.locations to authenticated;
grant select, insert, update on table public.profiles, public.trucks, public.driver_assignments, public.locations to service_role;

create policy profiles_scoped_read on public.profiles for select to authenticated
using (
  (select aw_private.is_active_admin())
  or (active and user_id = (select auth.uid())
      and coalesce((select auth.jwt())->>'is_anonymous','false') <> 'true')
);
create policy trucks_scoped_read on public.trucks for select to authenticated
using ((select aw_private.is_active_admin()) or aw_private.can_read_truck(id));
create policy assignments_scoped_read on public.driver_assignments for select to authenticated
using (
  (select aw_private.is_active_admin())
  or (driver_id = (select auth.uid()) and ended_at is null
      and started_at <= now() and aw_private.can_read_truck(truck_id))
);
create policy locations_scoped_read on public.locations for select to authenticated
using (
  (select aw_private.is_active_admin())
  or (active and kind = 'truck' and aw_private.can_read_truck(truck_id))
);

comment on table public.profiles is 'Minimal authorization profile. Passwords, emails and recovery remain in Supabase Auth.';
comment on table public.driver_assignments is 'One open assignment per driver and truck. Close rather than overwrite historical assignments.';
comment on table public.locations is 'Physical or transit stock locations; no stock balances or purchase costs in this table.';
comment on schema aw_private is 'Internal authorization helpers. Never expose this schema in Data API settings.';

-- Initial business topology agreed in the brief; no vehicle registrations,
-- identities, customers, stock quantities, financial or tax data.
insert into public.trucks (code,name) values ('CAM-01','Camion 01'), ('CAM-02','Camion 02');
insert into public.locations (code,name,kind) values ('DEPOT','Dépôt central','depot');
insert into public.locations (code,name,kind,truck_id)
select code, name, 'truck', id from public.trucks
where code in ('CAM-01','CAM-02');
