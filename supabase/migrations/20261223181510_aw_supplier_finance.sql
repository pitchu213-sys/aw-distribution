-- Mission 07: supplier payables, historic reconciliation, payment journal and receipt metadata.
alter table aw_private.cash_movements drop constraint cash_movements_kind_check;
alter table aw_private.cash_movements add check(kind in ('expense','handover_out','handover_in','funding','supplier_payment'));
create table aw_private.supplier_terms (
 invoice_id uuid primary key references public.purchase_invoices(id),
 discount_millimes bigint not null default 0 check(discount_millimes>=0),
 vat_millimes bigint not null default 0 check(vat_millimes>=0),
 stamp_millimes bigint not null default 0 check(stamp_millimes>=0),
 due_date date, regularized boolean not null default false,
 photo text check(char_length(photo) between 50 and 900000 and photo ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$')
);
create table aw_private.supplier_payments (
 id uuid primary key, invoice_id uuid not null references public.purchase_invoices(id),
 actor_id uuid not null references public.profiles(user_id), amount_millimes bigint not null check(amount_millimes>0 and amount_millimes<=9007199254740991),
 method text not null check(method in ('cash','transfer','cheque','historical')),
 status text not null check(status in ('pending','cleared','rejected')),
 payment_date date not null, reference text not null check(char_length(reference)<=120),
 cheque_date date, cheque_due date, note text not null check(char_length(note)<=500),
 photo text check(char_length(photo) between 50 and 900000 and photo ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
 created_at timestamptz not null default clock_timestamp(), reviewed_at timestamptz, reviewed_by uuid references public.profiles(user_id), review_note text,
 check((method='cheque')=(cheque_date is not null and cheque_due is not null)),
 check(method='cheque' or status='cleared'),check(cheque_due is null or cheque_due>=cheque_date)
);
create unique index aw_supplier_cheque_unique on aw_private.supplier_payments(lower(reference)) where method='cheque' and status<>'rejected';
create index aw_supplier_pay_invoice on aw_private.supplier_payments(invoice_id);
create index aw_supplier_pay_actor on aw_private.supplier_payments(actor_id);
create table aw_private.supplier_requests(id uuid primary key,actor_id uuid not null references public.profiles(user_id),action text not null,payload jsonb not null,result jsonb not null);
alter table aw_private.supplier_terms enable row level security;
alter table aw_private.supplier_payments enable row level security;
alter table aw_private.supplier_requests enable row level security;
revoke all on aw_private.supplier_terms,aw_private.supplier_payments,aw_private.supplier_requests from public,anon,authenticated,service_role;
create function aw_private.supplier_assert_admin() returns void language plpgsql stable security invoker set search_path='' as $$
begin if auth.uid() is null or not aw_private.is_active_admin() then raise exception 'Admin requis' using errcode='42501';end if;end $$;
create function aw_private.supplier_total(p_id uuid) returns bigint language sql stable security invoker set search_path='' as $$
select (i.amount_millimes-coalesce(t.discount_millimes,0)+coalesce(t.vat_millimes,0)+coalesce(t.stamp_millimes,0))::bigint from public.purchase_invoices i left join aw_private.supplier_terms t on t.invoice_id=i.id where i.id=p_id
$$;
create function aw_private.supplier_paid(p_id uuid,p_status text) returns bigint language sql stable security invoker set search_path='' as $$
select coalesce(sum(amount_millimes),0)::bigint from aw_private.supplier_payments where invoice_id=p_id and status=p_status
$$;
create function aw_private.supplier_set_terms(p_id uuid,p_terms jsonb,p_regularized boolean) returns void language plpgsql security invoker set search_path='' as $$
declare gross bigint;discount bigint;vat bigint;stamp bigint;due date;image text;
begin
 select amount_millimes into gross from public.purchase_invoices where id=p_id;
 discount:=aw_private.finance_amount(coalesce(p_terms->>'discount_millimes','0'),true);
 vat:=aw_private.finance_amount(coalesce(p_terms->>'vat_millimes','0'),true);
 stamp:=aw_private.finance_amount(coalesce(p_terms->>'stamp_millimes','0'),true);
 due:=nullif(p_terms->>'due_date','')::date;image:=nullif(p_terms->>'photo','');
 if gross is null or discount>gross or gross-discount+vat::numeric+stamp>9007199254740991 or gross-discount+vat::numeric+stamp<=0 then raise exception 'Total facture invalide' using errcode='22023';end if;
 insert into aw_private.supplier_terms(invoice_id,discount_millimes,vat_millimes,stamp_millimes,due_date,regularized,photo) values(p_id,discount,vat,stamp,due,p_regularized,image)
 on conflict(invoice_id) do update set discount_millimes=excluded.discount_millimes,vat_millimes=excluded.vat_millimes,stamp_millimes=excluded.stamp_millimes,due_date=excluded.due_date,regularized=excluded.regularized,photo=coalesce(excluded.photo,aw_private.supplier_terms.photo);
end $$;
create function aw_private.supplier_save_draft(p_id uuid,p_expected_version integer,p_supplier_id uuid,p_reference text,p_invoice_date date,p_received_on date,p_lines jsonb,p_terms jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 perform aw_private.supplier_assert_admin();
 perform aw_private.save_purchase_draft(p_id,p_expected_version,p_supplier_id,p_reference,p_invoice_date,p_received_on,p_lines);
 perform aw_private.supplier_set_terms(p_id,p_terms,false);
 return p_id;
end $$;
create function aw_private.supplier_add_payment(p_id uuid,p_invoice uuid,p_data jsonb,p_hist boolean default false) returns void language plpgsql security invoker set search_path='' as $$
declare v_amount bigint;v_method text;v_ref text;v_note text;v_due date;v_date date;v_dep uuid;v_remaining bigint;
begin
 v_amount:=aw_private.finance_amount(p_data->>'amount_millimes');
 v_method:=case when p_hist then 'historical' else p_data->>'method' end;
 if v_method is null or v_method not in ('cash','transfer','cheque','historical') or (not p_hist and v_method='historical') then raise exception 'Mode de paiement invalide' using errcode='22023';end if;
 v_remaining:=aw_private.supplier_total(p_invoice)-aw_private.supplier_paid(p_invoice,'cleared')-aw_private.supplier_paid(p_invoice,'pending');
 if v_amount>v_remaining then raise exception 'Montant supérieur au reste disponible (chèques inclus)' using errcode='22023';end if;
 v_ref:=btrim(coalesce(p_data->>'reference',''));v_note:=btrim(coalesce(p_data->>'note',''));
 if v_method='cheque' then
 v_date:=nullif(p_data->>'cheque_date','')::date;v_due:=nullif(p_data->>'cheque_due','')::date;
 if v_ref='' or v_date is null or v_due is null or v_date>aw_private.finance_day() or v_due<v_date then raise exception 'Renseignez numéro, date et échéance du chèque' using errcode='22023';end if;
 end if;
 if v_method='cash' then
 v_dep:=aw_private.stock_depot();
 if v_amount>aw_private.commercial_cash(v_dep) then raise exception 'Solde de caisse insuffisant — Apport de caisse nécessaire' using errcode='22023';end if;
 insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(p_id,v_dep,auth.uid(),'supplier_payment',-v_amount,'Facture fournisseur '||(select invoice_reference from public.purchase_invoices where id=p_invoice));
 end if;
 insert into aw_private.supplier_payments(id,invoice_id,actor_id,amount_millimes,method,status,payment_date,reference,cheque_date,cheque_due,note,photo)
 values(p_id,p_invoice,auth.uid(),v_amount,v_method,case when v_method='cheque' then 'pending' else 'cleared' end,aw_private.finance_day(),v_ref,v_date,v_due,v_note,nullif(p_data->>'photo',''));
end $$;
create function aw_private.supplier_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare req aw_private.supplier_requests%rowtype; inv public.purchase_invoices%rowtype; pay aw_private.supplier_payments%rowtype; v_invoice uuid;result jsonb;v_amount bigint;v_decision text;v_note text;
begin
 perform aw_private.supplier_assert_admin();perform aw_private.stock_lock();
 if p_id is null or p_action is null or p_action not in ('confirm','pay','regularize','review_cheque') or jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Commande invalide' using errcode='22023';end if;
 select * into req from aw_private.supplier_requests where id=p_id;
 if found then if req.actor_id=auth.uid() and req.action=p_action and req.payload=p_data then return req.result;end if;raise exception 'Identifiant déjà utilisé' using errcode='40001';end if;
 if p_action='review_cheque' then
 select * into pay from aw_private.supplier_payments where id=(p_data->>'payment_id')::uuid for update;
 if not found or pay.method<>'cheque' or pay.status<>'pending' then raise exception 'Chèque non disponible' using errcode='22023';end if;
 v_decision:=p_data->>'decision';v_note:=btrim(coalesce(p_data->>'note',''));
 if v_decision is null or v_decision not in ('cleared','rejected') or (v_decision='rejected' and v_note='') or char_length(v_note)>500 then raise exception 'Décision ou motif invalide' using errcode='22023';end if;
 update aw_private.supplier_payments set status=v_decision,reviewed_at=clock_timestamp(),reviewed_by=auth.uid(),review_note=v_note where id=pay.id;
 v_invoice:=pay.invoice_id;
 else
 v_invoice:=(p_data->>'invoice_id')::uuid;
 select * into inv from public.purchase_invoices where id=v_invoice for update;
 if not found then raise exception 'Facture introuvable' using errcode='22023';end if;
 if p_action='confirm' then
 if inv.status<>'draft' then raise exception 'Facture déjà traitée' using errcode='40001';end if;
 if not exists(select 1 from aw_private.supplier_terms where invoice_id=v_invoice) then perform aw_private.supplier_set_terms(v_invoice,'{}',false);end if;
 v_amount:=aw_private.finance_amount(coalesce(p_data->'payment'->>'amount_millimes','0'),true);
 -- Stock, original-lot costs and first payment share the same transaction.
 perform aw_private.transition_purchase(v_invoice,(p_data->>'version')::integer,'confirm');
 update aw_private.supplier_terms set regularized=true where invoice_id=v_invoice;
 if v_amount>0 then perform aw_private.supplier_add_payment(p_id,v_invoice,p_data->'payment');end if;
 elsif p_action='regularize' then
 if inv.status<>'confirmed' or exists(select 1 from aw_private.supplier_terms where invoice_id=v_invoice and regularized) then raise exception 'Facture non régularisable' using errcode='22023';end if;
 perform aw_private.supplier_set_terms(v_invoice,coalesce(p_data->'terms','{}'),true);
 v_amount:=aw_private.finance_amount(p_data->>'historical_paid_millimes',true);
 if v_amount>0 then perform aw_private.supplier_add_payment(p_id,v_invoice,jsonb_build_object('amount_millimes',v_amount,'note','Paiement antérieur — sans mouvement de caisse'),true);end if;
 else
 if inv.status<>'confirmed' or not exists(select 1 from aw_private.supplier_terms where invoice_id=v_invoice and regularized) then raise exception 'Validez ou régularisez la facture' using errcode='22023';end if;
 perform aw_private.supplier_add_payment(p_id,v_invoice,p_data->'payment');
 end if;
 end if;
 result:=jsonb_build_object('id',p_id,'invoice_id',v_invoice);
 insert into aw_private.supplier_requests values(p_id,auth.uid(),p_action,p_data,result);return result;
end $$;
create function aw_private.supplier_invoice_json(p_id uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('id',i.id,'supplier_id',i.supplier_id,'supplier_name',i.supplier_name,'reference',i.invoice_reference,'invoice_date',i.invoice_date,'received_on',i.received_on,'status',i.status,'version',i.version,'gross_millimes',i.amount_millimes,
 'discount_millimes',coalesce(t.discount_millimes,0),'vat_millimes',coalesce(t.vat_millimes,0),'stamp_millimes',coalesce(t.stamp_millimes,0),'due_date',t.due_date,'regularized',coalesce(t.regularized,false),'has_photo',t.photo is not null,
 'total_millimes',aw_private.supplier_total(i.id),'paid_millimes',aw_private.supplier_paid(i.id,'cleared'),'pending_millimes',aw_private.supplier_paid(i.id,'pending'),
 'payments',coalesce((select jsonb_agg(to_jsonb(p)-'photo'||jsonb_build_object('has_photo',p.photo is not null) order by p.created_at desc) from aw_private.supplier_payments p where p.invoice_id=i.id),'[]'::jsonb))
 from public.purchase_invoices i left join aw_private.supplier_terms t on t.invoice_id=i.id where i.id=p_id
$$;
create function aw_private.supplier_overview(p_from date default null,p_to date default null,p_supplier uuid default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform aw_private.supplier_assert_admin();
 if p_from is not null and p_to is not null and p_from>p_to then raise exception 'Période invalide' using errcode='22023';end if;
 return jsonb_build_object('today',aw_private.finance_day(),'cash_millimes',aw_private.commercial_cash(aw_private.stock_depot()),
 'suppliers',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name) order by s.name) from public.suppliers s),'[]'::jsonb),
 'invoices',coalesce((select jsonb_agg(aw_private.supplier_invoice_json(i.id) order by i.invoice_date desc,i.invoice_reference) from public.purchase_invoices i where i.status='confirmed' and (p_supplier is null or i.supplier_id=p_supplier) and (p_from is null or i.invoice_date>=p_from) and (p_to is null or i.invoice_date<=p_to)),'[]'::jsonb));
end $$;
create function aw_private.supplier_detail(p_invoice uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin perform aw_private.supplier_assert_admin();
 return aw_private.supplier_invoice_json(p_invoice)||jsonb_build_object('received_by',(select p.display_name from public.purchase_invoices i join public.profiles p on p.user_id=i.confirmed_by where i.id=p_invoice),'lines',coalesce((select jsonb_agg(to_jsonb(l)||jsonb_build_object('lot_number',t.lot_number) order by l.position) from public.purchase_lines l left join public.purchase_lots t on t.purchase_line_id=l.id where l.invoice_id=p_invoice),'[]'::jsonb));
end $$;
create function aw_private.supplier_photo(p_id uuid,p_payment boolean default false) returns text language plpgsql stable security definer set search_path='' as $$
begin perform aw_private.supplier_assert_admin();if p_payment then return (select photo from aw_private.supplier_payments where id=p_id);end if;return (select photo from aw_private.supplier_terms where invoice_id=p_id);end $$;
revoke all on function aw_private.supplier_assert_admin(),aw_private.supplier_total(uuid),aw_private.supplier_paid(uuid,text),aw_private.supplier_set_terms(uuid,jsonb,boolean),aw_private.supplier_add_payment(uuid,uuid,jsonb,boolean),aw_private.supplier_invoice_json(uuid),aw_private.supplier_save_draft(uuid,integer,uuid,text,date,date,jsonb,jsonb),aw_private.supplier_command(uuid,text,jsonb),aw_private.supplier_overview(date,date,uuid),aw_private.supplier_detail(uuid),aw_private.supplier_photo(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function aw_private.supplier_save_draft(uuid,integer,uuid,text,date,date,jsonb,jsonb),aw_private.supplier_command(uuid,text,jsonb),aw_private.supplier_overview(date,date,uuid),aw_private.supplier_detail(uuid),aw_private.supplier_photo(uuid,boolean) to authenticated;
create function public.aw_supplier_save_draft(p_id uuid,p_expected_version integer,p_supplier_id uuid,p_reference text,p_invoice_date date,p_received_on date,p_lines jsonb,p_terms jsonb) returns uuid language sql security invoker set search_path='' as $$select aw_private.supplier_save_draft(p_id,p_expected_version,p_supplier_id,p_reference,p_invoice_date,p_received_on,p_lines,p_terms)$$;
create function public.aw_supplier_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$select aw_private.supplier_command(p_id,p_action,p_data)$$;
create function public.aw_supplier_overview(p_from date default null,p_to date default null,p_supplier uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.supplier_overview(p_from,p_to,p_supplier)$$;
create function public.aw_supplier_detail(p_invoice uuid) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.supplier_detail(p_invoice)$$;
create function public.aw_supplier_photo(p_id uuid,p_payment boolean default false) returns text language sql stable security invoker set search_path='' as $$select aw_private.supplier_photo(p_id,p_payment)$$;
revoke all on function public.aw_supplier_save_draft(uuid,integer,uuid,text,date,date,jsonb,jsonb),public.aw_supplier_command(uuid,text,jsonb),public.aw_supplier_overview(date,date,uuid),public.aw_supplier_detail(uuid),public.aw_supplier_photo(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.aw_supplier_save_draft(uuid,integer,uuid,text,date,date,jsonb,jsonb),public.aw_supplier_command(uuid,text,jsonb),public.aw_supplier_overview(date,date,uuid),public.aw_supplier_detail(uuid),public.aw_supplier_photo(uuid,boolean) to authenticated;
notify pgrst,'reload schema';
