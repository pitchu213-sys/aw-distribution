-- Mission 11-A: opt-in guest order intake; no stock, sales or payments.
alter table public.website_settings add column orders_enabled boolean not null default false;
alter table public.website_products add column public_price_millimes bigint check (public_price_millimes between 1 and 100000000);
grant select (public_price_millimes) on public.website_products to anon;

create table public.website_delivery_zones (
 id uuid primary key default gen_random_uuid(),
 name_fr text not null check (char_length(btrim(name_fr)) between 1 and 100),
 name_ar text not null check (char_length(btrim(name_ar)) between 1 and 100),
 min_pro_packs integer not null default 1 check (min_pro_packs between 1 and 10000),
 min_home_packs integer not null default 1 check (min_home_packs between 1 and 10000),
 active boolean not null default true
);
create unique index website_zone_name_fr_unique on public.website_delivery_zones(lower(btrim(name_fr)));
alter table public.website_delivery_zones enable row level security;
revoke all on public.website_delivery_zones from public,anon,authenticated,service_role;
grant select on public.website_delivery_zones to anon,authenticated;
grant insert,update on public.website_delivery_zones to authenticated;
grant all on public.website_delivery_zones to service_role;
create policy website_zones_public_read on public.website_delivery_zones for select to anon,authenticated using (active);
create policy website_zones_admin_read on public.website_delivery_zones for select to authenticated using ((select aw_private.is_active_admin()));
create policy website_zones_admin_insert on public.website_delivery_zones for insert to authenticated with check ((select aw_private.is_active_admin()));
create policy website_zones_admin_update on public.website_delivery_zones for update to authenticated using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()));

create table public.website_orders (
 id uuid primary key default gen_random_uuid(),
 request_id uuid not null unique,
 reference text not null unique,
 created_at timestamptz not null default now(),
 status text not null default 'pending' check (status='pending'),
 customer_name text not null check (char_length(btrim(customer_name)) between 2 and 100),
 phone text not null check (phone ~ '^[0-9]{8}$'),
 audience text not null check (audience in ('pro','home')),
 zone_id uuid not null references public.website_delivery_zones(id) on delete restrict,
 zone_fr text not null,
 zone_ar text not null,
 address text not null check (char_length(btrim(address)) between 5 and 300),
 notes text not null default '' check (char_length(notes)<=500),
 requested_date date,
 total_packs integer not null check (total_packs between 1 and 10000),
 indicative_total_millimes bigint check (indicative_total_millimes>=0),
 delivery_fee_millimes bigint not null default 0 check (delivery_fee_millimes=0)
);
create index website_orders_zone_idx on public.website_orders(zone_id);
create index website_orders_created_idx on public.website_orders(created_at desc);
create index website_orders_phone_created_idx on public.website_orders(phone,created_at desc);
create table public.website_order_items (
 order_id uuid not null references public.website_orders(id) on delete restrict,
 website_product_id uuid not null,
 product_id uuid not null references public.products(id) on delete restrict,
 brand text not null,name text not null,
 size_ml integer not null,bottles_per_pack integer not null,
 quantity integer not null check (quantity between 1 and 9999),
 price_millimes bigint check (price_millimes between 1 and 100000000),
 primary key(order_id,website_product_id)
);
create index website_order_items_product_idx on public.website_order_items(product_id);
alter table public.website_orders enable row level security;
alter table public.website_order_items enable row level security;
revoke all on public.website_orders,public.website_order_items from public,anon,authenticated,service_role;
grant select on public.website_orders,public.website_order_items to authenticated;
grant select,insert,update on public.website_orders,public.website_order_items to service_role;
create policy website_orders_admin_read on public.website_orders for select to authenticated using ((select aw_private.is_active_admin()));
create policy website_order_items_admin_read on public.website_order_items for select to authenticated using ((select aw_private.is_active_admin()));

