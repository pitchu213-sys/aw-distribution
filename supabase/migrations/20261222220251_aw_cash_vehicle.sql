-- Mission 06: preserve commercial ledger and add physical caisse, vehicle expenses and closeouts.
create table aw_private.vehicle_expenses (
 id uuid primary key, location_id uuid not null references public.locations(id),
 payer_id uuid not null references public.locations(id), actor_id uuid not null references public.profiles(user_id),
 category text not null check(category in ('fuel','repair','vignette','insurance','inspection','other')),
 amount_millimes bigint not null check(amount_millimes between 1 and 9007199254740991),
 expense_date date not null, odometer integer check(odometer between 0 and 9999999),
 note text not null check(char_length(note)<=500), photo text check(char_length(photo) between 50 and 450000 and photo ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
 status text not null check(status in ('pending','approved','rejected')),
 posted boolean not null, created_at timestamptz not null default clock_timestamp(),
 reviewed_at timestamptz, reviewed_by uuid references public.profiles(user_id), review_note text
);
create table aw_private.vehicle_documents (
 id uuid primary key, location_id uuid not null references public.locations(id), actor_id uuid not null references public.profiles(user_id),
 category text not null check(category in ('vignette','insurance','inspection')),
 starts_on date not null, expires_on date not null check(expires_on>=starts_on),
 expense_id uuid unique references aw_private.vehicle_expenses(id), photo text check(char_length(photo) between 50 and 450000 and photo ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'), created_at timestamptz not null default clock_timestamp()
);
create table aw_private.cash_closures(
 id uuid primary key, location_id uuid not null references public.locations(id), actor_id uuid not null references public.profiles(user_id),
 day date not null, expected_millimes bigint not null check(expected_millimes>=0), declared_millimes bigint not null check(declared_millimes>=0),
 actual_millimes bigint check(actual_millimes>=0), note text not null, review_note text,
 snapshot jsonb not null, created_at timestamptz not null default clock_timestamp(),
 reviewed_at timestamptz, reviewed_by uuid references public.profiles(user_id), unique(location_id,day)
);
create table aw_private.cash_movements(
 id uuid not null, location_id uuid not null references public.locations(id),
 actor_id uuid not null references public.profiles(user_id),
 kind text not null check(kind in ('expense','handover_out','handover_in','funding')),
 amount_millimes bigint not null check(amount_millimes<>0),
 note text not null, created_at timestamptz not null default clock_timestamp(),
 primary key(id,kind)
);
create table aw_private.finance_requests(
 id uuid primary key, actor_id uuid not null references public.profiles(user_id), action text not null, payload jsonb not null, result jsonb not null
);
alter table aw_private.vehicle_expenses enable row level security;
alter table aw_private.vehicle_documents enable row level security;
alter table aw_private.cash_closures enable row level security;
alter table aw_private.cash_movements enable row level security;
alter table aw_private.finance_requests enable row level security;
revoke all on aw_private.vehicle_expenses,aw_private.vehicle_documents,aw_private.cash_closures,aw_private.cash_movements,aw_private.finance_requests from public,anon,authenticated,service_role;
create index aw_expense_location on aw_private.vehicle_expenses(location_id,expense_date);
create index aw_expense_payer on aw_private.vehicle_expenses(payer_id);
create index aw_doc_location on aw_private.vehicle_documents(location_id,category,created_at desc);
create index aw_cash_move_location on aw_private.cash_movements(location_id,created_at);
-- Existing refunds and the commercial cash display now use actual available cash.
create or replace function aw_private.commercial_cash(p_location uuid) returns bigint language sql stable security invoker set search_path='' as $$
 select (coalesce((select sum(amount_millimes) from public.sale_cash_entries where location_id=p_location),0)
 +coalesce((select sum(amount_millimes) from aw_private.cash_movements where location_id=p_location),0))::bigint;
$$;
create function aw_private.finance_day() returns date language sql stable set search_path='' as $$ select (now() at time zone 'Africa/Tunis')::date $$;
create function aw_private.finance_assert_open(p_location uuid) returns void language plpgsql security invoker set search_path='' as $$
begin
 if exists(select 1 from aw_private.cash_closures where location_id=p_location and day=aw_private.finance_day()) then
 raise exception 'Journée clôturée / تم إغلاق اليوم' using errcode='22023';end if;
end $$;
create function aw_private.finance_cash_guard() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 perform aw_private.finance_assert_open(new.location_id);return new;
end $$;
create trigger aw_cash_day_guard before insert on public.sale_cash_entries for each row execute function aw_private.finance_cash_guard();
create trigger aw_sale_day_guard before insert on public.sales for each row execute function aw_private.finance_cash_guard();
create function aw_private.finance_return_guard() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if not aw_private.is_active_admin() then perform aw_private.finance_assert_open(new.location_id);end if;return new;
end $$;
create trigger aw_return_day_guard before insert on public.sale_returns for each row execute function aw_private.finance_return_guard();
create function aw_private.finance_metrics(p_location uuid,p_day date) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'sales_millimes',coalesce((select sum(aw_private.commercial_net(s.id)) from public.sales s where s.location_id=p_location and (s.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'sales_count',(select count(*) from public.sales s where s.location_id=p_location and s.status='confirmed' and (s.created_at at time zone 'Africa/Tunis')::date=p_day),
 'payments_millimes',coalesce((select sum(e.amount_millimes) from public.sale_cash_entries e where e.location_id=p_location and e.kind='sale_payment' and (e.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'collections_millimes',coalesce((select sum(e.amount_millimes) from public.sale_cash_entries e where e.location_id=p_location and e.kind='collection' and (e.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'refunds_millimes',coalesce((select -sum(e.amount_millimes) from public.sale_cash_entries e where e.location_id=p_location and e.kind in ('refund','void_refund') and (e.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'expenses_millimes',coalesce((select -sum(m.amount_millimes) from aw_private.cash_movements m where m.location_id=p_location and m.kind='expense' and (m.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'available_millimes',aw_private.commercial_cash(p_location),
 'packs',coalesce((select sum(b.packs) from public.stock_balances b where b.location_id=p_location),0)
 );
$$;
create function aw_private.finance_amount(p text,p_zero boolean default false) returns bigint language plpgsql immutable set search_path='' as $$
declare v bigint;
begin
 if coalesce(p,'') !~ '^[0-9]{1,16}$' then raise exception 'Montant invalide' using errcode='22023';end if;
 v:=p::bigint;if v>9007199254740991 or (not p_zero and v=0) then raise exception 'Montant invalide' using errcode='22023';end if;return v;
end $$;
create function aw_private.finance_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); own uuid; admin boolean; dep uuid;
 loc uuid; payer uuid; amount bigint; expected bigint; actual bigint; category text; note text; day date:=aw_private.finance_day();
 expense aw_private.vehicle_expenses%rowtype; closing aw_private.cash_closures%rowtype; request aw_private.finance_requests%rowtype;
 result jsonb; starts date; expires date; approved boolean; posted boolean; odometer integer;
begin
 perform aw_private.stock_lock();
 own:=aw_private.commercial_location(); admin:=aw_private.is_active_admin();dep:=aw_private.stock_depot();
 if actor is null or p_id is null or p_action is null or p_action not in ('expense','review_expense','document','close','review_close','fund') or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid finance request' using errcode='22023';end if;
 select * into request from aw_private.finance_requests where id=p_id;
 if found then
 if request.actor_id=actor and request.action=p_action and request.payload=p_data then return request.result;end if;
 raise exception 'Request id already used' using errcode='40001';end if;
 note:=btrim(coalesce(p_data->>'note',''));if char_length(note)>500 then raise exception 'Note too long' using errcode='22023';end if;
 if p_action in ('expense','document','close') then
 loc:=(p_data->>'location_id')::uuid;
 if loc is null or (not admin and loc<>own) or not exists(select 1 from public.locations l where l.id=loc and l.kind='truck' and l.active) then raise exception 'Camion non autorisé' using errcode='42501';end if;
 end if;
 if p_action='expense' then
 perform aw_private.finance_assert_open(loc);
 category:=p_data->>'category';amount:=aw_private.finance_amount(p_data->>'amount_millimes');
 payer:=case when p_data->>'source'='depot' then dep when p_data->>'source'='truck' then loc else null end;
 if payer is null or category is null or category not in ('fuel','repair','vignette','insurance','inspection','other') then raise exception 'Dépense invalide' using errcode='22023';end if;
 if category='other' and note='' then raise exception 'Précisez la dépense diverse' using errcode='22023';end if;
 if nullif(p_data->>'odometer','') is not null then odometer:=(p_data->>'odometer')::integer;end if;
 posted:=admin or payer=loc;
 if posted and amount>aw_private.commercial_cash(payer) then raise exception 'Solde de caisse insuffisant' using errcode='22023';end if;
 insert into aw_private.vehicle_expenses(id,location_id,payer_id,actor_id,category,amount_millimes,expense_date,odometer,note,photo,status,posted,reviewed_at,reviewed_by)
 values(p_id,loc,payer,actor,category,amount,day,odometer,note,nullif(p_data->>'photo',''),case when admin then 'approved' else 'pending' end,posted,case when admin then clock_timestamp() end,case when admin then actor end);
 if posted then insert into aw_private.cash_movements values(p_id,payer,actor,'expense',-amount,note,clock_timestamp());end if;
 if nullif(p_data->>'expires_on','') is not null then
 if category not in ('vignette','insurance','inspection') then raise exception 'Type de document invalide' using errcode='22023';end if;
 starts:=(p_data->>'starts_on')::date; expires:=(p_data->>'expires_on')::date;
 insert into aw_private.vehicle_documents(id,location_id,actor_id,category,starts_on,expires_on,expense_id) values(p_id,loc,actor,category,starts,expires,p_id);
 end if;
 elsif p_action='document' then
 category:=p_data->>'category';starts:=(p_data->>'starts_on')::date;expires:=(p_data->>'expires_on')::date;
 insert into aw_private.vehicle_documents(id,location_id,actor_id,category,starts_on,expires_on,photo) values(p_id,loc,actor,category,starts,expires,nullif(p_data->>'photo',''));
 elsif p_action='review_expense' then
 if not admin then raise exception 'Admin uniquement' using errcode='42501';end if;
 select * into expense from aw_private.vehicle_expenses where id=(p_data->>'expense_id')::uuid;
 if not found or expense.status<>'pending' then raise exception 'Dépense déjà traitée ou inexistante' using errcode='22023';end if;
 if p_data->>'decision' not in ('approve','reject') or p_data->>'decision' is null then raise exception 'Décision invalide' using errcode='22023';end if;
 approved:=p_data->>'decision'='approve';
 if not approved and note='' then raise exception 'Motif obligatoire' using errcode='22023';end if;
 if approved and not expense.posted then
 if expense.amount_millimes>aw_private.commercial_cash(expense.payer_id) then raise exception 'Solde de caisse insuffisant' using errcode='22023';end if;
 insert into aw_private.cash_movements values(expense.id,expense.payer_id,actor,'expense',-expense.amount_millimes,expense.note,clock_timestamp());
 end if;
 update aw_private.vehicle_expenses set status=case when approved then 'approved' else 'rejected' end,posted=expense.posted or approved,reviewed_by=actor,reviewed_at=clock_timestamp(),review_note=btrim(coalesce(p_data->>'note','')) where id=expense.id;
 elsif p_action='close' then
 if admin then raise exception 'Clôture par le chauffeur' using errcode='42501';end if;
 perform aw_private.finance_assert_open(loc);
 expected:=aw_private.commercial_cash(loc);
 actual:=aw_private.finance_amount(p_data->>'declared_millimes',true);
 if expected<0 or expected<>aw_private.finance_amount(p_data->>'expected_millimes',true) then raise exception 'Solde modifié : actualisez' using errcode='40001';end if;
 if actual<>expected and note='' then raise exception 'Expliquez l’écart de caisse' using errcode='22023';end if;
 insert into aw_private.cash_closures(id,location_id,actor_id,day,expected_millimes,declared_millimes,note,snapshot) values(p_id,loc,actor,day,expected,actual,note,aw_private.finance_metrics(loc,day));
 -- Reserve the whole theoretical balance, never credit the depot until receipt is confirmed.
 if expected>0 then insert into aw_private.cash_movements values(p_id,loc,actor,'handover_out',-expected,note,clock_timestamp());end if;
 elsif p_action='review_close' then
 if not admin then raise exception 'Admin uniquement' using errcode='42501';end if;
 select * into closing from aw_private.cash_closures where id=(p_data->>'closure_id')::uuid;
 if not found or closing.reviewed_at is not null then raise exception 'Clôture déjà traitée ou inexistante' using errcode='22023';end if;
 if exists(select 1 from aw_private.vehicle_expenses e where e.location_id=closing.location_id and e.created_at<=closing.created_at and e.status='pending') then raise exception 'Validez les dépenses avant la clôture' using errcode='22023';end if;
 actual:=aw_private.finance_amount(p_data->>'actual_millimes',true);
 if (actual<>closing.declared_millimes or actual<>closing.expected_millimes) and note='' then raise exception 'Expliquez l’écart de caisse' using errcode='22023';end if;
 update aw_private.cash_closures set actual_millimes=actual,review_note=btrim(coalesce(p_data->>'note','')),reviewed_at=clock_timestamp(),reviewed_by=actor where id=closing.id;
 if actual>0 then insert into aw_private.cash_movements values(closing.id,dep,actor,'handover_in',actual,note,clock_timestamp());end if;
 elsif p_action='fund' then
 if not admin then raise exception 'Admin uniquement' using errcode='42501';end if;
 amount:=aw_private.finance_amount(p_data->>'amount_millimes');if note='' then raise exception 'Motif obligatoire' using errcode='22023';end if;
 insert into aw_private.cash_movements values(p_id,dep,actor,'funding',amount,note,clock_timestamp());
 end if;
 result:=jsonb_build_object('id',p_id);
 insert into aw_private.finance_requests values(p_id,actor,p_action,p_data,result);return result;
end $$;
create function aw_private.finance_overview(p_month date default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare own uuid:=aw_private.commercial_location(); admin boolean:=aw_private.is_active_admin(); today date:=aw_private.finance_day(); month_start date:=date_trunc('month',coalesce(p_month,aw_private.finance_day()))::date; month_end date:=(date_trunc('month',coalesce(p_month,aw_private.finance_day()))+interval '1 month')::date;
begin
 return jsonb_build_object('admin',admin,'day',today,'month',month_start,'own',own,
 'locations',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'name',l.name,'kind',l.kind,'metrics',aw_private.finance_metrics(l.id,today),'closed',exists(select 1 from aw_private.cash_closures c where c.location_id=l.id and c.day=today),
 'period_expenses',coalesce((select sum(e.amount_millimes) from aw_private.vehicle_expenses e where e.location_id=l.id and e.posted and e.expense_date>=month_start and e.expense_date<month_end),0),
 'period_sales',coalesce((select sum(aw_private.commercial_net(s.id)) from public.sales s where s.location_id=l.id and (s.created_at at time zone 'Africa/Tunis')::date>=month_start and (s.created_at at time zone 'Africa/Tunis')::date<month_end),0),
 'period_margin',case when admin then coalesce((select sum(aw_private.commercial_net(s.id)-coalesce((select sum((a.remaining+coalesce((select sum(e.packs) from public.sale_returns r join public.stock_entries e on e.document_id=r.id where r.sale_id=s.id and e.lot_id=a.lot_id and e.phase='damage'),0))*a.cost_pack) from aw_private.commercial_allocations(s.id) a),0)) from public.sales s where s.location_id=l.id and (s.created_at at time zone 'Africa/Tunis')::date>=month_start and (s.created_at at time zone 'Africa/Tunis')::date<month_end),0) else null end) order by l.code)
 from public.locations l where l.active and l.kind in ('depot','truck') and (admin or l.id=own)),'[]'::jsonb),
 'expenses',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select e.id,e.location_id,e.category,e.amount_millimes,e.expense_date,e.odometer,e.note,e.status,e.posted,e.created_at,e.review_note,e.photo is not null has_photo,case when e.payer_id=e.location_id then 'truck' else 'depot' end source from aw_private.vehicle_expenses e where (admin or e.location_id=own) order by e.created_at desc limit 300) q),'[]'::jsonb),
 'documents',coalesce((select jsonb_agg(to_jsonb(q) order by q.expires_on) from (select distinct on(d.location_id,d.category) d.id,d.location_id,d.category,d.starts_on,d.expires_on,d.expense_id,(d.photo is not null or exists(select 1 from aw_private.vehicle_expenses e where e.id=d.expense_id and e.photo is not null)) has_photo,d.expires_on-today days_left from aw_private.vehicle_documents d where (admin or d.location_id=own) order by d.location_id,d.category,d.created_at desc,d.id desc) q),'[]'::jsonb),
 'document_history',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select d.id,d.location_id,d.category,d.starts_on,d.expires_on,d.expense_id,d.created_at,(d.photo is not null or exists(select 1 from aw_private.vehicle_expenses e where e.id=d.expense_id and e.photo is not null)) has_photo from aw_private.vehicle_documents d where (admin or d.location_id=own) order by d.created_at desc limit 200) q),'[]'::jsonb),
 'closures',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select c.* from aw_private.cash_closures c where (admin or c.location_id=own) order by c.created_at desc limit 120) q),'[]'::jsonb),
 'movements',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select m.* from aw_private.cash_movements m where (admin or m.location_id=own) order by m.created_at desc limit 200) q),'[]'::jsonb)
 );
