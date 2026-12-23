-- Extend the existing AW reminder pipeline, without changing vehicle delivery history.
create table aw_private.supplier_push_deliveries(
 id uuid primary key default gen_random_uuid(),endpoint text not null references aw_private.push_subscriptions(endpoint) on delete cascade,
 target_kind text not null check(target_kind in ('invoice','cheque')),target_id uuid not null,stage text not null,
 attempted_at timestamptz not null default clock_timestamp(),sent_at timestamptz,unique(endpoint,target_kind,target_id,stage)
);
alter table aw_private.supplier_push_deliveries enable row level security;
revoke all on aw_private.supplier_push_deliveries from public,anon,authenticated,service_role;
create function aw_private.supplier_push_claim(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare today date:=aw_private.finance_day();jobs jsonb;key_pub text;key_priv text;token text;
begin
 select decrypted_secret into token from vault.decrypted_secrets where name='aw_push_cron_token';
 if token is null or p_token is distinct from token then raise exception 'Unauthorized' using errcode='42501';end if;
 select decrypted_secret into key_pub from vault.decrypted_secrets where name='aw_push_public_key';
 select decrypted_secret into key_priv from vault.decrypted_secrets where name='aw_push_private_key';
 if key_pub is null or key_priv is null then raise exception 'Push not configured';end if;
 with targets as (
 select 'invoice'::text kind,i.id,t.due_date deadline from public.purchase_invoices i join aw_private.supplier_terms t on t.invoice_id=i.id
 where i.status='confirmed' and t.regularized and t.due_date is not null and aw_private.supplier_total(i.id)>aw_private.supplier_paid(i.id,'cleared')
 union all select 'cheque',p.id,p.cheque_due from aw_private.supplier_payments p where p.method='cheque' and p.status='pending'
 ), due as (
 select t.kind,t.id,s.endpoint,case when t.deadline<=today then 'day:'||today::text when t.deadline-today<=3 then '3' when t.deadline-today<=7 then '7' when t.deadline-today<=15 then '15' else '30' end stage
 from targets t cross join aw_private.push_subscriptions s join public.profiles p on p.user_id=s.actor_id and p.active and p.role='admin'
 where t.deadline-today<=30
 ), queued as (
 insert into aw_private.supplier_push_deliveries(endpoint,target_kind,target_id,stage)
 select d.endpoint,d.kind,d.id,d.stage from due d left join aw_private.supplier_push_deliveries e on e.endpoint=d.endpoint and e.target_kind=d.kind and e.target_id=d.id and e.stage=d.stage
 where e.id is null or (e.sent_at is null and e.attempted_at<clock_timestamp()-interval '45 minutes')
 order by d.id,d.endpoint limit 100
 on conflict(endpoint,target_kind,target_id,stage) do update set attempted_at=clock_timestamp()
 where aw_private.supplier_push_deliveries.sent_at is null and aw_private.supplier_push_deliveries.attempted_at<clock_timestamp()-interval '45 minutes'
 returning id,endpoint,target_id,target_kind
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth_secret,'document_id',q.target_id,'kind',q.target_kind)),'[]'::jsonb) into jobs from queued q join aw_private.push_subscriptions s on s.endpoint=q.endpoint;
 return jsonb_build_object('public_key',key_pub,'private_key',key_priv,'jobs',jobs);
end $$;
create function aw_private.supplier_push_ack(p_id uuid,p_status integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_status>=200 and p_status<300 then update aw_private.supplier_push_deliveries set sent_at=clock_timestamp() where id=p_id;
 elsif p_status in (404,410) then delete from aw_private.push_subscriptions where endpoint=(select endpoint from aw_private.supplier_push_deliveries where id=p_id);end if;
end $$;
revoke all on function aw_private.supplier_push_claim(text),aw_private.supplier_push_ack(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function aw_private.supplier_push_claim(text),aw_private.supplier_push_ack(uuid,integer) to service_role;
create function public.aw_supplier_push_claim(p_token text) returns jsonb language sql security invoker set search_path='' as $$select aw_private.supplier_push_claim(p_token)$$;
create function public.aw_supplier_push_ack(p_id uuid,p_status integer) returns void language sql security invoker set search_path='' as $$select aw_private.supplier_push_ack(p_id,p_status)$$;
revoke all on function public.aw_supplier_push_claim(text),public.aw_supplier_push_ack(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.aw_supplier_push_claim(text),public.aw_supplier_push_ack(uuid,integer) to service_role;
notify pgrst,'reload schema';