-- The only guest write path. The exposed wrapper is invoker; the narrow
-- definer lives in its own unexposed schema. Guests cannot read order tables.
create schema aw_web_intake;
revoke all on schema aw_web_intake from public,anon,authenticated,service_role;
grant usage on schema aw_web_intake to anon;
create function aw_web_intake.submit_order(
 p_request_id uuid, p_name text, p_phone text, p_audience text,
 p_zone_id uuid, p_address text, p_notes text, p_requested_date date, p_items jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 cfg public.website_settings%rowtype;
 zone public.website_delivery_zones%rowtype;
 prod public.website_products%rowtype;
 line jsonb;
 lines jsonb:='[]'::jsonb;
 seen uuid[]:='{}'::uuid[];
 listing_id uuid;
 qty integer;
 packs integer:=0;
 total bigint:=0;
 complete_price boolean:=true;
 order_id uuid:=gen_random_uuid();
 ref text;
 prior public.website_orders%rowtype;
 today date:=(now() at time zone 'Africa/Tunis')::date;
begin
 -- Guests are deliberately anonymous. The function is not executable by
 -- authenticated accounts (including drivers or anonymous Auth users).
 if auth.uid() is not null then raise exception 'ORDER_FORBIDDEN'; end if;
 if p_request_id is null or p_zone_id is null or p_name is null or char_length(btrim(p_name)) not between 2 and 100
  or p_phone is null or p_phone !~ '^[0-9]{8}$' or p_audience is null or p_audience not in ('pro','home')
  or p_address is null or char_length(btrim(p_address)) not between 5 and 300
  or char_length(coalesce(p_notes,''))>500 or p_items is null or jsonb_typeof(p_items)<>'array'
 then raise exception 'ORDER_INVALID'; end if;
 if jsonb_array_length(p_items) not between 1 and 30 or pg_column_size(p_items)>12000 then raise exception 'ORDER_INVALID'; end if;
 if p_requested_date is not null and (p_requested_date<today or p_requested_date>today+60) then raise exception 'ORDER_DATE'; end if;
 -- Serializes submissions only, not existing business transactions.
 perform pg_advisory_xact_lock(20261227,11);
 select * into prior from public.website_orders where request_id=p_request_id;
 if found then
  if prior.phone<>p_phone then raise exception 'ORDER_INVALID'; end if;
  return jsonb_build_object('reference',prior.reference,'total_packs',prior.total_packs,'indicative_total_millimes',prior.indicative_total_millimes);
 end if;
 select * into cfg from public.website_settings where id=1 for share;
 if not found or not cfg.orders_enabled or not cfg.catalogue_live then raise exception 'ORDER_DISABLED'; end if;
 if p_audience='home' and not cfg.individuals_enabled then raise exception 'ORDER_PROFILE'; end if;
 select * into zone from public.website_delivery_zones where id=p_zone_id and active for share;
 if not found then raise exception 'ORDER_ZONE'; end if;
 if (select count(*) from public.website_orders where phone=p_phone and created_at>now()-interval '1 hour')>=6
 or (select count(*) from public.website_orders where created_at>now()-interval '10 minutes')>=100
 then raise exception 'ORDER_RATE'; end if;
 for line in select value from jsonb_array_elements(p_items)
 loop
  if jsonb_typeof(line)<>'object' or line->>'id' is null or line->>'id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   or line->>'quantity' is null or line->>'quantity' !~ '^[1-9][0-9]{0,3}$' then raise exception 'ORDER_INVALID'; end if;
  listing_id:=(line->>'id')::uuid; qty:=(line->>'quantity')::integer;
  if listing_id=any(seen) then raise exception 'ORDER_INVALID'; end if;
  seen:=array_append(seen,listing_id);
  select * into prod from public.website_products where id=listing_id and published for share;
  if not found then raise exception 'ORDER_PRODUCT'; end if;
  packs:=packs+qty;
  if packs>10000 then raise exception 'ORDER_INVALID'; end if;
  if prod.public_price_millimes is null then complete_price:=false; else total:=total+qty*prod.public_price_millimes; end if;
  -- All snapshots are copied from approved listings, never from the request.
  lines:=lines||jsonb_build_array(jsonb_build_object('listing',prod.id,'product',prod.product_id,'brand',prod.brand,'name',prod.name,'size',prod.size_ml,'pack',prod.bottles_per_pack,'quantity',qty,'price',prod.public_price_millimes));
 end loop;
 if packs<(case when p_audience='pro' then zone.min_pro_packs else zone.min_home_packs end) then raise exception 'ORDER_MINIMUM'; end if;
 ref:='WEB-'||upper(substr(replace(order_id::text,'-',''),1,16));
 insert into public.website_orders(id,request_id,reference,customer_name,phone,audience,zone_id,zone_fr,zone_ar,address,notes,requested_date,total_packs,indicative_total_millimes)
 values(order_id,p_request_id,ref,btrim(p_name),p_phone,p_audience,zone.id,zone.name_fr,zone.name_ar,btrim(p_address),btrim(coalesce(p_notes,'')),p_requested_date,packs,case when complete_price then total else null end);
 insert into public.website_order_items(order_id,website_product_id,product_id,brand,name,size_ml,bottles_per_pack,quantity,price_millimes)
 select order_id,(x->>'listing')::uuid,(x->>'product')::uuid,x->>'brand',x->>'name',(x->>'size')::int,(x->>'pack')::int,(x->>'quantity')::int,(x->>'price')::bigint from jsonb_array_elements(lines) x;
 return jsonb_build_object('reference',ref,'total_packs',packs,'indicative_total_millimes',case when complete_price then total else null end);
end;
$$;
revoke all on function aw_web_intake.submit_order(uuid,text,text,text,uuid,text,text,date,jsonb) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.submit_order(uuid,text,text,text,uuid,text,text,date,jsonb) to anon;
create function public.website_submit_order(p_request_id uuid,p_name text,p_phone text,p_audience text,p_zone_id uuid,p_address text,p_notes text,p_requested_date date,p_items jsonb)
returns jsonb language sql security invoker set search_path='' as $$
 select aw_web_intake.submit_order(p_request_id,p_name,p_phone,p_audience,p_zone_id,p_address,p_notes,p_requested_date,p_items);
$$;
revoke all on function public.website_submit_order(uuid,text,text,text,uuid,text,text,date,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.website_submit_order(uuid,text,text,text,uuid,text,text,date,jsonb) to anon;