end $$;
create function aw_private.finance_photo(p_expense uuid,p_document boolean default false) returns text language plpgsql stable security definer set search_path='' as $$
declare loc uuid:=aw_private.commercial_location(); image text;
begin
 if p_document then
 select coalesce(d.photo,e.photo) into image from aw_private.vehicle_documents d left join aw_private.vehicle_expenses e on e.id=d.expense_id where d.id=p_expense and (aw_private.is_active_admin() or d.location_id=loc);
 else select e.photo into image from aw_private.vehicle_expenses e where e.id=p_expense and (aw_private.is_active_admin() or e.location_id=loc);end if;
 if not found then raise exception 'Accès interdit' using errcode='42501';end if;return image;
end $$;
revoke all on function aw_private.finance_day(),aw_private.finance_assert_open(uuid),aw_private.finance_cash_guard(),aw_private.finance_return_guard(),aw_private.finance_metrics(uuid,date),aw_private.finance_amount(text,boolean),aw_private.finance_command(uuid,text,jsonb),aw_private.finance_overview(date),aw_private.finance_photo(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function aw_private.finance_command(uuid,text,jsonb),aw_private.finance_overview(date),aw_private.finance_photo(uuid,boolean) to authenticated;
create function public.aw_finance_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$select aw_private.finance_command(p_id,p_action,p_data)$$;
create function public.aw_finance_overview(p_month date default null) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.finance_overview(p_month)$$;
create function public.aw_finance_photo(p_expense uuid,p_document boolean default false) returns text language sql stable security invoker set search_path='' as $$select aw_private.finance_photo(p_expense,p_document)$$;
revoke all on function public.aw_finance_command(uuid,text,jsonb),public.aw_finance_overview(date),public.aw_finance_photo(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.aw_finance_command(uuid,text,jsonb),public.aw_finance_overview(date),public.aw_finance_photo(uuid,boolean) to authenticated;
notify pgrst,'reload schema';
