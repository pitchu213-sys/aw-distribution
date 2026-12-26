-- Run only on the AW Distribution database. All fixtures and changes roll back.
begin;
do $$
declare
 admin_id uuid;
 driver_id uuid;
 source_id uuid;
 source2_id uuid;
 public_id uuid;
 draft_id uuid;
 active_offer uuid;
 expired_offer uuid;
 future_offer uuid;
 draft_offer uuid;
 affected integer;
begin
 select user_id into admin_id from public.profiles where role='admin' and active limit 1;
 select user_id into driver_id from public.profiles where role='driver' and active limit 1;
 if admin_id is null or driver_id is null then raise exception 'Missing role fixtures'; end if;
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',admin_id,'role','authenticated')::text,true);
 set local role authenticated;
 insert into public.products(code,brand,name,size_ml,bottles_per_pack)
 values ('QA-'||upper(left(gen_random_uuid()::text,8)),'QA','QA visible',1500,6) returning id into source_id;
 insert into public.products(code,brand,name,size_ml,bottles_per_pack)
 values ('QA-'||upper(left(gen_random_uuid()::text,8)),'QA','QA hidden',500,12) returning id into source2_id;
 update public.website_settings set catalogue_live=false where id=1;
 insert into public.website_products(product_id,brand,name,size_ml,bottles_per_pack,published)
 values(source_id,'QA','QA visible',1500,6,true) returning id into public_id;
 insert into public.website_products(product_id,brand,name,size_ml,bottles_per_pack,published)
 values(source2_id,'QA','QA hidden',500,12,false) returning id into draft_id;
 insert into public.website_offers(title_fr,title_ar,body_fr,body_ar,published)
 values('QA active','QA','QA','QA',true) returning id into active_offer;
 insert into public.website_offers(title_fr,title_ar,body_fr,body_ar,published,ends_on)
 values('QA expired','QA','QA','QA',true,current_date-2) returning id into expired_offer;
 insert into public.website_offers(title_fr,title_ar,body_fr,body_ar,published,starts_on)
 values('QA future','QA','QA','QA',true,current_date+2) returning id into future_offer;
 insert into public.website_offers(title_fr,title_ar,body_fr,body_ar,published)
 values('QA draft','QA','QA','QA',false) returning id into draft_offer;
 if (select count(id) from public.website_products where id in(public_id,draft_id))<>2 then raise exception 'Admin cannot see both rows'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 set local role anon;
 if exists(select id from public.website_products where id=public_id) then raise exception 'Catalogue inactive but visible'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',admin_id,'role','authenticated')::text,true);
 set local role authenticated;
 update public.website_settings set catalogue_live=true where id=1;
 reset role;
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 set local role anon;
 if (select count(id) from public.website_products where id in(public_id,draft_id))<>1 or not exists(select id from public.website_products where id=public_id) then raise exception 'Anonymous publication filter failed'; end if;
 if (select count(id) from public.website_offers where id in(active_offer,expired_offer,future_offer,draft_offer))<>1 or not exists(select id from public.website_offers where id=active_offer) then raise exception 'Offer date filter failed'; end if;
 if has_table_privilege('public.products','SELECT') or has_table_privilege('public.product_photos','SELECT') or has_column_privilege('public.website_products','product_id','SELECT') or has_table_privilege('public.website_settings','UPDATE') then raise exception 'Unexpected anonymous grants'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',driver_id::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',driver_id,'role','authenticated')::text,true);
 set local role authenticated;
 if exists(select id from public.website_products where id=draft_id) or exists(select id from public.website_offers where id=draft_offer) then raise exception 'Driver sees private drafts'; end if;
 update public.website_settings set phone='00000000' where id=1;
 get diagnostics affected=row_count;
 if affected<>0 then raise exception 'Driver was able to modify settings'; end if;
 update public.website_products set published=false where id=public_id;
 get diagnostics affected=row_count;
 if affected<>0 then raise exception 'Driver was able to withdraw product'; end if;
 update public.website_offers set published=false where id=active_offer;
 get diagnostics affected=row_count;
 if affected<>0 then raise exception 'Driver was able to withdraw offer'; end if;
 begin
  insert into public.website_offers(title_fr,title_ar,body_fr,body_ar) values('QA','QA','QA','QA');
  raise exception 'Driver offer creation was allowed';
 exception when insufficient_privilege then null;
 end;
 reset role;
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',admin_id,'role','authenticated')::text,true);
 set local role authenticated;
 update public.products set active=false where id=source_id;
 if exists(select id from public.website_products where id=public_id and published) then raise exception 'Retired product remained published'; end if;
 reset role;
end $$;
select 'website public RLS / dates / archive / role isolation: PASS' as result;
rollback;
