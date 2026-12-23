-- Mission 08: cash ledger, protected capital operations and operating expenses.
alter table aw_private.cash_movements drop constraint cash_movements_kind_check;
alter table aw_private.cash_movements add check(kind in ('expense','handover_out','handover_in','funding','supplier_payment','capital_initial','capital_add','personal_withdrawal','general_expense','finance_reversal'));
create table aw_private.global_categories(
 id uuid primary key default gen_random_uuid(),name text not null check(char_length(name) between 1 and 100),
 active boolean not null default true,created_at timestamptz not null default clock_timestamp()
);
create unique index aw_global_category_name on aw_private.global_categories(lower(name));
insert into aw_private.global_categories(name) values ('Loyer'),('Électricité / Eau'),('Téléphone / Internet'),('Rémunération chauffeurs'),('Salaires autres travailleurs'),('Matériel'),('Entretien'),('Carburant'),('Réparation'),('Vignette'),('Assurance'),('Visite technique'),('Divers');
create table aw_private.global_capital(
 id uuid primary key, kind text not null check(kind in ('initial','addition','withdrawal')), amount_millimes bigint not null check(amount_millimes>0),
 actor_id uuid not null references public.profiles(user_id),note text not null check(char_length(note) between 1 and 500),
 created_at timestamptz not null default clock_timestamp(),cancelled_at timestamptz
);
create unique index aw_one_initial_capital on aw_private.global_capital(kind) where kind='initial' and cancelled_at is null;
create table aw_private.global_recurring(
 id uuid primary key, category_id uuid not null references aw_private.global_categories(id),category_name text not null,
 location_id uuid references public.locations(id),driver_id uuid references public.profiles(user_id),
 amount_millimes bigint not null check(amount_millimes>0),note text not null,active boolean not null default true,
 anchor_day integer not null check(anchor_day between 1 and 31), next_due date not null, actor_id uuid not null references public.profiles(user_id),created_at timestamptz not null default clock_timestamp()
);
create table aw_private.global_expenses(
 id uuid primary key, category_id uuid not null references aw_private.global_categories(id),category_name text not null,
 location_id uuid references public.locations(id),driver_id uuid references public.profiles(user_id),
 amount_millimes bigint not null check(amount_millimes>0),expense_date date not null,due_date date,note text not null check(char_length(note)<=500),
 photo text check(char_length(photo) between 50 and 900000 and photo ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
 actor_id uuid not null references public.profiles(user_id),created_at timestamptz not null default clock_timestamp(),cancelled_at timestamptz,
 recurring_id uuid references aw_private.global_recurring(id), unique(recurring_id,expense_date)
);
create index aw_global_expense_date on aw_private.global_expenses(expense_date);
create index aw_global_expense_due on aw_private.global_expenses(due_date) where cancelled_at is null;
create table aw_private.global_expense_payments(
 id uuid primary key,expense_id uuid not null references aw_private.global_expenses(id),
 amount_millimes bigint not null check(amount_millimes>0),method text not null check(method in ('cash','transfer','cheque')),
 status text not null check(status in ('pending','cleared','rejected')),reference text not null check(char_length(reference)<=120),
 cheque_due date, note text not null check(char_length(note)<=500),photo text check(char_length(photo) between 50 and 900000 and photo ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
 actor_id uuid not null references public.profiles(user_id),created_at timestamptz not null default clock_timestamp(),
 reviewed_at timestamptz,reviewed_by uuid references public.profiles(user_id),review_note text,
 check((method='cheque')=(cheque_due is not null)),check(method='cheque' or status='cleared')
);
create index aw_global_ep_expense on aw_private.global_expense_payments(expense_id);
create unique index aw_global_ep_cheque on aw_private.global_expense_payments(lower(reference)) where method='cheque' and status<>'rejected';
create table aw_private.global_reversals(
 id uuid primary key,target_kind text not null check(target_kind in ('capital','expense','expense_payment','supplier_payment','vehicle_expense')),
 target_id uuid not null,actor_id uuid not null references public.profiles(user_id),note text not null check(char_length(note) between 1 and 500),
 created_at timestamptz not null default clock_timestamp(),unique(target_kind,target_id)
);
create table aw_private.global_requests(id uuid primary key, actor_id uuid not null references public.profiles(user_id), action text not null,payload jsonb not null,result jsonb not null);
create table aw_private.global_reauth_sessions(session_id uuid primary key,actor_id uuid not null references public.profiles(user_id),used_at timestamptz not null default clock_timestamp());
alter table aw_private.global_categories enable row level security;
alter table aw_private.global_capital enable row level security;
alter table aw_private.global_recurring enable row level security;
alter table aw_private.global_expenses enable row level security;
alter table aw_private.global_expense_payments enable row level security;
alter table aw_private.global_reversals enable row level security;
alter table aw_private.global_requests enable row level security;
alter table aw_private.global_reauth_sessions enable row level security;
revoke all on aw_private.global_categories,aw_private.global_capital,aw_private.global_recurring,aw_private.global_expenses,aw_private.global_expense_payments,aw_private.global_reversals,aw_private.global_requests,aw_private.global_reauth_sessions from public,anon,authenticated,service_role;
-- Require a fresh password-authenticated session, created by Auth, and use it once.
create function aw_private.global_reauth() returns void language plpgsql security invoker set search_path='' as $$
declare sid uuid:=nullif(auth.jwt()->>'session_id','')::uuid; now_at timestamptz:=clock_timestamp();
begin
 if sid is null or not exists(select 1 from auth.sessions s where s.id=sid and s.user_id=auth.uid() and s.created_at>=now_at-interval '2 minutes' and s.created_at<=now_at and (s.not_after is null or s.not_after>now_at))
 or not exists(select 1 from jsonb_array_elements(coalesce(auth.jwt()->'amr','[]'::jsonb)) a where a->>'method'='password' and (a->>'timestamp') ~ '^[0-9]+$' and to_timestamp((a->>'timestamp')::double precision)>=now_at-interval '2 minutes') then
 raise exception 'Confirmez votre mot de passe administrateur' using errcode='42501';end if;
 insert into aw_private.global_reauth_sessions(session_id,actor_id) values(sid,auth.uid()) on conflict do nothing;
 if not found then raise exception 'Confirmez de nouveau le mot de passe' using errcode='42501';end if;
end $$;
create function aw_private.global_reversed(k text,i uuid) returns boolean language sql stable security invoker set search_path='' as $$select exists(select 1 from aw_private.global_reversals r where r.target_kind=k and r.target_id=i)$$;
create function aw_private.global_book(p_location uuid) returns bigint language sql stable security invoker set search_path='' as $$
select (coalesce((select sum(amount_millimes) from public.sale_cash_entries where location_id=p_location),0)+coalesce((select sum(amount_millimes) from aw_private.cash_movements where location_id=p_location),0))::bigint
$$;
create function aw_private.global_reserved() returns bigint language sql stable security invoker set search_path='' as $$
select (coalesce((select sum(amount_millimes) from aw_private.supplier_payments where status='pending' and not aw_private.global_reversed('supplier_payment',id)),0)+coalesce((select sum(p.amount_millimes) from aw_private.global_expense_payments p join aw_private.global_expenses e on e.id=p.expense_id where p.status='pending' and e.cancelled_at is null and not aw_private.global_reversed('expense_payment',p.id)),0))::bigint
$$;
create or replace function aw_private.commercial_cash(p_location uuid) returns bigint language sql stable security invoker set search_path='' as $$
select aw_private.global_book(p_location)-case when p_location=aw_private.stock_depot() then aw_private.global_reserved() else 0 end
$$;
create or replace function aw_private.supplier_paid(p_id uuid,p_status text) returns bigint language sql stable security invoker set search_path='' as $$
select coalesce(sum(amount_millimes),0)::bigint from aw_private.supplier_payments where invoice_id=p_id and status=p_status and not aw_private.global_reversed('supplier_payment',id)
$$;
-- Keep the original cash payment path; all new transfers and cheques use the same funds.
create function aw_private.global_supplier_guard() returns trigger language plpgsql security invoker set search_path='' as $$
declare dep uuid:=aw_private.stock_depot();
begin
 perform aw_private.stock_lock();
 if tg_op='INSERT' and new.method in ('transfer','cheque') then
 if new.amount_millimes>aw_private.commercial_cash(dep) then raise exception 'Liquidité globale insuffisante' using errcode='22023';end if;
 if new.method='cheque' and exists(select 1 from aw_private.global_expense_payments p where p.method='cheque' and lower(p.reference)=lower(new.reference) and p.status<>'rejected' and not aw_private.global_reversed('expense_payment',p.id)) then raise exception 'N° de chèque déjà utilisé' using errcode='23505';end if;
 if new.method='transfer' then insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(new.id,dep,auth.uid(),'supplier_payment',-new.amount_millimes,'Virement fournisseur');end if;
 elsif tg_op='UPDATE' and old.status='pending' and new.status='cleared' then
 if aw_private.global_reversed('supplier_payment',new.id) then raise exception 'Paiement annulé' using errcode='22023';end if;
 if aw_private.global_book(dep)<aw_private.global_reserved() then raise exception 'Liquidité insuffisante pour honorer les chèques' using errcode='22023';end if;
 insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(new.id,dep,auth.uid(),'supplier_payment',-new.amount_millimes,'Chèque fournisseur débité');
 end if;
 return new;
end $$;
create trigger aw_global_supplier_guard before insert or update of status on aw_private.supplier_payments for each row execute function aw_private.global_supplier_guard();
create function aw_private.global_ep_sum(i uuid,st text) returns bigint language sql stable security invoker set search_path='' as $$
select coalesce(sum(p.amount_millimes),0)::bigint from aw_private.global_expense_payments p where p.expense_id=i and p.status=st and not aw_private.global_reversed('expense_payment',p.id)
$$;
create function aw_private.global_ep_add(i uuid,eid uuid,p jsonb) returns void language plpgsql security invoker set search_path='' as $$
declare exp aw_private.global_expenses%rowtype; v bigint; m text:=p->>'method'; ref text:=btrim(coalesce(p->>'reference','')); due date; dep uuid:=aw_private.stock_depot();
begin
 select * into exp from aw_private.global_expenses where id=eid for update;
 if not found or exp.cancelled_at is not null then raise exception 'Dépense indisponible' using errcode='22023';end if;
 v:=aw_private.finance_amount(p->>'amount_millimes');
 if m is null or m not in ('cash','transfer','cheque') or v>exp.amount_millimes-aw_private.global_ep_sum(eid,'cleared')-aw_private.global_ep_sum(eid,'pending') or v>aw_private.commercial_cash(dep) then raise exception 'Montant, mode ou liquidité invalide' using errcode='22023';end if;
 if m='cheque' then
 due:=nullif(p->>'cheque_due','')::date;
 if ref='' or due is null or exists(select 1 from aw_private.supplier_payments s where s.method='cheque' and lower(s.reference)=lower(ref) and s.status<>'rejected' and not aw_private.global_reversed('supplier_payment',s.id)) then raise exception 'Numéro / échéance de chèque invalide ou déjà utilisé' using errcode='22023';end if;
 else insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(i,dep,auth.uid(),'general_expense',-v,'Règlement '||exp.category_name);end if;
 insert into aw_private.global_expense_payments(id,expense_id,amount_millimes,method,status,reference,cheque_due,note,photo,actor_id) values(i,eid,v,m,case when m='cheque' then 'pending' else 'cleared' end,ref,due,btrim(coalesce(p->>'note','')),nullif(p->>'photo',''),auth.uid());
end $$;
create function aw_private.global_generate() returns void language plpgsql security invoker set search_path='' as $$
declare r aw_private.global_recurring%rowtype; d date; nextmonth date; n integer;
begin
 perform aw_private.stock_lock();
 for r in select * from aw_private.global_recurring where active and next_due<=aw_private.finance_day()+30 for update loop
 d:=r.next_due;n:=0;
 while d<=aw_private.finance_day()+30 and n<24 loop
 insert into aw_private.global_expenses(id,category_id,category_name,location_id,driver_id,amount_millimes,expense_date,due_date,note,actor_id,recurring_id) values(gen_random_uuid(),r.category_id,r.category_name,r.location_id,r.driver_id,r.amount_millimes,d,d,r.note,r.actor_id,r.id) on conflict(recurring_id,expense_date) do nothing;
 nextmonth:=(date_trunc('month',d)+interval '1 month')::date;
 d:=nextmonth+least(r.anchor_day-1,((nextmonth+interval '1 month')::date-nextmonth)-1);n:=n+1;
 end loop;
 update aw_private.global_recurring set next_due=d where id=r.id;
 end loop;
end $$;
-- Reversal is append-only in the cash ledger; original entries and proofs remain.
create function aw_private.global_reverse_cash(p_req uuid,p_target uuid,p_kind text,p_note text) returns void language plpgsql security invoker set search_path='' as $$
declare m aw_private.cash_movements%rowtype;
begin
 select * into m from aw_private.cash_movements where id=p_target and kind=p_kind;
 if found then
 if m.amount_millimes>0 and m.amount_millimes>aw_private.commercial_cash(m.location_id) then raise exception 'Annulation impossible : liquidité insuffisante' using errcode='22023';end if;
 insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(p_req,m.location_id,auth.uid(),'finance_reversal',-m.amount_millimes,p_note);
 end if;
end $$;
create function aw_private.global_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare req aw_private.global_requests%rowtype; dep uuid:=aw_private.stock_depot(); actor uuid:=auth.uid(); note text:=btrim(coalesce(p_data->>'note',''));
 amount bigint; k text; target uuid; cat aw_private.global_categories%rowtype; cap aw_private.global_capital%rowtype; exp aw_private.global_expenses%rowtype; ep aw_private.global_expense_payments%rowtype; sp aw_private.supplier_payments%rowtype; ve aw_private.vehicle_expenses%rowtype;
 loc uuid; driver uuid; date1 date; due1 date; recurring boolean; recid uuid; result jsonb;
begin
 perform aw_private.supplier_assert_admin();perform aw_private.stock_lock();
 if p_id is null or jsonb_typeof(p_data) is distinct from 'object' or char_length(note)>500 or p_action is null or p_action not in ('capital','category_add','category_toggle','expense','expense_pay','expense_cheque','recurring_stop','reverse') then raise exception 'Commande invalide' using errcode='22023';end if;
 select * into req from aw_private.global_requests where id=p_id;
 if found then if req.actor_id=actor and req.action=p_action and req.payload=p_data then return req.result;end if;raise exception 'Identifiant déjà utilisé' using errcode='40001';end if;
 if p_action in ('capital','reverse') then perform aw_private.global_reauth();if note='' then raise exception 'Motif obligatoire' using errcode='22023';end if;end if;
 if p_action='capital' then
 k:=p_data->>'kind';amount:=aw_private.finance_amount(p_data->>'amount_millimes');
 if k is null or k not in ('initial','addition','withdrawal') then raise exception 'Type de capital invalide' using errcode='22023';end if;
 if k='withdrawal' and amount>aw_private.commercial_cash(dep) then raise exception 'Liquidité globale insuffisante' using errcode='22023';end if;
 if k='addition' and not exists(select 1 from aw_private.global_capital where kind='initial' and cancelled_at is null) then raise exception 'Enregistrez d’abord le capital initial' using errcode='22023';end if;
 insert into aw_private.global_capital(id,kind,amount_millimes,actor_id,note) values(p_id,k,amount,actor,note);
 insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(p_id,dep,actor,case k when 'initial' then 'capital_initial' when 'addition' then 'capital_add' else 'personal_withdrawal' end,case when k='withdrawal' then -amount else amount end,note);
 elsif p_action='category_add' then
 insert into aw_private.global_categories(id,name) values(p_id,btrim(coalesce(p_data->>'name','')));
 elsif p_action='category_toggle' then
 if jsonb_typeof(p_data->'active') is distinct from 'boolean' then raise exception 'État invalide' using errcode='22023';end if;
 update aw_private.global_categories set active=(p_data->>'active')::boolean where id=(p_data->>'category_id')::uuid;
 if not found then raise exception 'Catégorie inconnue' using errcode='22023';end if;
 elsif p_action='expense' then
 select * into cat from aw_private.global_categories where id=(p_data->>'category_id')::uuid and active;
 if not found then raise exception 'Catégorie inactive ou inconnue' using errcode='22023';end if;
 amount:=aw_private.finance_amount(p_data->>'amount_millimes');loc:=nullif(p_data->>'location_id','')::uuid;driver:=nullif(p_data->>'driver_id','')::uuid;
 date1:=(p_data->>'expense_date')::date;due1:=nullif(p_data->>'due_date','')::date;recurring:=coalesce((p_data->>'recurring')::boolean,false);
 if date1 is null or date1>aw_private.finance_day() or (loc is not null and not exists(select 1 from public.locations where id=loc and active and kind in ('truck','depot'))) or (driver is not null and not exists(select 1 from public.profiles where user_id=driver and active and role='driver')) then raise exception 'Date / affectation invalide' using errcode='22023';end if;
 if cat.name='Rémunération chauffeurs' and driver is null then raise exception 'Sélectionnez le chauffeur' using errcode='22023';end if;
 if (driver is not null or cat.name='Rémunération chauffeurs') and recurring then raise exception 'Rémunération chauffeur non récurrente' using errcode='22023';end if;
 if recurring then
 if due1 is null or due1<aw_private.finance_day() then raise exception 'Échéance récurrente requise' using errcode='22023';end if;
 recid:=gen_random_uuid();
 insert into aw_private.global_recurring(id,category_id,category_name,location_id,driver_id,amount_millimes,note,anchor_day,next_due,actor_id)
 values(recid,cat.id,cat.name,loc,driver,amount,note,extract(day from due1)::int,(date_trunc('month',due1)+interval '1 month')::date+least(extract(day from due1)::int-1,((date_trunc('month',due1)+interval '2 month')::date-(date_trunc('month',due1)+interval '1 month')::date)-1),actor);
 end if;
 insert into aw_private.global_expenses(id,category_id,category_name,location_id,driver_id,amount_millimes,expense_date,due_date,note,photo,actor_id,recurring_id) values(p_id,cat.id,cat.name,loc,driver,amount,date1,due1,note,nullif(p_data->>'photo',''),actor,recid);
 if coalesce(p_data->'payment'->>'amount_millimes','0')<>'0' then perform aw_private.global_ep_add(gen_random_uuid(),p_id,p_data->'payment');end if;
 elsif p_action='expense_pay' then
 perform aw_private.global_ep_add(p_id,(p_data->>'expense_id')::uuid,p_data->'payment');
 elsif p_action='expense_cheque' then
 select * into ep from aw_private.global_expense_payments where id=(p_data->>'payment_id')::uuid for update;
 if not found or ep.status<>'pending' or aw_private.global_reversed('expense_payment',ep.id) or exists(select 1 from aw_private.global_expenses where id=ep.expense_id and cancelled_at is not null) then raise exception 'Chèque non disponible' using errcode='22023';end if;
 k:=p_data->>'decision';if k is null or k not in ('cleared','rejected') or (k='rejected' and note='') then raise exception 'Décision invalide' using errcode='22023';end if;
 if k='cleared' then
 if aw_private.global_book(dep)<aw_private.global_reserved() then raise exception 'Liquidité insuffisante pour honorer les chèques' using errcode='22023';end if;
 insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note) values(ep.id,dep,actor,'general_expense',-ep.amount_millimes,'Chèque dépense débité');
 end if;
 update aw_private.global_expense_payments set status=k,reviewed_at=clock_timestamp(),reviewed_by=actor,review_note=btrim(coalesce(p_data->>'note','')) where id=ep.id;
 elsif p_action='recurring_stop' then
 update aw_private.global_recurring set active=false where id=(p_data->>'recurring_id')::uuid and active;
 if not found then raise exception 'Récurrence indisponible' using errcode='22023';end if;
 elsif p_action='reverse' then
 k:=p_data->>'target_kind';target:=(p_data->>'target_id')::uuid;
 if k is null or target is null or aw_private.global_reversed(k,target) then raise exception 'Opération indisponible ou déjà annulée' using errcode='22023';end if;
 if k='capital' then
 select * into cap from aw_private.global_capital where id=target and cancelled_at is null for update;
 if not found then raise exception 'Capital indisponible' using errcode='22023';end if;
 perform aw_private.global_reverse_cash(p_id,target,case cap.kind when 'initial' then 'capital_initial' when 'addition' then 'capital_add' else 'personal_withdrawal' end,note);
 update aw_private.global_capital set cancelled_at=clock_timestamp() where id=target;
 elsif k='supplier_payment' then
 select * into sp from aw_private.supplier_payments where id=target for update;
 if not found or sp.status='rejected' then raise exception 'Paiement indisponible' using errcode='22023';end if;
 if sp.status='pending' then update aw_private.supplier_payments set status='rejected',reviewed_at=clock_timestamp(),reviewed_by=actor,review_note=btrim(coalesce(p_data->>'note','')) where id=target;
 else perform aw_private.global_reverse_cash(p_id,target,'supplier_payment',note);end if;
 elsif k='vehicle_expense' then
 select * into ve from aw_private.vehicle_expenses where id=target for update;
 if not found then raise exception 'Dépense indisponible' using errcode='22023';end if;
 perform aw_private.global_reverse_cash(p_id,target,'expense',note);
 update aw_private.vehicle_expenses set posted=false,status='rejected',reviewed_at=clock_timestamp(),reviewed_by=actor,review_note='Annulée : '||btrim(coalesce(p_data->>'note','')) where id=target;
 elsif k='expense_payment' then
 select * into ep from aw_private.global_expense_payments where id=target for update;
 if not found or ep.status='rejected' or exists(select 1 from aw_private.global_expenses where id=ep.expense_id and cancelled_at is not null) then raise exception 'Paiement indisponible' using errcode='22023';end if;
 if ep.status='pending' then update aw_private.global_expense_payments set status='rejected',reviewed_by=actor,reviewed_at=clock_timestamp(),review_note=btrim(coalesce(p_data->>'note','')) where id=target;
 else perform aw_private.global_reverse_cash(p_id,target,'general_expense',note);end if;
 elsif k='expense' then
 select * into exp from aw_private.global_expenses where id=target and cancelled_at is null for update;
 if not found then raise exception 'Dépense indisponible' using errcode='22023';end if;
 -- A paid expense must have its payments reversed first to keep each reversal traceable.
 if aw_private.global_ep_sum(target,'cleared')+aw_private.global_ep_sum(target,'pending')>0 then raise exception 'Annulez d’abord les règlements de cette dépense' using errcode='22023';end if;
 update aw_private.global_expenses set cancelled_at=clock_timestamp() where id=target;
 else raise exception 'Type d’annulation invalide' using errcode='22023';end if;
 insert into aw_private.global_reversals(id,target_kind,target_id,actor_id,note) values(p_id,k,target,actor,note);
 end if;
 result:=jsonb_build_object('id',p_id);insert into aw_private.global_requests values(p_id,actor,p_action,p_data,result);return result;
end $$;
create or replace function aw_private.finance_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 raise exception 'Utilisez Paramètres > Capital (mot de passe requis)' using errcode='42501'; 
 end if;
 result:=jsonb_build_object('id',p_id);
 insert into aw_private.finance_requests values(p_id,actor,p_action,p_data,result);return result;
end $$;
-- Management indicators: sales attributed to their invoice date, corrected to current state.
create function aw_private.global_sales(p_from date,p_to date) returns table(day date,location_id uuid,sales bigint,margin bigint) language sql stable security invoker set search_path='' as $$
select (s.created_at at time zone 'Africa/Tunis')::date,s.location_id,aw_private.commercial_net(s.id), 
 aw_private.commercial_net(s.id)-coalesce((select sum((a.remaining+coalesce((select sum(e.packs) from public.sale_returns r join public.stock_entries e on e.document_id=r.id where r.sale_id=s.id and e.lot_id=a.lot_id and e.phase='damage'),0))*a.cost_pack) from aw_private.commercial_allocations(s.id) a),0)::bigint
from public.sales s where (s.created_at at time zone 'Africa/Tunis')::date between p_from and p_to
$$;
create function aw_private.global_expense_json(i uuid) returns jsonb language sql stable security invoker set search_path='' as $$
select to_jsonb(e)-'photo'||jsonb_build_object('has_photo',e.photo is not null,'location_name',l.name,'driver_name',p.display_name,
 'paid_millimes',aw_private.global_ep_sum(e.id,'cleared'),'pending_millimes',aw_private.global_ep_sum(e.id,'pending'),
 'payments',coalesce((select jsonb_agg(to_jsonb(pay)-'photo'||jsonb_build_object('has_photo',pay.photo is not null,'reversed',aw_private.global_reversed('expense_payment',pay.id)) order by pay.created_at desc) from aw_private.global_expense_payments pay where pay.expense_id=e.id),'[]'::jsonb))
 from aw_private.global_expenses e left join public.locations l on l.id=e.location_id left join public.profiles p on p.user_id=e.driver_id where e.id=i
$$;
create function aw_private.global_overview(p_from date default null,p_to date default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d date:=aw_private.finance_day(); a date:=coalesce(p_from,date_trunc('month',aw_private.finance_day())::date); b date:=coalesce(p_to,aw_private.finance_day()); dep uuid:=aw_private.stock_depot(); data jsonb; 
begin
 perform aw_private.supplier_assert_admin();
 if a>b or b-a>366 or b>d+366 then raise exception 'Période invalide (367 jours maximum)' using errcode='22023';end if;
 with sales as materialized (select * from aw_private.global_sales(a,b)),
 charges as materialized (
 select e.expense_date as day,e.location_id,e.amount_millimes amount,aw_private.global_ep_sum(e.id,'cleared') paid 
 from aw_private.global_expenses e where e.cancelled_at is null and e.expense_date between a and least(b,d)
 union all select e.expense_date,e.location_id,e.amount_millimes,e.amount_millimes from aw_private.vehicle_expenses e where e.posted and e.expense_date between a and least(b,d)
 ),
 loss as materialized (select (e.created_at at time zone 'Africa/Tunis')::date as day,e.from_id location_id,sum(e.packs*pl.unit_cost_millimes*case when pl.cost_basis='bottle' then pl.bottles_per_pack else 1 end)::bigint amount
 from public.stock_entries e join public.stock_documents x on x.id=e.document_id join public.purchase_lots t on t.id=e.lot_id join public.purchase_lines pl on pl.id=t.purchase_line_id
 where x.kind in ('damage','inventory') and e.from_id is not null and e.to_id is null and (e.created_at at time zone 'Africa/Tunis')::date between a and b group by 1,2),
 central as materialized (select (created_at at time zone 'Africa/Tunis')::date as day,amount_millimes amount from aw_private.cash_movements where location_id=dep union all select (created_at at time zone 'Africa/Tunis')::date,amount_millimes from public.sale_cash_entries where location_id=dep),
 days as (select generate_series(a,least(b,d),interval '1 day')::date as day)
 select jsonb_build_object('today',d,'from',a,'to',b,'book_millimes',aw_private.global_book(dep),'reserved_millimes',aw_private.global_reserved(),'available_millimes',aw_private.commercial_cash(dep),
 'truck_cash_millimes',coalesce((select sum(aw_private.global_book(l.id)) from public.locations l where kind='truck'),0),
 'pending_handover_millimes',coalesce((select sum(expected_millimes) from aw_private.cash_closures where reviewed_at is null),0),
 'stock_millimes',coalesce((select sum(s.packs*pl.unit_cost_millimes*case when pl.cost_basis='bottle' then pl.bottles_per_pack else 1 end) from public.stock_balances s join public.purchase_lots t on t.id=s.lot_id join public.purchase_lines pl on pl.id=t.purchase_line_id),0),
 'customer_debt_millimes',coalesce((select sum(aw_private.commercial_net(s.id)-aw_private.commercial_paid(s.id)) from public.sales s),0),
 'supplier_debt_millimes',coalesce((select sum(aw_private.supplier_total(i.id)-aw_private.supplier_paid(i.id,'cleared')) from public.purchase_invoices i join aw_private.supplier_terms t on t.invoice_id=i.id where i.status='confirmed' and t.regularized),0),
 'unknown_invoices',(select count(*) from public.purchase_invoices i left join aw_private.supplier_terms t on t.invoice_id=i.id where i.status='confirmed' and not coalesce(t.regularized,false)),
 'initial_millimes',(select amount_millimes from aw_private.global_capital where kind='initial' and cancelled_at is null),
 'additional_millimes',coalesce((select sum(amount_millimes) from aw_private.global_capital where kind='addition' and cancelled_at is null),0),
 'withdrawn_millimes',coalesce((select sum(amount_millimes) from aw_private.global_capital where kind='withdrawal' and cancelled_at is null),0),
 'legacy_funds_millimes',coalesce((select sum(amount_millimes) from aw_private.cash_movements where kind='funding'),0),
 'sales_millimes',coalesce((select sum(sales) from sales),0),'margin_millimes',coalesce((select sum(margin) from sales),0),'expenses_millimes',coalesce((select sum(amount) from charges),0),'expenses_paid_millimes',coalesce((select sum(paid) from charges),0),'loss_millimes',coalesce((select sum(amount) from loss),0),
 'locations',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'name',l.name,'kind',l.kind,'cash_millimes',aw_private.global_book(l.id),'stock_millimes',coalesce((select sum(s.packs*pl.unit_cost_millimes*case when pl.cost_basis='bottle' then pl.bottles_per_pack else 1 end) from public.stock_balances s join public.purchase_lots t on t.id=s.lot_id join public.purchase_lines pl on pl.id=t.purchase_line_id where s.location_id=l.id),0),
 'sales_millimes',coalesce((select sum(sales) from sales where location_id=l.id),0),'margin_millimes',coalesce((select sum(margin) from sales where location_id=l.id),0),'expenses_millimes',coalesce((select sum(amount) from charges where location_id=l.id),0),'expenses_paid_millimes',coalesce((select sum(paid) from charges where location_id=l.id),0),'loss_millimes',coalesce((select sum(amount) from loss where location_id=l.id),0)) order by l.code) from public.locations l where l.kind in ('depot','truck')),'[]'::jsonb),
 'series',coalesce((select jsonb_agg(jsonb_build_object('day',days.day,'sales',coalesce((select sum(sales) from sales s where s.day=days.day),0),'margin',coalesce((select sum(margin) from sales s where s.day=days.day),0),'expenses',coalesce((select sum(amount) from charges c where c.day=days.day),0),'loss',coalesce((select sum(amount) from loss f where f.day=days.day),0),'book',coalesce((select sum(amount) from central c where c.day<=days.day),0)) order by days.day) from days),'[]'::jsonb),
 'categories',coalesce((select jsonb_agg(to_jsonb(c) order by name) from aw_private.global_categories c),'[]'::jsonb),
 'drivers',coalesce((select jsonb_agg(jsonb_build_object('id',p.user_id,'name',p.display_name,'location_id',(select l.id from public.driver_assignments asg join public.locations l on l.truck_id=asg.truck_id and l.kind='truck' where asg.driver_id=p.user_id and asg.ended_at is null limit 1)) order by p.display_name) from public.profiles p where role='driver' and active),'[]'::jsonb),
 'capital',coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('actor',p.display_name) order by c.created_at desc) from aw_private.global_capital c join public.profiles p on p.user_id=c.actor_id),'[]'::jsonb),
 'recurring',coalesce((select jsonb_agg(to_jsonb(r) order by next_due) from aw_private.global_recurring r),'[]'::jsonb),
 'expenses',coalesce((select jsonb_agg(aw_private.global_expense_json(e.id) order by e.expense_date desc,e.created_at desc) from aw_private.global_expenses e where e.expense_date between a and b or (e.cancelled_at is null and e.amount_millimes>aw_private.global_ep_sum(e.id,'cleared'))),'[]'::jsonb),
 'vehicle_expenses',coalesce((select jsonb_agg(to_jsonb(e)-'photo'||jsonb_build_object('has_photo',e.photo is not null,'location_name',l.name,'driver_name',p.display_name,'reversed',aw_private.global_reversed('vehicle_expense',e.id)) order by e.expense_date desc,e.created_at desc) from aw_private.vehicle_expenses e join public.locations l on l.id=e.location_id join public.profiles p on p.user_id=e.actor_id where e.expense_date between a and b or e.status='pending'),'[]'::jsonb),
 'reversals',coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('actor',p.display_name) order by r.created_at desc) from aw_private.global_reversals r join public.profiles p on p.user_id=r.actor_id),'[]'::jsonb),
 'movements',coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at desc) from aw_private.cash_movements m where (m.created_at at time zone 'Africa/Tunis')::date between a and b),'[]'::jsonb)
 ) into data;
 return data;
