-- Dedicated AW vehicle reminders, no credentials in the migration.
create extension if not exists supabase_vault with schema vault;
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;
create table aw_private.push_subscriptions(
 endpoint text primary key check(char_length(endpoint)<=2000),
 actor_id uuid not null references public.profiles(user_id),
 p256dh text not null check(p256dh ~ '^[A-Za-z0-9_-]{87}$'),
 auth_secret text not null check(auth_secret ~ '^[A-Za-z0-9_-]{22}$'),
 updated_at timestamptz not null default clock_timestamp()
);
create table aw_private.push_deliveries(
 id uuid primary key default gen_random_uuid(), endpoint text not null references aw_private.push_subscriptions(endpoint) on delete cascade,
 document_id uuid not null references aw_private.vehicle_documents(id),
 stage text not null, attempted_at timestamptz not null default clock_timestamp(),
 sent_at timestamptz, unique(endpoint,document_id,stage)
);
alter table aw_private.push_subscriptions enable row level security;
alter table aw_private.push_deliveries enable row level security;
revoke all on aw_private.push_subscriptions,aw_private.push_deliveries from public,anon,authenticated,service_role;
create index aw_push_actor on aw_private.push_subscriptions(actor_id);
create index aw_push_document on aw_private.push_deliveries(document_id);
create function aw_private.push_key() returns text language plpgsql stable security definer set search_path='' as $$
begin
 perform aw_private.commercial_location();
 return (select decrypted_secret from vault.decrypted_secrets where name='aw_push_public_key' limit 1);
end $$;
create function aw_private.push_subscription(p_endpoint text,p_key text,p_auth text,p_enabled boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 perform aw_private.commercial_location();
 if p_endpoint is null or char_length(p_endpoint)>2000 or p_enabled is null then raise exception 'Invalid subscription' using errcode='22023';end if;
 if not p_enabled then delete from aw_private.push_subscriptions where endpoint=p_endpoint and actor_id=actor;return false;end if;
 if p_endpoint !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[^[:space:]]+$'
 or coalesce(p_key,'') !~ '^[A-Za-z0-9_-]{87}$' or coalesce(p_auth,'') !~ '^[A-Za-z0-9_-]{22}$' then raise exception 'Unsupported push subscription' using errcode='22023';end if;
 -- Same browser may switch accounts. Clear deliveries for the old owner.
 delete from aw_private.push_subscriptions where endpoint=p_endpoint and actor_id<>actor;
 insert into aw_private.push_subscriptions(endpoint,actor_id,p256dh,auth_secret) values(p_endpoint,actor,p_key,p_auth)
 on conflict(endpoint) do update set p256dh=excluded.p256dh,auth_secret=excluded.auth_secret,updated_at=clock_timestamp();
 return true;
end $$;
create function aw_private.push_status(p_endpoint text) returns boolean language plpgsql stable security definer set search_path='' as $$
begin
 perform aw_private.commercial_location();
 return exists(select 1 from aw_private.push_subscriptions where endpoint=p_endpoint and actor_id=auth.uid());
end $$;
create function aw_private.push_claim(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare today date:=aw_private.finance_day(); jobs jsonb; key_pub text; key_priv text; token text;
begin
 select decrypted_secret into token from vault.decrypted_secrets where name='aw_push_cron_token';
 if token is null or p_token is distinct from token then raise exception 'Unauthorized' using errcode='42501';end if;
 select decrypted_secret into key_pub from vault.decrypted_secrets where name='aw_push_public_key';
 select decrypted_secret into key_priv from vault.decrypted_secrets where name='aw_push_private_key';
 if key_pub is null or key_priv is null then raise exception 'Push not configured';end if;
 with latest as(
 select distinct on(d.location_id,d.category) d.id,d.location_id,d.category,d.expires_on
 from aw_private.vehicle_documents d order by d.location_id,d.category,d.created_at desc,d.id desc
 ), due as (
 select d.id document_id,s.endpoint,
 case when d.expires_on<=today then 'day:'||today::text when d.expires_on-today<=3 then '3' when d.expires_on-today<=7 then '7' when d.expires_on-today<=15 then '15' else '30' end stage
 from latest d join public.locations l on l.id=d.location_id and l.active
 join aw_private.push_subscriptions s on true join public.profiles p on p.user_id=s.actor_id and p.active
 where d.expires_on-today<=30 and (p.role='admin' or (p.role='driver' and exists(select 1 from public.driver_assignments a where a.driver_id=p.user_id and a.truck_id=l.truck_id and a.ended_at is null)))
 ), queued as (
 insert into aw_private.push_deliveries(endpoint,document_id,stage)
 select d.endpoint,d.document_id,d.stage from due d
 left join aw_private.push_deliveries existing on existing.endpoint=d.endpoint and existing.document_id=d.document_id and existing.stage=d.stage
 where existing.id is null or (existing.sent_at is null and existing.attempted_at<clock_timestamp()-interval '45 minutes')
 order by d.document_id,d.endpoint limit 100
 on conflict(endpoint,document_id,stage) do update set attempted_at=clock_timestamp()
 where aw_private.push_deliveries.sent_at is null and aw_private.push_deliveries.attempted_at<clock_timestamp()-interval '45 minutes'
 returning id,endpoint,document_id
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth_secret,'document_id',q.document_id)),'[]'::jsonb)
 into jobs from queued q join aw_private.push_subscriptions s on s.endpoint=q.endpoint;
 return jsonb_build_object('public_key',key_pub,'private_key',key_priv,'jobs',jobs);
