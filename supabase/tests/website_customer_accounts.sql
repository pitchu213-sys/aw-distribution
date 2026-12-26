-- Rollback-only synthetic identities and orders on AW Distribution.
begin;
do $$
declare
 aid uuid; did uuid; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 pid uuid; wid uuid; zid uuid; req uuid:=gen_random_uuid(); tok text:=repeat('a',64); r jsonb; r2 jsonb; denied boolean; stmt text;
begin
 select user_id into aid from public.profiles where role='admin' and active limit 1;
 select user_id into did from public.profiles where role='driver' and active limit 1;
 if aid is null or did is null then raise exception 'missing fixtures'; end if;
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role,raw_app_meta_data,raw_user_meta_data)
 values(a,a||'@example.invalid',now(),now(),now(),'authenticated','authenticated','{}','{}'),
 (b,b||'@example.invalid',now(),now(),now(),'authenticated','authenticated','{}','{}');
 insert into public.customers(id,name,phone,address,created_by) values(c,'QA synthetic','+216 00000000','QA',aid);
 perform set_config('request.jwt.claim.sub',aid::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',aid,'role','authenticated')::text,true);
 set local role authenticated;
 insert into public.products(code,brand,name,size_ml,bottles_per_pack) values('QA-'||upper(left(gen_random_uuid()::text,8)),'QA','QA tracking',1500,6) returning id into pid;
 insert into public.website_products(product_id,brand,name,size_ml,bottles_per_pack,published,public_price_millimes) values(pid,'QA','QA tracking',1500,6,true,4200) returning id into wid;
 insert into public.website_delivery_zones(name_fr,name_ar,min_pro_packs,min_home_packs) values('QA zone '||gen_random_uuid(),'QA zone',4,2) returning id into zid;
 update public.website_settings set orders_enabled=true,catalogue_live=true,customer_accounts_enabled=true where id=1;
 reset role;
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 set local role anon;
 r:=public.website_submit_order_tracking(req,'QA','00000000','pro',zid,'QA address','',null,jsonb_build_array(jsonb_build_object('id',wid,'quantity',4)),tok);
 r2:=public.website_submit_order_tracking(req,'QA','00000000','pro',zid,'QA address','',null,jsonb_build_array(jsonb_build_object('id',wid,'quantity',4)),tok);
 if r<>r2 then raise exception 'retry failed'; end if;
 r2:=public.website_track_order(tok);
 if r2 is null or r2->>'reference'<>r->>'reference' or r2->>'indicative_total_millimes'<>'16800' or r2 ?| array['phone','address','customer_id','id','website_user_id','tracking_token_hash'] then raise exception 'tracking summary invalid'; end if;
 if public.website_track_order(repeat('b',64)) is not null then raise exception 'invalid token succeeded'; end if;
 if has_table_privilege('public.website_orders','SELECT') or has_table_privilege('public.website_customer_accounts','SELECT') then raise exception 'anon private access'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 set local role authenticated;
 perform public.website_save_customer_profile('QA A','00000000','QA',true);
 perform public.website_claim_order(tok);
 if jsonb_array_length(public.website_my_orders())<>1 then raise exception 'owner order missing'; end if;
 if exists(select 1 from public.website_orders) or exists(select 1 from public.website_order_items) or exists(select 1 from public.customers) then raise exception 'operational tables leaked'; end if;
 if has_table_privilege('public.website_customer_links','INSERT') then raise exception 'self link grants'; end if;
 foreach stmt in array array[
 'select public.aw_commercial_overview(null)', 'select public.aw_stock_overview()', 'select public.aw_finance_overview(null)', 'select public.aw_global_overview(null,null)', 'select public.aw_supplier_overview(null,null,null)', 'select public.aw_driver_daily()', 'select public.aw_commercial_document(gen_random_uuid())', 'select public.aw_supplier_detail(gen_random_uuid())', 'select public.aw_finance_photo(gen_random_uuid(),false)', 'select public.aw_global_photo(gen_random_uuid(),false)', 'select public.aw_supplier_photo(gen_random_uuid(),false)', 'select public.website_link_customer(gen_random_uuid(),gen_random_uuid())', 'select public.website_customer_candidates(gen_random_uuid())'
 ] loop
 denied:=false;
 begin execute stmt; exception when others then denied:=true; end;
 if not denied then raise exception 'customer RPC allowed: %', stmt; end if;
 end loop;
 reset role;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',b,'role','authenticated')::text,true);
 set local role authenticated;
 perform public.website_save_customer_profile('QA B','00000000','QA',false);
 if jsonb_array_length(public.website_my_orders())<>0 or exists(select 1 from public.website_customer_accounts where user_id=a) then raise exception 'other customer access'; end if;
 denied:=false; begin perform public.website_claim_order(tok); exception when raise_exception then if sqlerrm='CLAIM_UNAVAILABLE' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'other customer claimed order'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',aid::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',aid,'role','authenticated')::text,true);
 set local role authenticated;
 if not exists(select 1 from jsonb_array_elements(public.website_customer_candidates(a)) j where j->>'id'=c::text) then raise exception 'candidate missing'; end if;
 perform public.website_link_customer(a,c);
 if not exists(select 1 from public.website_customer_links where user_id=a and customer_id=c) then raise exception 'link missing'; end if;
 if (select count(*) from public.website_orders where request_id=req and tracking_token_hash=sha256(convert_to(tok,'UTF8')) and website_user_id=a)<>1 then raise exception 'token storage or ownership failed'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 set local role authenticated;
 denied:=false; begin perform public.website_save_customer_profile('QA A','00000001','QA',false); exception when raise_exception then if sqlerrm='LINKED_PHONE' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'linked phone changed'; end if;
 if exists(select 1 from public.customers) then raise exception 'link leaked customers'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',did::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',did,'role','authenticated')::text,true);
 set local role authenticated;
 denied:=false; begin perform public.website_save_customer_profile('QA staff','00000000','QA',false); exception when raise_exception then if sqlerrm='CUSTOMER_AUTH_REQUIRED' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'staff account accepted'; end if;
 reset role;
end $$;
select 'tracking token, isolation, claim, manual link and staff separation: PASS' as result;
rollback;