end $$;
create function aw_private.global_photo(p_id uuid,p_payment boolean default false) returns text language plpgsql stable security definer set search_path='' as $$begin perform aw_private.supplier_assert_admin();if p_payment then return (select photo from aw_private.global_expense_payments where id=p_id);end if;return (select photo from aw_private.global_expenses where id=p_id);end $$;
-- Surface reversal status in the supplier invoice journal.
create or replace function aw_private.supplier_invoice_json(p_id uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('id',i.id,'supplier_id',i.supplier_id,'supplier_name',i.supplier_name,'reference',i.invoice_reference,'invoice_date',i.invoice_date,'received_on',i.received_on,'status',i.status,'version',i.version,'gross_millimes',i.amount_millimes,
 'discount_millimes',coalesce(t.discount_millimes,0),'vat_millimes',coalesce(t.vat_millimes,0),'stamp_millimes',coalesce(t.stamp_millimes,0),'due_date',t.due_date,'regularized',coalesce(t.regularized,false),'has_photo',t.photo is not null,
 'total_millimes',aw_private.supplier_total(i.id),'paid_millimes',aw_private.supplier_paid(i.id,'cleared'),'pending_millimes',aw_private.supplier_paid(i.id,'pending'),
 'payments',coalesce((select jsonb_agg(to_jsonb(p)-'photo'||jsonb_build_object('has_photo',p.photo is not null,'reversed',aw_private.global_reversed('supplier_payment',p.id)) order by p.created_at desc) from aw_private.supplier_payments p where p.invoice_id=i.id),'[]'::jsonb))
 from public.purchase_invoices i left join aw_private.supplier_terms t on t.invoice_id=i.id where i.id=p_id
$$;
create or replace function aw_private.finance_metrics(p_location uuid,p_day date) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'sales_millimes',coalesce((select sum(aw_private.commercial_net(s.id)) from public.sales s where s.location_id=p_location and (s.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'sales_count',(select count(*) from public.sales s where s.location_id=p_location and s.status='confirmed' and (s.created_at at time zone 'Africa/Tunis')::date=p_day),
 'payments_millimes',coalesce((select sum(e.amount_millimes) from public.sale_cash_entries e where e.location_id=p_location and e.kind='sale_payment' and (e.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'collections_millimes',coalesce((select sum(e.amount_millimes) from public.sale_cash_entries e where e.location_id=p_location and e.kind='collection' and (e.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'refunds_millimes',coalesce((select -sum(e.amount_millimes) from public.sale_cash_entries e where e.location_id=p_location and e.kind in ('refund','void_refund') and (e.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'expenses_millimes',coalesce((select -sum(m.amount_millimes) from aw_private.cash_movements m where m.location_id=p_location and (m.kind='expense' or (m.kind='finance_reversal' and exists(select 1 from aw_private.global_reversals r where r.id=m.id and r.target_kind='vehicle_expense'))) and (m.created_at at time zone 'Africa/Tunis')::date=p_day),0),
 'available_millimes',aw_private.commercial_cash(p_location),
 'packs',coalesce((select sum(b.packs) from public.stock_balances b where b.location_id=p_location),0)
 );
$$;

-- Expose only role-checked functions, never private tables. Existing functions retain grants.
revoke all on function aw_private.global_reauth(),aw_private.global_reversed(text,uuid),aw_private.global_book(uuid),aw_private.global_reserved(),aw_private.global_supplier_guard(),aw_private.global_ep_sum(uuid,text),aw_private.global_ep_add(uuid,uuid,jsonb),aw_private.global_generate(),aw_private.global_reverse_cash(uuid,uuid,text,text),aw_private.global_command(uuid,text,jsonb),aw_private.global_sales(date,date),aw_private.global_expense_json(uuid),aw_private.global_overview(date,date),aw_private.global_photo(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function aw_private.global_command(uuid,text,jsonb),aw_private.global_overview(date,date),aw_private.global_photo(uuid,boolean) to authenticated;
create function public.aw_global_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$select aw_private.global_command(p_id,p_action,p_data)$$;
create function public.aw_global_overview(p_from date default null,p_to date default null) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.global_overview(p_from,p_to)$$;
create function public.aw_global_photo(p_id uuid,p_payment boolean default false) returns text language sql stable security invoker set search_path='' as $$select aw_private.global_photo(p_id,p_payment)$$;
revoke all on function public.aw_global_command(uuid,text,jsonb),public.aw_global_overview(date,date),public.aw_global_photo(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.aw_global_command(uuid,text,jsonb),public.aw_global_overview(date,date),public.aw_global_photo(uuid,boolean) to authenticated;
notify pgrst,'reload schema';