end $$;
create function aw_private.push_ack(p_id uuid,p_status integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_status>=200 and p_status<300 then update aw_private.push_deliveries set sent_at=clock_timestamp() where id=p_id;
 elsif p_status in (404,410) then delete from aw_private.push_subscriptions where endpoint=(select endpoint from aw_private.push_deliveries where id=p_id);end if;
end $$;
create function aw_private.push_tick() returns bigint language plpgsql security definer set search_path='' as $$
declare token text; endpoint text; req bigint;
begin
 select decrypted_secret into token from vault.decrypted_secrets where name='aw_push_cron_token';
 select decrypted_secret into endpoint from vault.decrypted_secrets where name='aw_push_function_url';
 if token is null or endpoint is null then return null;end if;
 select net.http_post(url:=endpoint,headers:=jsonb_build_object('Content-Type','application/json','x-aw-cron-token',token),body:='{}'::jsonb,timeout_milliseconds:=15000) into req;
 return req;
end $$;
revoke all on function aw_private.push_key(),aw_private.push_subscription(text,text,text,boolean),aw_private.push_status(text),aw_private.push_claim(text),aw_private.push_ack(uuid,integer),aw_private.push_tick() from public,anon,authenticated,service_role;
grant execute on function aw_private.push_key(),aw_private.push_subscription(text,text,text,boolean),aw_private.push_status(text) to authenticated;
grant usage on schema aw_private to service_role;
grant execute on function aw_private.push_claim(text),aw_private.push_ack(uuid,integer) to service_role;
create function public.aw_push_key() returns text language sql stable security invoker set search_path='' as $$ select aw_private.push_key() $$;
create function public.aw_push_subscription(p_endpoint text,p_key text,p_auth text,p_enabled boolean) returns boolean language sql security invoker set search_path='' as $$ select aw_private.push_subscription(p_endpoint,p_key,p_auth,p_enabled) $$;
create function public.aw_push_status(p_endpoint text) returns boolean language sql stable security invoker set search_path='' as $$ select aw_private.push_status(p_endpoint) $$;
create function public.aw_push_claim(p_token text) returns jsonb language sql security invoker set search_path='' as $$ select aw_private.push_claim(p_token) $$;
create function public.aw_push_ack(p_id uuid,p_status integer) returns void language sql security invoker set search_path='' as $$ select aw_private.push_ack(p_id,p_status) $$;
revoke all on function public.aw_push_key(),public.aw_push_subscription(text,text,text,boolean),public.aw_push_status(text),public.aw_push_claim(text),public.aw_push_ack(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.aw_push_key(),public.aw_push_subscription(text,text,text,boolean),public.aw_push_status(text) to authenticated;
grant execute on function public.aw_push_claim(text),public.aw_push_ack(uuid,integer) to service_role;
-- Hourly daytime retry; deduplication ensures one message per threshold/device.
select cron.schedule('aw-vehicle-reminders','0 7-18 * * *','select aw_private.push_tick();');
notify pgrst,'reload schema';
