alter table aw_private.supplier_push_deliveries drop constraint supplier_push_deliveries_target_kind_check;
alter table aw_private.supplier_push_deliveries add check(target_kind in ('invoice','cheque','expense','expense_cheque'));
create or replace function aw_private.supplier_push_claim(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare today date:=aw_private.finance_day();jobs jsonb;key_pub text;key_priv text;token text;
begin
 select decrypted_secret into token from vault.decrypted_secrets where name='aw_push_cron_token';
 if token is null or p_token is distinct from token then raise exception 'Unauthorized' using errcode='42501';end if;
 select decrypted_secret into key_pub from vault.decrypted_secrets where name='aw_push_public_key';
 select decrypted_secret into key_priv from vault.decrypted_secrets where name='aw_push_private_key';
 if key_pub is null or key_priv is null then raise exception 'Push not configured';end if;
 perform aw_private.global_generate();
 with targets as (
 select 'invoice'::text kind,i.id,t.due_date deadline from public.purchase_invoices i join aw_private.supplier_terms t on t.invoice_id=i.id
 where i.status='confirmed' and t.regularized and t.due_date is not null and aw_private.supplier_total(i.id)>aw_private.supplier_paid(i.id,'cleared')
 union all select 'cheque',p.id,p.cheque_due from aw_private.supplier_payments p where p.method='cheque' and p.status='pending' and not aw_private.global_reversed('supplier_payment',p.id)
 union all select 'expense',e.id,e.due_date from aw_private.global_expenses e where e.cancelled_at is null and e.due_date is not null and e.amount_millimes>aw_private.global_ep_sum(e.id,'cleared')
 union all select 'expense_cheque',p.id,p.cheque_due from aw_private.global_expense_payments p join aw_private.global_expenses e on e.id=p.expense_id where p.status='pending' and e.cancelled_at is null and not aw_private.global_reversed('expense_payment',p.id)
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
