-- Internal liquidity transfers. Vehicle funding is not capital, income or an expense.
alter table aw_private.cash_movements drop constraint cash_movements_kind_check;
alter table aw_private.cash_movements add constraint cash_movements_kind_check check(kind in ('expense','handover_out','handover_in','funding','supplier_payment','capital_initial','capital_add','personal_withdrawal','general_expense','finance_reversal','truck_fund_out','truck_fund_in'));

create table aw_private.truck_funds(
 id uuid primary key,
 location_id uuid not null references public.locations(id),
 requested_by uuid not null references public.profiles(user_id),
 amount_millimes bigint not null check(amount_millimes between 1 and 999999999999),
 note text not null check(char_length(note)<=500),
 source text not null check(source in ('request','direct')),
 status text not null check(status in ('pending','approved','rejected')),
 created_at timestamptz not null default clock_timestamp(),
 reviewed_by uuid references public.profiles(user_id),
 reviewed_at timestamptz,
 review_note text check(char_length(review_note)<=500),
 check ((status='pending' and reviewed_by is null and reviewed_at is null) or (status<>'pending' and reviewed_by is not null and reviewed_at is not null)),
 check(source<>'direct' or status='approved')
);
create table aw_private.truck_fund_commands(
 id uuid primary key,
 actor_id uuid not null references public.profiles(user_id),
 action text not null,
 payload jsonb not null,
 result jsonb not null
);
alter table aw_private.truck_funds enable row level security;
alter table aw_private.truck_fund_commands enable row level security;
revoke all on aw_private.truck_funds,aw_private.truck_fund_commands from public,anon,authenticated,service_role;
create index aw_truck_fund_location on aw_private.truck_funds(location_id,created_at desc);
create index aw_truck_fund_pending on aw_private.truck_funds(location_id) where status='pending';
create index aw_truck_fund_requester on aw_private.truck_funds(requested_by);
create index aw_truck_fund_reviewer on aw_private.truck_funds(reviewed_by);
create index aw_truck_fund_actor on aw_private.truck_fund_commands(actor_id);

