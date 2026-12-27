-- Mission 11-C: account lifecycle. Auth identities only; preserve commerce.
create table aw_private.website_account_audit (
 id uuid primary key default gen_random_uuid(),
 actor_id uuid not null references public.profiles(user_id),
 target_id uuid not null,
 target_email text not null,
 action text not null check(action in ('disable','enable','delete')),
 occurred_at timestamptz not null default clock_timestamp()
);
alter table aw_private.website_account_audit enable row level security;
revoke all on aw_private.website_account_audit from public,anon,authenticated,service_role;
create index website_account_audit_actor_idx on aw_private.website_account_audit(actor_id);
create index website_account_audit_time_idx on aw_private.website_account_audit(occurred_at desc);

-- A live Auth session and user are required, not merely a still-valid JWT.
create function aw_web_intake.customer_access() returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null
   and coalesce(auth.jwt()->>'is_anonymous','false')<>'true'
   and not exists(select 1 from public.profiles p where p.user_id=auth.uid())
   and exists(select 1 from auth.users u where u.id=auth.uid()
     and u.email is not null and u.email_confirmed_at is not null
     and (u.banned_until is null or u.banned_until<=now()))
   and exists(select 1 from auth.sessions s where s.user_id=auth.uid()
     and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now()));
$$;
revoke all on function aw_web_intake.customer_access() from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.customer_access() to authenticated;
create or replace function aw_web_intake.customer_subject() returns uuid
language plpgsql stable security definer set search_path='' as $$
begin
 if not aw_web_intake.customer_access() then raise exception 'CUSTOMER_AUTH_REQUIRED'; end if;
 return auth.uid();
end;
$$;
alter policy website_customer_accounts_own_read on public.website_customer_accounts
 using (user_id=(select auth.uid()) and (select aw_web_intake.customer_access()));
alter policy website_customer_links_own_read on public.website_customer_links
 using (user_id=(select auth.uid()) and (select aw_web_intake.customer_access()));
create function public.website_customer_access() returns boolean
language sql stable security invoker set search_path='' as $$select aw_web_intake.customer_access()$$;
revoke all on function public.website_customer_access() from public,anon,authenticated,service_role;
grant execute on function public.website_customer_access() to authenticated;

-- Include incomplete/unconfirmed registrations. Never expose staff or Auth secrets.
create function aw_web_intake.admin_accounts() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not aw_private.is_active_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object(
 'user_id',u.id,'email',u.email,'name',coalesce(a.name,u.email),
 'phone',coalesce(a.phone,''),'address',coalesce(a.address,''),'requested_link',coalesce(a.requested_link,false),
 'created_at',u.created_at,'updated_at',coalesce(a.updated_at,u.updated_at),
 'confirmed',u.email_confirmed_at is not null,'completed',a.user_id is not null,
 'disabled',coalesce(u.banned_until>now(),false)) order by u.created_at desc)
 from auth.users u left join public.website_customer_accounts a on a.user_id=u.id
 where u.email is not null and not coalesce(u.is_anonymous,false)
 and not exists(select 1 from public.profiles p where p.user_id=u.id)),'[]'::jsonb);
end;
$$;
create function aw_web_intake.admin_account_audit() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not aw_private.is_active_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(q) order by q.occurred_at desc) from
 (select l.id,l.target_id,l.target_email,l.action,l.occurred_at,p.display_name as actor
 from aw_private.website_account_audit l join public.profiles p on p.user_id=l.actor_id
 order by l.occurred_at desc limit 100) q),'[]'::jsonb);
end;
$$;
create function aw_web_intake.admin_account_action(p_user uuid,p_action text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); target_email text; banned timestamptz;
begin
 if actor is null or not aw_private.is_active_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
 if p_user is null or p_user=actor or p_action is null or p_action not in ('disable','enable','delete') then raise exception 'INVALID_ACTION'; end if;
 -- Same one-use, fresh password session gate as the treasury.
 perform aw_private.global_reauth();
 select u.email,u.banned_until into target_email,banned from auth.users u
 where u.id=p_user and u.email is not null and not coalesce(u.is_anonymous,false) for update;
 if not found or exists(select 1 from public.profiles p where p.user_id=p_user) then raise exception 'CUSTOMER_NOT_FOUND'; end if;
 if p_action='disable' then
   if banned>now() then return jsonb_build_object('changed',false); end if;
   -- A finite timestamp is compatible with Auth clients; reactivation explicitly clears it.
   update auth.users set banned_until=clock_timestamp()+interval '100 years',updated_at=clock_timestamp() where id=p_user;
   delete from auth.sessions where user_id=p_user;
 elsif p_action='enable' then
   if banned is null or banned<=now() then return jsonb_build_object('changed',false); end if;
   -- Never restore previously revoked refresh/access sessions.
   delete from auth.sessions where user_id=p_user;
   update auth.users set banned_until=null,updated_at=clock_timestamp() where id=p_user;
 else
   delete from auth.sessions where user_id=p_user;
   -- Profile/link cascade. website_orders.website_user_id is SET NULL; commercial FKs untouched.
   delete from auth.users where id=p_user;
 end if;
 insert into aw_private.website_account_audit(actor_id,target_id,target_email,action)
 values(actor,p_user,target_email,p_action);
 return jsonb_build_object('changed',true);
end;
$$;
revoke all on function aw_web_intake.admin_accounts(),aw_web_intake.admin_account_audit(),aw_web_intake.admin_account_action(uuid,text) from public,anon,authenticated,service_role;
grant execute on function aw_web_intake.admin_accounts(),aw_web_intake.admin_account_audit(),aw_web_intake.admin_account_action(uuid,text) to authenticated;
create function public.website_admin_accounts() returns jsonb language sql stable security invoker set search_path='' as $$select aw_web_intake.admin_accounts()$$;
create function public.website_admin_account_audit() returns jsonb language sql stable security invoker set search_path='' as $$select aw_web_intake.admin_account_audit()$$;
create function public.website_admin_account_action(p_user uuid,p_action text) returns jsonb language sql security invoker set search_path='' as $$select aw_web_intake.admin_account_action(p_user,p_action)$$;
revoke all on function public.website_admin_accounts(),public.website_admin_account_audit(),public.website_admin_account_action(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.website_admin_accounts(),public.website_admin_account_audit(),public.website_admin_account_action(uuid,text) to authenticated;
