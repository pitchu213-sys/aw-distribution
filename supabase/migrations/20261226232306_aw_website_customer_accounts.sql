-- Mission 11-B. Customer accounts and capability-based guest tracking.
-- No operational customer financial permissions or status changes.
alter table public.website_settings add column customer_accounts_enabled boolean not null default false;

create table public.website_customer_accounts (
 user_id uuid primary key references auth.users(id) on delete cascade,
 name text not null check (char_length(btrim(name)) between 2 and 100),
 phone text not null check (phone ~ '^[0-9]{8}$'),
 address text not null default '' check (char_length(address)<=300),
 requested_link boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index website_customer_accounts_phone_idx on public.website_customer_accounts(phone);
create table public.website_customer_links (
 user_id uuid primary key references public.website_customer_accounts(user_id) on delete cascade,
 customer_id uuid not null unique references public.customers(id) on delete restrict,
 linked_by uuid not null references public.profiles(user_id) on delete restrict,
 linked_at timestamptz not null default now()
);
create index website_customer_links_linked_by_idx on public.website_customer_links(linked_by);
alter table public.website_orders add column website_user_id uuid references public.website_customer_accounts(user_id) on delete set null;
alter table public.website_orders add column tracking_token_hash bytea check (tracking_token_hash is null or octet_length(tracking_token_hash)=32);
create unique index website_orders_tracking_token_unique on public.website_orders(tracking_token_hash) where tracking_token_hash is not null;
create index website_orders_website_user_idx on public.website_orders(website_user_id,created_at desc);

alter table public.website_customer_accounts enable row level security;
alter table public.website_customer_links enable row level security;
revoke all on public.website_customer_accounts,public.website_customer_links from public,anon,authenticated,service_role;
grant select on public.website_customer_accounts,public.website_customer_links to authenticated;
grant select,insert,update,delete on public.website_customer_accounts,public.website_customer_links to service_role;
create policy website_customer_accounts_own_read on public.website_customer_accounts for select to authenticated using (user_id=(select auth.uid()));
create policy website_customer_accounts_admin_read on public.website_customer_accounts for select to authenticated using ((select aw_private.is_active_admin()));
create policy website_customer_links_own_read on public.website_customer_links for select to authenticated using (user_id=(select auth.uid()));
create policy website_customer_links_admin_read on public.website_customer_links for select to authenticated using ((select aw_private.is_active_admin()));
-- Existing order and item policies stay admin-only. Customers receive a
-- minimal summary through dedicated RPCs, not direct table access.

grant usage on schema aw_web_intake to authenticated;
create function aw_web_intake.customer_subject() returns uuid
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or coalesce(auth.jwt()->>'is_anonymous','false')='true'
 or exists(select 1 from public.profiles where user_id=actor)
 or not exists(select 1 from auth.users where id=actor and email is not null and email_confirmed_at is not null)
 then raise exception 'CUSTOMER_AUTH_REQUIRED'; end if;
 return actor;
end;
$$;
revoke all on function aw_web_intake.customer_subject() from public,anon,authenticated,service_role;

create function aw_web_intake.save_customer_profile(p_name text,p_phone text,p_address text,p_requested_link boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=aw_web_intake.customer_subject(); current_account public.website_customer_accounts%rowtype;
begin
 if p_name is null or char_length(btrim(p_name)) not between 2 and 100 or p_phone is null or p_phone !~ '^[0-9]{8}$'
 or char_length(coalesce(p_address,''))>300 or p_requested_link is null then raise exception 'PROFILE_INVALID'; end if;
 select * into current_account from public.website_customer_accounts where user_id=actor for update;
 if not found then
  if not coalesce((select customer_accounts_enabled from public.website_settings where id=1),false) then raise exception 'REGISTRATION_DISABLED'; end if;
  insert into public.website_customer_accounts(user_id,name,phone,address,requested_link) values(actor,btrim(p_name),p_phone,btrim(coalesce(p_address,'')),p_requested_link);
 else
  if exists(select 1 from public.website_customer_links where user_id=actor) then
   if current_account.phone<>p_phone then raise exception 'LINKED_PHONE'; end if;
   p_requested_link:=false;
  end if;
  update public.website_customer_accounts set name=btrim(p_name),phone=p_phone,address=btrim(coalesce(p_address,'')),requested_link=p_requested_link,updated_at=now() where user_id=actor;
 end if;
 return jsonb_build_object('saved',true);
end;
$$;
revoke all on function aw_web_intake.save_customer_profile(text,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.save_customer_profile(text,text,text,boolean) to authenticated;
create function public.website_save_customer_profile(p_name text,p_phone text,p_address text,p_requested_link boolean)
returns jsonb language sql security invoker set search_path='' as $$ select aw_web_intake.save_customer_profile(p_name,p_phone,p_address,p_requested_link); $$;
revoke all on function public.website_save_customer_profile(text,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.website_save_customer_profile(text,text,text,boolean) to authenticated;

-- Explicit administrator approval; phone is only a suggestion/validation,
-- not proof of identity. No financial read permissions are granted.
create function aw_web_intake.link_customer(p_user uuid,p_customer uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); account public.website_customer_accounts%rowtype; existing_phone text;
begin
 if actor is null or not aw_private.is_active_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 select * into account from public.website_customer_accounts where user_id=p_user for update;
 if not found then raise exception 'ACCOUNT_NOT_FOUND'; end if;
 if p_customer is null then
  delete from public.website_customer_links where user_id=p_user;
  update public.website_customer_accounts set requested_link=false,updated_at=now() where user_id=p_user;
  return jsonb_build_object('linked',false);
 end if;
 select regexp_replace(phone,'[^0-9]','','g') into existing_phone from public.customers where id=p_customer;
 if not found then raise exception 'CUSTOMER_NOT_FOUND'; end if;
 if existing_phone ~ '^(00216|216)[0-9]{8}$' then existing_phone:=right(existing_phone,8); end if;
 if existing_phone<>account.phone then raise exception 'PHONE_MISMATCH'; end if;
 if exists(select 1 from public.website_customer_links where customer_id=p_customer and user_id<>p_user) then raise exception 'CUSTOMER_ALREADY_LINKED'; end if;
 insert into public.website_customer_links(user_id,customer_id,linked_by) values(p_user,p_customer,actor)
 on conflict(user_id) do update set customer_id=excluded.customer_id,linked_by=excluded.linked_by,linked_at=now();
 update public.website_customer_accounts set requested_link=false,updated_at=now() where user_id=p_user;
 return jsonb_build_object('linked',true);
end;
$$;
revoke all on function aw_web_intake.link_customer(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.link_customer(uuid,uuid) to authenticated;
create function public.website_link_customer(p_user uuid,p_customer uuid) returns jsonb
language sql security invoker set search_path='' as $$select aw_web_intake.link_customer(p_user,p_customer);$$;
revoke all on function public.website_link_customer(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.website_link_customer(uuid,uuid) to authenticated;

-- Tracking token is 256 random bits from the browser; only its SHA-256 hash
-- is stored. The old intake stays available for cached clients.
create function aw_web_intake.submit_order_tracking(p_request_id uuid,p_name text,p_phone text,p_audience text,p_zone_id uuid,p_address text,p_notes text,p_requested_date date,p_items jsonb,p_tracking_token text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; affected integer; token_hash bytea;
begin
 if auth.uid() is not null or p_tracking_token is null or p_tracking_token !~ '^[0-9a-f]{64}$' then raise exception 'ORDER_INVALID'; end if;
 token_hash:=sha256(convert_to(p_tracking_token,'UTF8'));
 result:=aw_web_intake.submit_order(p_request_id,p_name,p_phone,p_audience,p_zone_id,p_address,p_notes,p_requested_date,p_items);
 update public.website_orders set tracking_token_hash=token_hash
 where request_id=p_request_id and phone=p_phone and (tracking_token_hash is null or tracking_token_hash=token_hash);
 get diagnostics affected=row_count;
 if affected<>1 then raise exception 'ORDER_INVALID'; end if;
 return result;
end;
$$;
revoke all on function aw_web_intake.submit_order_tracking(uuid,text,text,text,uuid,text,text,date,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.submit_order_tracking(uuid,text,text,text,uuid,text,text,date,jsonb,text) to anon;
create function public.website_submit_order_tracking(p_request_id uuid,p_name text,p_phone text,p_audience text,p_zone_id uuid,p_address text,p_notes text,p_requested_date date,p_items jsonb,p_tracking_token text)
returns jsonb language sql security invoker set search_path='' as $$select aw_web_intake.submit_order_tracking(p_request_id,p_name,p_phone,p_audience,p_zone_id,p_address,p_notes,p_requested_date,p_items,p_tracking_token);$$;
revoke all on function public.website_submit_order_tracking(uuid,text,text,text,uuid,text,text,date,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.website_submit_order_tracking(uuid,text,text,text,uuid,text,text,date,jsonb,text) to anon;

-- This helper is never exposed directly; callers must first prove either
-- ownership or possession of the tracking capability.
create function aw_web_intake.order_summary(o public.website_orders)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('reference',(o).reference,'created_at',(o).created_at,'status',(o).status,'requested_date',(o).requested_date,
 'total_packs',(o).total_packs,'indicative_total_millimes',(o).indicative_total_millimes,'delivery_fee_millimes',(o).delivery_fee_millimes,
 'items',coalesce((select jsonb_agg(jsonb_build_object('brand',i.brand,'name',i.name,'size_ml',i.size_ml,'bottles_per_pack',i.bottles_per_pack,'quantity',i.quantity,'price_millimes',i.price_millimes) order by i.brand,i.name) from public.website_order_items i where i.order_id=(o).id),'[]'::jsonb));
$$;
revoke all on function aw_web_intake.order_summary(public.website_orders) from public,anon,authenticated,service_role;
create function aw_web_intake.track_order(p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare o public.website_orders%rowtype;
begin
 if auth.uid() is not null or p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
 select * into o from public.website_orders where tracking_token_hash=sha256(convert_to(p_token,'UTF8'));
 if not found then return null; end if;
 return aw_web_intake.order_summary(o);
end;
$$;
revoke all on function aw_web_intake.track_order(text) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.track_order(text) to anon;
create function public.website_track_order(p_token text) returns jsonb language sql stable security invoker set search_path='' as $$select aw_web_intake.track_order(p_token);$$;
revoke all on function public.website_track_order(text) from public,anon,authenticated,service_role;
grant execute on function public.website_track_order(text) to anon;

create function aw_web_intake.claim_order(p_token text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=aw_web_intake.customer_subject(); account public.website_customer_accounts%rowtype; affected integer;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'CLAIM_UNAVAILABLE'; end if;
 select * into account from public.website_customer_accounts where user_id=actor for share;
 if not found then raise exception 'PROFILE_REQUIRED'; end if;
 update public.website_orders set website_user_id=actor where tracking_token_hash=sha256(convert_to(p_token,'UTF8'))
 and phone=account.phone and (website_user_id is null or website_user_id=actor);
 get diagnostics affected=row_count;
 if affected<>1 then raise exception 'CLAIM_UNAVAILABLE'; end if;
 return jsonb_build_object('claimed',true);
end;
$$;
revoke all on function aw_web_intake.claim_order(text) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.claim_order(text) to authenticated;
create function public.website_claim_order(p_token text) returns jsonb language sql security invoker set search_path='' as $$select aw_web_intake.claim_order(p_token);$$;
revoke all on function public.website_claim_order(text) from public,anon,authenticated,service_role;
grant execute on function public.website_claim_order(text) to authenticated;

create function aw_web_intake.my_orders() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=aw_web_intake.customer_subject();
begin
 if not exists(select 1 from public.website_customer_accounts where user_id=actor) then raise exception 'PROFILE_REQUIRED'; end if;
 return coalesce((select jsonb_agg(aw_web_intake.order_summary(q.order_row) order by (q.order_row).created_at desc) from (select o as order_row from public.website_orders o where o.website_user_id=actor order by o.created_at desc limit 200) q),'[]'::jsonb);
end;
$$;
revoke all on function aw_web_intake.my_orders() from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.my_orders() to authenticated;
create function public.website_my_orders() returns jsonb language sql stable security invoker set search_path='' as $$select aw_web_intake.my_orders();$$;
revoke all on function public.website_my_orders() from public,anon,authenticated,service_role;
grant execute on function public.website_my_orders() to authenticated;
create function aw_web_intake.customer_candidates(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare phone_value text;
begin
 if auth.uid() is null or not aw_private.is_active_admin() then raise exception 'ADMIN_REQUIRED'; end if;
 select phone into phone_value from public.website_customer_accounts where user_id=p_user;
 if not found then return '[]'::jsonb; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'phone',c.phone,'address',c.address) order by c.name) from public.customers c
 where regexp_replace(c.phone,'[^0-9]','','g') in (phone_value,'216'||phone_value,'00216'||phone_value)),'[]'::jsonb);
end;
$$;
revoke all on function aw_web_intake.customer_candidates(uuid) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.customer_candidates(uuid) to authenticated;
create function public.website_customer_candidates(p_user uuid) returns jsonb language sql stable security invoker set search_path='' as $$select aw_web_intake.customer_candidates(p_user);$$;
revoke all on function public.website_customer_candidates(uuid) from public,anon,authenticated,service_role;
grant execute on function public.website_customer_candidates(uuid) to authenticated;