create function aw_private.truck_fund_overview(p_location uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare manager boolean:=aw_private.is_active_admin(); own uuid; loc uuid:=p_location;
begin
 if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'Accès refusé' using errcode='42501'; end if;
 if not manager then
  own:=aw_private.stock_own_truck();
  if own is null or (loc is not null and loc<>own) then raise exception 'Camion non autorisé' using errcode='42501'; end if;
  loc:=own;
 end if;
 if loc is not null and not exists(select 1 from public.locations l where l.id=loc and l.kind='truck' and l.active) then raise exception 'Camion inactif' using errcode='22023'; end if;
 return jsonb_build_object(
 'central_available_millimes',case when manager then aw_private.commercial_cash(aw_private.stock_depot()) else null end,
 'funded_today_millimes',case when loc is not null then coalesce((select sum(f.amount_millimes) from aw_private.truck_funds f where f.location_id=loc and f.status='approved' and (f.reviewed_at at time zone 'Africa/Tunis')::date=aw_private.finance_day()),0) else null end,
 'requests',coalesce((select jsonb_agg(to_jsonb(q) order by (q.status='pending') desc,q.created_at desc) from (select f.id,f.location_id,l.name location_name,f.amount_millimes,f.note,f.status,f.source,f.created_at,f.reviewed_at,f.review_note from aw_private.truck_funds f join public.locations l on l.id=f.location_id where (loc is null or f.location_id=loc) and (f.status='pending' or f.created_at>=now()-interval '90 days') order by (f.status='pending') desc,f.created_at desc limit 300) q),'[]'::jsonb),
 'pending_count',(select count(*) from aw_private.truck_funds f where (loc is null or f.location_id=loc) and f.status='pending'));
end $$;

create function aw_private.truck_fund_command(p_id uuid,p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); manager boolean:=aw_private.is_active_admin(); own uuid; loc uuid; dep uuid; amt bigint; n text; target uuid; item aw_private.truck_funds%rowtype; old aw_private.truck_fund_commands%rowtype; outcome jsonb;
begin
 if actor is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'Accès refusé' using errcode='42501';end if;
 if not manager then own:=aw_private.stock_own_truck();if own is null then raise exception 'Camion non autorisé' using errcode='42501';end if;end if;
 if p_id is null or p_action is null or p_action not in ('request','direct','approve','reject') or jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Commande invalide' using errcode='22023';end if;
 if (p_action='request' and manager) or (p_action<>'request' and not manager) then raise exception 'Action non autorisée' using errcode='42501';end if;
 perform aw_private.stock_lock();
 select * into old from aw_private.truck_fund_commands where id=p_id;
 if found then
  if old.actor_id<>actor or old.action<>p_action or old.payload<>p_data then raise exception 'Identifiant déjà utilisé' using errcode='40001';end if;
  return old.result;
 end if;
 n:=btrim(coalesce(p_data->>'note',''));
 if char_length(n)>500 then raise exception 'Note trop longue' using errcode='22023';end if;
 if p_action in ('request','direct') then
  loc:=(p_data->>'location_id')::uuid;
  if loc is null or (not manager and loc is distinct from own) then raise exception 'Camion non autorisé' using errcode='42501';end if;
  if coalesce(p_data->>'amount_millimes','') !~ '^[0-9]{1,12}$' then raise exception 'Montant invalide' using errcode='22023';end if;
  amt:=(p_data->>'amount_millimes')::bigint;
  if amt<=0 then raise exception 'Montant positif requis' using errcode='22023';end if;
  target:=p_id;
 else
  target:=(p_data->>'fund_id')::uuid;
  select * into item from aw_private.truck_funds where id=target for update;
  if not found or item.status<>'pending' then raise exception 'Demande déjà traitée ou introuvable' using errcode='22023';end if;
  loc:=item.location_id;amt:=item.amount_millimes;
  if p_data->>'location_id' is distinct from loc::text then raise exception 'Camion non autorisé' using errcode='42501';end if;
  if p_action='reject' and n='' then raise exception 'Motif du refus requis' using errcode='22023';end if;
 end if;
 if p_action<>'reject' then
  if not exists(select 1 from public.locations l join public.trucks t on t.id=l.truck_id where l.id=loc and l.kind='truck' and l.active and t.active) then raise exception 'Camion inactif' using errcode='22023';end if;
  perform aw_private.finance_assert_open(loc);
 end if;
 if p_action in ('direct','approve') then
  dep:=aw_private.stock_depot();
  if amt>aw_private.commercial_cash(dep) then raise exception 'Liquidité centrale insuffisante (hors sommes réservées)' using errcode='22023';end if;
  -- One transfer ID, two signed entries. Both commit or neither does.
  insert into aw_private.cash_movements(id,location_id,actor_id,kind,amount_millimes,note)
  values(target,dep,actor,'truck_fund_out',-amt,'Fond de caisse · '||(select name from public.locations where id=loc)),
        (target,loc,actor,'truck_fund_in',amt,'Fond de caisse · '||coalesce(nullif(n,''),nullif(item.note,''),'Transfert interne'));
 end if;
 if p_action in ('request','direct') then
  insert into aw_private.truck_funds(id,location_id,requested_by,amount_millimes,note,source,status,reviewed_by,reviewed_at)
  values(target,loc,actor,amt,n,p_action,case when p_action='direct' then 'approved' else 'pending' end,case when p_action='direct' then actor end,case when p_action='direct' then clock_timestamp() end) returning * into item;
 else
  update aw_private.truck_funds set status=case when p_action='approve' then 'approved' else 'rejected' end,reviewed_at=clock_timestamp(),reviewed_by=actor,review_note=n where id=target returning * into item;
 end if;
 outcome:=jsonb_build_object('id',target,'status',item.status,'location_id',loc,'amount_millimes',amt);
 insert into aw_private.truck_fund_commands values(p_id,actor,p_action,p_data,outcome);
 return outcome;
end $$;

revoke all on function aw_private.truck_fund_overview(uuid),aw_private.truck_fund_command(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function aw_private.truck_fund_overview(uuid),aw_private.truck_fund_command(uuid,text,jsonb) to authenticated;
create function public.aw_truck_fund_overview(p_location uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$select aw_private.truck_fund_overview(p_location)$$;
create function public.aw_truck_fund_command(p_id uuid,p_action text,p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$select aw_private.truck_fund_command(p_id,p_action,p_data)$$;
revoke all on function public.aw_truck_fund_overview(uuid),public.aw_truck_fund_command(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.aw_truck_fund_overview(uuid),public.aw_truck_fund_command(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
