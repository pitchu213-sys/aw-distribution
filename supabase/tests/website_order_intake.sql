-- Transactional fixtures; never commit customer, zone, product or order data.
begin;
do $$
declare
 aid uuid; did uuid; pid uuid; pid2 uuid; wid uuid; wid2 uuid; zid uuid;
 req uuid:=gen_random_uuid(); receipt jsonb; receipt2 jsonb; oid uuid;
 valid_items jsonb; mixed_items jsonb; bad_items jsonb; denied boolean;
begin
 select user_id into aid from public.profiles where role='admin' and active limit 1;
 select user_id into did from public.profiles where role='driver' and active limit 1;
 if aid is null or did is null then raise exception 'missing fixtures'; end if;
 perform set_config('request.jwt.claim.sub',aid::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',aid,'role','authenticated')::text,true);
 set local role authenticated;
 insert into public.products(code,brand,name,size_ml,bottles_per_pack) values('QA-'||upper(left(gen_random_uuid()::text,8)),'QA','QA order',1500,6) returning id into pid;
 insert into public.products(code,brand,name,size_ml,bottles_per_pack) values('QA-'||upper(left(gen_random_uuid()::text,8)),'QA','QA masked',500,12) returning id into pid2;
 insert into public.website_products(product_id,brand,name,size_ml,bottles_per_pack,published,public_price_millimes) values(pid,'QA','QA order',1500,6,true,4200) returning id into wid;
 insert into public.website_products(product_id,brand,name,size_ml,bottles_per_pack,published,public_price_millimes) values(pid2,'QA','QA masked',500,12,true,null) returning id into wid2;
 insert into public.website_delivery_zones(name_fr,name_ar,min_pro_packs,min_home_packs) values('QA zone '||gen_random_uuid(),'QA zone',4,2) returning id into zid;
 update public.website_settings set orders_enabled=false,catalogue_live=true,individuals_enabled=true where id=1;
 reset role;
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 set local role anon;
 valid_items:=jsonb_build_array(jsonb_build_object('id',wid,'quantity',4,'price',1));
 mixed_items:=jsonb_build_array(jsonb_build_object('id',wid,'quantity',2),jsonb_build_object('id',wid2,'quantity',2));
 denied:=false;
 begin
  perform public.website_submit_order(req,'QA Customer','00000000','pro',zid,'QA address','',null,valid_items);
 exception when raise_exception then if sqlerrm='ORDER_DISABLED' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'disabled accepted'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',aid::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',aid,'role','authenticated')::text,true);
 set local role authenticated;
 update public.website_settings set orders_enabled=true where id=1;
 reset role;
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 set local role anon;
 denied:=false;
 begin
  perform public.website_submit_order(gen_random_uuid(),'QA Customer','00000000','pro',zid,'QA address','',null,jsonb_build_array(jsonb_build_object('id',wid,'quantity',3)));
 exception when raise_exception then if sqlerrm='ORDER_MINIMUM' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'minimum bypassed'; end if;
 denied:=false;
 begin
  perform public.website_submit_order(gen_random_uuid(),'QA Customer','00000000','pro',gen_random_uuid(),'QA address','',null,valid_items);
 exception when raise_exception then if sqlerrm='ORDER_ZONE' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'unknown zone accepted'; end if;
 denied:=false;
 begin
  perform public.website_submit_order(gen_random_uuid(),'QA Customer','00000000','pro',zid,'QA address','',null,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'quantity',4)));
 exception when raise_exception then if sqlerrm='ORDER_PRODUCT' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'unpublished product accepted'; end if;
 receipt:=public.website_submit_order(req,'QA Customer','00000000','pro',zid,'QA address','',null,valid_items);
 if (receipt->>'indicative_total_millimes')::bigint<>16800 then raise exception 'client price was used'; end if;
 receipt2:=public.website_submit_order(req,'QA Customer','00000000','pro',zid,'QA address','',null,valid_items);
 if receipt<>receipt2 then raise exception 'idempotency failed'; end if;
 receipt2:=public.website_submit_order(gen_random_uuid(),'QA Customer','00000000','home',zid,'QA address','',null,mixed_items);
 if receipt2->>'indicative_total_millimes' is not null then raise exception 'hidden price leaked'; end if;
 if has_table_privilege('public.website_orders','SELECT') or has_table_privilege('public.website_order_items','SELECT') or has_table_privilege('public.website_orders','INSERT') or has_column_privilege('public.website_products','product_id','SELECT') then raise exception 'anonymous private access'; end if;
 if (select public_price_millimes from public.website_products where id=wid)<>4200 then raise exception 'public price inaccessible'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',did::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',did,'role','authenticated')::text,true);
 set local role authenticated;
 if exists(select id from public.website_orders where request_id=req) or exists(select order_id from public.website_order_items where product_id=pid) then raise exception 'driver access to guest data'; end if;
 if has_function_privilege('public.website_submit_order(uuid,text,text,text,uuid,text,text,date,jsonb)','EXECUTE') then raise exception 'driver RPC permitted'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',aid::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',aid,'role','authenticated')::text,true);
 set local role authenticated;
 select id into oid from public.website_orders where request_id=req;
 if oid is null or (select count(*) from public.website_orders where request_id=req)<>1 then raise exception 'not exactly one order'; end if;
 if (select count(*) from public.website_order_items where order_id=oid and price_millimes=4200 and quantity=4)<>1 then raise exception 'invalid snapshot'; end if;
 if (select delivery_fee_millimes from public.website_orders where id=oid)<>0 then raise exception 'fee not zero'; end if;
 reset role;
end $$;
select 'guest intake, minimum, zone, price snapshot, hidden price, roles, idempotency: PASS' as result;
rollback;
