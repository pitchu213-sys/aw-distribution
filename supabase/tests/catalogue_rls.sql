-- Test in dedicated AW development/QA database only. All rows rollback.
begin;
insert into auth.users(id,email) values
('4a000000-0000-4000-8000-000000000001','aw-rls-catalog-admin@example.invalid'),
('4a000000-0000-4000-8000-000000000002','aw-rls-catalog-driver@example.invalid'),
('4a000000-0000-4000-8000-000000000003','aw-rls-catalog-disabled@example.invalid');
insert into public.profiles(user_id,username,display_name,role,active) values
('4a000000-0000-4000-8000-000000000001','aw_test_cat_admin','Test Admin','admin',true),
('4a000000-0000-4000-8000-000000000002','aw_test_cat_driver','Test Driver','driver',true),
('4a000000-0000-4000-8000-000000000003','aw_test_cat_disabled','Test Disabled','admin',false);

set local role authenticated;
select set_config('request.jwt.claim.sub','4a000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"4a000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}',true);

insert into public.products(code,brand,name,category,size_ml,bottles_per_pack,packs_per_pallet,sale_price_per_pack_millimes)
values ('TEST-CAT-P01','Test','Test water','water',1500,6,84,4200);
insert into public.suppliers(code,name,phone,address) values ('TEST-CAT-S01','Test supplier',null,null);

do $$
begin
  if not exists(select 1 from public.products where code='TEST-CAT-P01' and sale_price_per_pack_millimes =4200 and version=1) then raise exception 'admin product create/read'; end if;
  if not exists(select 1 from public.products where code='TEST-CAT-P01' and sale_price_pack_millimes is null and 10*sale_price_per_pack_millimes=42000) then raise exception 'pack invoice calculation failed'; end if;
  begin
    update public.products set sale_price_pack_millimes=4200 where code='TEST-CAT-P01';
    raise exception 'legacy pack price write accepted';
  exception when insufficient_privilege then null;
  end;
  if not exists(select 1 from public.suppliers where code='TEST-CAT-S01') then raise exception 'admin supplier create/read'; end if;
  begin
    insert into public.products(code,brand,name,size_ml,bottles_per_pack) values ('TEST-CAT-P01','Test','Duplicate',1500,6);
    raise exception 'duplicate product accepted';
  exception when unique_violation then null;
  end;
  begin
    insert into public.suppliers(code,name) values ('TEST-CAT-S01','Duplicate');
    raise exception 'duplicate supplier accepted';
  exception when unique_violation then null;
  end;
  begin
    insert into public.products(code,brand,name,size_ml,bottles_per_pack) values ('TEST-CAT-INVALID','Test','Invalid',1500,0);
    raise exception 'zero pack size accepted';
  exception when check_violation then null;
  end;
  begin
    update public.products set sale_price_per_pack_millimes=-1 where code='TEST-CAT-P01';
    raise exception 'negative price accepted';
  exception when check_violation then null;
  end;
  begin
    update public.products set version=99 where code='TEST-CAT-P01';
    raise exception 'protected version update accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.products where code='TEST-CAT-P01';
    raise exception 'product deletion accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.suppliers where code='TEST-CAT-S01';
    raise exception 'supplier deletion accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from aw_private.catalogue_audit;
    raise exception 'private audit read accepted';
  exception when insufficient_privilege then null;
  end;
end $$;

update public.products set sale_price_per_pack_millimes=4350 where code='TEST-CAT-P01' and version=1;
update public.products set active=false where code='TEST-CAT-P01' and version=2;
update public.suppliers set name='Test supplier updated' where code='TEST-CAT-S01' and version=1;
do $$
declare n integer;
begin
  if not exists(select 1 from public.products where code='TEST-CAT-P01' and not active and sale_price_per_pack_millimes=4350 and version=3) then raise exception 'version/archive/price update failed'; end if;
  if not exists(select 1 from public.suppliers where code='TEST-CAT-S01' and version=2) then raise exception 'supplier version update failed'; end if;
  update public.products set sale_price_per_pack_millimes=4800 where code='TEST-CAT-P01' and version=1;
  get diagnostics n=row_count;
  if n<>0 then raise exception 'stale UI update accepted'; end if;
end $$;

select set_config('request.jwt.claim.sub','4a000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"4a000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":false}',true);
do $$
declare n integer;
begin
  if exists(select 1 from public.products) or exists(select 1 from public.suppliers) then raise exception 'driver can read catalogue'; end if;
  begin
    insert into public.products(code,brand,name,size_ml,bottles_per_pack) values ('TEST-CAT-BAD','Bad','Bad',1000,6);
    raise exception 'driver product insert accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.suppliers(code,name) values ('TEST-CAT-BAD','Bad');
    raise exception 'driver supplier insert accepted';
  exception when insufficient_privilege then null;
  end;
  update public.products set active=true where code='TEST-CAT-P01';
  get diagnostics n=row_count;
  if n<>0 then raise exception 'driver product update accepted'; end if;
  update public.suppliers set active=false where code='TEST-CAT-S01';
  get diagnostics n=row_count;
  if n<>0 then raise exception 'driver supplier update accepted'; end if;
end $$;

select set_config('request.jwt.claim.sub','4a000000-0000-4000-8000-000000000003',true);
select set_config('request.jwt.claims','{"sub":"4a000000-0000-4000-8000-000000000003","role":"authenticated","is_anonymous":false}',true);
do $$
begin
  if exists(select 1 from public.products) or exists(select 1 from public.suppliers) then raise exception 'disabled admin can read'; end if;
  begin
    insert into public.suppliers(code,name) values ('TEST-CAT-BAD','Bad');
    raise exception 'disabled admin insert accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
set local role anon;
do $$
begin
  begin
    perform 1 from public.products;
    raise exception 'anon product read accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.suppliers;
    raise exception 'anon supplier read accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
do $$
begin
  if (select count(*) from aw_private.catalogue_audit where actor_id='4a000000-0000-4000-8000-000000000001')<>5 then raise exception 'audit count mismatch'; end if;
  if not exists(select 1 from aw_private.catalogue_audit where actor_id='4a000000-0000-4000-8000-000000000001' and entity='products' and operation='UPDATE' and before_row->>'sale_price_per_pack_millimes'='4200' and after_row->>'sale_price_per_pack_millimes'='4350') then raise exception 'exact price revision not audited'; end if;
end $$;
rollback;
select 'PASS: admin CRUD/archive, exact pack pricing, legacy write denied, constraints, stale update, actor audit, driver/disabled/anon denial; fixtures rolled back' as result;
