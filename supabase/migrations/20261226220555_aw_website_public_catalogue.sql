-- Public website: isolated, explicit publication; no access to operating data.
create table public.website_settings (
  id integer primary key default 1 check (id=1),
  catalogue_live boolean not null default false,
  individuals_enabled boolean not null default true,
  phone text not null default '29925591' check (phone ~ '^[0-9]{8}$'),
  zones_fr text not null default 'Ezzahra, Ben Arous' check (char_length(btrim(zones_fr)) between 1 and 250),
  zones_ar text not null default 'الزهراء، بن عروس' check (char_length(btrim(zones_ar)) between 1 and 250),
  hero_line1_fr text not null default 'L''eau.' check (char_length(btrim(hero_line1_fr)) between 1 and 60),
  hero_line2_fr text not null default 'À votre portée.' check (char_length(btrim(hero_line2_fr)) between 1 and 80),
  hero_line1_ar text not null default 'الماء.' check (char_length(btrim(hero_line1_ar)) between 1 and 60),
  hero_line2_ar text not null default 'بين أيديكم.' check (char_length(btrim(hero_line2_ar)) between 1 and 80),
  hero_desc_fr text not null default 'Les marques que vous aimez, en packs. Un partenaire pour vos approvisionnements, à Ezzahra et selon votre zone.' check (char_length(btrim(hero_desc_fr)) between 1 and 400),
  hero_desc_ar text not null default 'علامات المياه المفضلة لديكم بالباكات. شريك لتزويد محلاتكم واحتياجاتكم، في الزهراء وحسب منطقتكم.' check (char_length(btrim(hero_desc_ar)) between 1 and 400)
);
insert into public.website_settings(id) values (1);

create table public.website_products (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null unique references public.products(id) on delete cascade,
  brand text not null check (char_length(btrim(brand)) between 1 and 80),
  name text not null check (char_length(btrim(name)) between 1 and 120),
  size_ml integer not null check (size_ml between 1 and 1000000),
  bottles_per_pack integer not null check (bottles_per_pack between 1 and 1000),
  image_data text check (image_data is null or (char_length(image_data)<=160000 and image_data ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/=]+$')),
  published boolean not null default false
);

create table public.website_offers (
  id uuid primary key default gen_random_uuid(),
  title_fr text not null check (char_length(btrim(title_fr)) between 1 and 120),
  title_ar text not null check (char_length(btrim(title_ar)) between 1 and 120),
  body_fr text not null check (char_length(btrim(body_fr)) between 1 and 500),
  body_ar text not null check (char_length(btrim(body_ar)) between 1 and 500),
  starts_on date,
  ends_on date,
  published boolean not null default false,
  check (starts_on is null or ends_on is null or starts_on<=ends_on)
);
alter table public.website_settings enable row level security;
alter table public.website_products enable row level security;
alter table public.website_offers enable row level security;

revoke all on public.website_settings,public.website_products,public.website_offers from public,anon,authenticated,service_role;
grant select on public.website_settings,public.website_offers to anon,authenticated;
grant select (id,brand,name,size_ml,bottles_per_pack,image_data,published) on public.website_products to anon;
grant select,insert,update on public.website_products,public.website_offers to authenticated;
grant update on public.website_settings to authenticated;
grant select,insert,update,delete on public.website_settings,public.website_products,public.website_offers to service_role;

create policy website_settings_public on public.website_settings for select to anon,authenticated using (true);
create policy website_settings_admin_update on public.website_settings for update to authenticated using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()));
create policy website_products_public on public.website_products for select to anon,authenticated using (published and (select catalogue_live from public.website_settings where id=1));
create policy website_products_admin_read on public.website_products for select to authenticated using ((select aw_private.is_active_admin()));
create policy website_products_admin_insert on public.website_products for insert to authenticated with check ((select aw_private.is_active_admin()) and (not published or exists(select 1 from public.products p where p.id=product_id and p.active)));
create policy website_products_admin_update on public.website_products for update to authenticated using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()) and (not published or exists(select 1 from public.products p where p.id=product_id and p.active)));
create policy website_offers_public on public.website_offers for select to anon,authenticated using (
  published and (starts_on is null or starts_on <= (now() at time zone 'Africa/Tunis')::date)
  and (ends_on is null or ends_on >= (now() at time zone 'Africa/Tunis')::date)
);
create policy website_offers_admin_read on public.website_offers for select to authenticated using ((select aw_private.is_active_admin()));
create policy website_offers_admin_insert on public.website_offers for insert to authenticated with check ((select aw_private.is_active_admin()));
create policy website_offers_admin_update on public.website_offers for update to authenticated using ((select aw_private.is_active_admin())) with check ((select aw_private.is_active_admin()));

-- Retiring an operational product withdraws its public listing; other edits
-- intentionally require an explicit public refresh so a price/photo edit
-- cannot accidentally publish information.
create function aw_private.withdraw_website_product() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
  update public.website_products set published=false where product_id=new.id and published;
  return new;
end;
$$;
revoke all on function aw_private.withdraw_website_product() from public,anon,authenticated,service_role;
create trigger website_product_retired after update of active on public.products
for each row when (old.active and not new.active) execute function aw_private.withdraw_website_product();
