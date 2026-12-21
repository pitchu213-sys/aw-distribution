-- Mission 03-A: editable, audited reference data only.
-- No stock balance, purchase invoice, tax, customer debt or monetary movement.

create table public.products (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9][A-Z0-9._-]{1,39}$'),
  brand text not null check (brand = btrim(brand) and char_length(brand) between 1 and 80),
  name text not null check (name = btrim(name) and char_length(name) between 1 and 120),
  category text not null default 'water' check (category in ('water','soft_drink','other')),
  size_ml integer not null check (size_ml between 1 and 1000000),
  bottles_per_pack integer not null check (bottles_per_pack between 1 and 1000),
  packs_per_pallet integer check (packs_per_pallet between 1 and 10000),
  sale_price_pack_millimes bigint check (sale_price_pack_millimes between 1 and 999999999999),
  active boolean not null default true,
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.suppliers (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9][A-Z0-9._-]{1,39}$'),
  name text not null check (name = btrim(name) and char_length(name) between 1 and 120),
  phone text check (phone is null or (phone = btrim(phone) and char_length(phone) between 1 and 40)),
  address text check (address is null or (address = btrim(address) and char_length(address) between 1 and 300)),
  active boolean not null default true,
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Internal, append-only audit. The API cannot directly read or mutate it.
create table aw_private.catalogue_audit (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null references public.profiles(user_id) on delete restrict,
  entity text not null check (entity in ('products','suppliers')),
  entity_id uuid not null,
  operation text not null check (operation in ('INSERT','UPDATE')),
  before_row jsonb,
  after_row jsonb not null,
  occurred_at timestamptz not null default now(),
  check ((operation='INSERT' and before_row is null) or (operation='UPDATE' and before_row is not null))
);
create index catalogue_audit_actor_idx on aw_private.catalogue_audit(actor_id);
create index catalogue_audit_entity_idx on aw_private.catalogue_audit(entity, entity_id, occurred_at desc);

alter table public.products enable row level security;
alter table public.suppliers enable row level security;
alter table aw_private.catalogue_audit enable row level security;

revoke all on public.products,public.suppliers,aw_private.catalogue_audit
  from public,anon,authenticated,service_role;
grant select on public.products,public.suppliers to authenticated;
grant insert (code,brand,name,category,size_ml,bottles_per_pack,packs_per_pallet,sale_price_pack_millimes,active),
      update (code,brand,name,category,size_ml,bottles_per_pack,packs_per_pallet,sale_price_pack_millimes,active)
  on public.products to authenticated;
grant insert (code,name,phone,address,active), update (code,name,phone,address,active)
  on public.suppliers to authenticated;

create policy products_admin_read on public.products for select to authenticated
using ((select aw_private.is_active_admin()));
create policy products_admin_create on public.products for insert to authenticated
with check ((select aw_private.is_active_admin()));
create policy products_admin_update on public.products for update to authenticated
using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()));
create policy suppliers_admin_read on public.suppliers for select to authenticated
using ((select aw_private.is_active_admin()));
create policy suppliers_admin_create on public.suppliers for insert to authenticated
with check ((select aw_private.is_active_admin()));
create policy suppliers_admin_update on public.suppliers for update to authenticated
using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()));
-- Deliberately no DELETE grants/policies. Use active=false.

create function aw_private.bump_catalogue_version()
returns trigger language plpgsql security invoker set search_path=''
as $$
begin
  new.version := old.version + 1;
  new.updated_at := now();
  return new;
end $$;
revoke all on function aw_private.bump_catalogue_version() from public,anon,authenticated,service_role;

create function aw_private.audit_catalogue_write()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if tg_table_schema <> 'public' or tg_table_name not in ('products','suppliers')
     or tg_op not in ('INSERT','UPDATE') or (select auth.uid()) is null
     or not aw_private.is_active_admin() then
    raise exception 'Catalogue mutation requires an active administrator' using errcode='42501';
  end if;
  insert into aw_private.catalogue_audit(actor_id,entity,entity_id,operation,before_row,after_row)
  values ((select auth.uid()),tg_table_name,new.id,tg_op,
    case when tg_op='UPDATE' then to_jsonb(old) else null end, to_jsonb(new));
  return new;
end $$;
revoke all on function aw_private.audit_catalogue_write() from public,anon,authenticated,service_role;

create trigger products_version before update on public.products for each row execute function aw_private.bump_catalogue_version();
create trigger suppliers_version before update on public.suppliers for each row execute function aw_private.bump_catalogue_version();
create trigger products_audit after insert or update on public.products for each row execute function aw_private.audit_catalogue_write();
create trigger suppliers_audit after insert or update on public.suppliers for each row execute function aw_private.audit_catalogue_write();

comment on table public.products is 'Product reference and optional indicative pack sale price in integer millimes. No purchase costs or tax assumptions.';
comment on table public.suppliers is 'Supplier directory; private to active administrators. No debt, balance or fiscal data.';
comment on table aw_private.catalogue_audit is 'Internal before/after reference-change audit. Never expose via the Data API.';
