-- AW Distribution only. Prices/stock in whole packs; no tax, sales or financial writes.
alter table public.products add column sale_price_per_pack_millimes bigint
  check (sale_price_per_pack_millimes between 1 and 999999999999999);
revoke insert (sale_price_bottle_millimes), update (sale_price_bottle_millimes) on public.products from authenticated;
grant insert (sale_price_per_pack_millimes), update (sale_price_per_pack_millimes) on public.products to authenticated;
comment on column public.products.sale_price_per_pack_millimes is 'Confirmed sale price per whole pack. Previous bottle and legacy pack fields are retained read-only for verification.';
comment on table public.products is 'Whole-pack stock and sale price; no tax assumptions or purchase cost.';
-- Fixed logical transit location; no commercial transactions.
insert into public.locations(code,name,kind) values ('TRANSIT','En transit','transit');

create table public.stock_documents (
  id uuid primary key,
  kind text not null check (kind in ('receipt','load','return','transfer','damage','inventory')),
  status text not null check (status in ('applied','pending','rejected')),
  source_id uuid references public.locations(id),
  destination_id uuid references public.locations(id),
  actor_id uuid not null references public.profiles(user_id),
  payload jsonb not null,
  note text not null default '' check(char_length(note)<=300),
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  closed_by uuid references public.profiles(user_id),
  check (source_id is not null or destination_id is not null),
  check (source_id is distinct from destination_id),
  check ((status='pending')=(closed_at is null and closed_by is null))
);
create index stock_docs_source_idx on public.stock_documents(source_id,created_at desc);
create index stock_docs_dest_idx on public.stock_documents(destination_id,created_at desc);
create index stock_docs_actor_idx on public.stock_documents(actor_id);
create index stock_docs_closer_idx on public.stock_documents(closed_by);
create table public.stock_balances (
  location_id uuid not null references public.locations(id),
  lot_id uuid not null references public.purchase_lots(id),
  packs bigint not null check(packs between 0 and 9007199254740991),
  primary key(location_id,lot_id)
);
create index stock_balances_lot_idx on public.stock_balances(lot_id);
create table public.stock_entries (
  id bigint generated always as identity primary key,
  document_id uuid not null references public.stock_documents(id),
  phase text not null check(phase in ('receipt','move','send','receive','reject','damage','inventory')),
  lot_id uuid not null references public.purchase_lots(id),
  from_id uuid references public.locations(id),
  to_id uuid references public.locations(id),
  packs bigint not null check(packs>0),
  created_at timestamptz not null default now(),
  unique(document_id,phase,lot_id),
  check(from_id is distinct from to_id),
  check(from_id is not null or to_id is not null)
);
create index stock_entries_lot_idx on public.stock_entries(lot_id);
create index stock_entries_from_idx on public.stock_entries(from_id,id);
create index stock_entries_to_idx on public.stock_entries(to_id,id);

create table public.stock_counts (
  id uuid primary key,
  location_id uuid not null references public.locations(id),
  product_id uuid not null references public.products(id),
  expected_packs bigint not null check(expected_packs>=0),
  counted_packs bigint not null check(counted_packs between 0 and 9007199254740991),
  stock_revision bigint not null,
  actor_id uuid not null references public.profiles(user_id),
  note text not null default '' check(char_length(note)<=300),
  status text not null default 'submitted' check(status in ('submitted','approved','rejected','surplus')),
  created_at timestamptz not null default now(),
  reviewed_by uuid references public.profiles(user_id),
  reviewed_at timestamptz,
  check((status='submitted')=(reviewed_by is null and reviewed_at is null))
);
create index stock_counts_location_idx on public.stock_counts(location_id,created_at desc);
create index stock_counts_product_idx on public.stock_counts(product_id);
create index stock_counts_actor_idx on public.stock_counts(actor_id);
create index stock_counts_reviewer_idx on public.stock_counts(reviewed_by);

alter table public.stock_documents enable row level security;
alter table public.stock_balances enable row level security;
alter table public.stock_entries enable row level security;
alter table public.stock_counts enable row level security;
revoke all on public.stock_documents,public.stock_balances,public.stock_entries,public.stock_counts from public,anon,authenticated,service_role;
grant select on public.stock_documents,public.stock_balances,public.stock_entries,public.stock_counts to authenticated;
revoke all on sequence public.stock_entries_id_seq from public,anon,authenticated,service_role;
create policy stock_docs_admin on public.stock_documents for select to authenticated using ((select aw_private.is_active_admin()));
create policy stock_balances_admin on public.stock_balances for select to authenticated using ((select aw_private.is_active_admin()));
create policy stock_entries_admin on public.stock_entries for select to authenticated using ((select aw_private.is_active_admin()));
create policy stock_counts_admin on public.stock_counts for select to authenticated using ((select aw_private.is_active_admin()));

-- Serialize stock writes for the initial single warehouse/two-truck business.
-- All stock entry points (including purchase receipt) acquire this xact lock.
create function aw_private.stock_lock() returns void language sql security invoker set search_path='' as $$
  select pg_advisory_xact_lock(481901,4);
$$;
create function aw_private.stock_apply(p_document uuid,p_phase text,p_lot uuid,p_from uuid,p_to uuid,p_packs bigint)
returns void language plpgsql security invoker set search_path='' as $$
begin
  if p_packs<=0 or p_from is not distinct from p_to then raise exception 'Invalid stock entry' using errcode='22023'; end if;
  if p_from is not null then
    update public.stock_balances set packs=packs-p_packs where location_id=p_from and lot_id=p_lot and packs>=p_packs;
    if not found then raise exception 'Insufficient stock' using errcode='22023'; end if;
  end if;
  if p_to is not null then
    insert into public.stock_balances(location_id,lot_id,packs) values(p_to,p_lot,p_packs)
    on conflict(location_id,lot_id) do update set packs=public.stock_balances.packs+excluded.packs;
  end if;
  insert into public.stock_entries(document_id,phase,lot_id,from_id,to_id,packs) values(p_document,p_phase,p_lot,p_from,p_to,p_packs);
end $$;

create function aw_private.stock_depot() returns uuid language plpgsql stable security invoker set search_path='' as $$
declare v uuid;
begin
  select id into strict v from public.locations where kind='depot' and active;
  return v;
end $$;
create function aw_private.stock_transit() returns uuid language sql stable security invoker set search_path='' as $$
  select id from public.locations where code='TRANSIT' and kind='transit';
$$;
create function aw_private.stock_own_truck() returns uuid language sql stable security invoker set search_path='' as $$
  select id from public.locations where kind='truck' and active and aw_private.can_read_truck(truck_id) limit 1;
$$;

create function aw_private.stock_receive_lot(p_lot uuid)
returns void language plpgsql security invoker set search_path='' as $$
declare v record; v_depot uuid;
begin
  perform aw_private.stock_lock();
  if exists(select 1 from public.stock_documents where id=p_lot and kind='receipt') then return; end if;
  select l.packs,i.status,coalesce(i.confirmed_by,auth.uid()) actor into strict v
  from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id join public.purchase_invoices i on i.id=l.invoice_id where t.id=p_lot;
  if v.status not in ('draft','confirmed') or v.actor is null then raise exception 'Invalid purchase receipt'; end if;
  v_depot:=aw_private.stock_depot();
  insert into public.stock_documents(id,kind,status,destination_id,actor_id,payload,closed_at,closed_by)
    values(p_lot,'receipt','applied',v_depot,v.actor,jsonb_build_object('lot_id',p_lot),now(),v.actor);
  perform aw_private.stock_apply(p_lot,'receipt',p_lot,null,v_depot,v.packs);
end $$;
create function aw_private.stock_on_lot()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
  perform aw_private.stock_receive_lot(new.id);
  return new;
end $$;
-- Block concurrent lot inserts across the backfill and trigger installation.
lock table public.purchase_lots in share row exclusive mode;
-- Existing confirmed purchases, if any, are imported once without touching cost or purchase history.
do $$ declare v record; begin
  for v in select t.id from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id
    join public.purchase_invoices i on i.id=l.invoice_id where i.status='confirmed' order by t.received_on,t.lot_number loop
    perform aw_private.stock_receive_lot(v.id);
  end loop;
end $$;
create trigger stock_receipt_after_lot after insert on public.purchase_lots for each row execute function aw_private.stock_on_lot();

-- A product packaging format is part of its physical SKU. Create another SKU
-- if it changes after a confirmed purchase; never merge incompatible packs.
create function aw_private.stock_protect_packaging() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if (new.bottles_per_pack is distinct from old.bottles_per_pack or new.size_ml is distinct from old.size_ml)
     and not aw_private.is_active_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if (new.bottles_per_pack is distinct from old.bottles_per_pack or new.size_ml is distinct from old.size_ml)
    and exists(select 1 from public.purchase_lines l join public.purchase_lots t on t.purchase_line_id=l.id where l.product_id=old.id) then
    raise exception 'Create a new SKU for changed packaging' using errcode='22023';
  end if;
  return new;
end $$;
create trigger stock_packaging_guard before update of bottles_per_pack,size_ml on public.products for each row execute function aw_private.stock_protect_packaging();

create function aw_private.stock_allocate(p_doc uuid,p_phase text,p_product uuid,p_from uuid,p_to uuid,p_packs bigint)
returns void language plpgsql security invoker set search_path='' as $$
declare v record; remaining bigint:=p_packs; take bigint;
begin
  for v in select b.lot_id,b.packs from public.stock_balances b join public.purchase_lots t on t.id=b.lot_id
    join public.purchase_lines l on l.id=t.purchase_line_id
    where b.location_id=p_from and b.packs>0 and l.product_id=p_product
    order by t.received_on,t.lot_number loop
    take:=least(remaining,v.packs);
    perform aw_private.stock_apply(p_doc,p_phase,v.lot_id,p_from,p_to,take);
    remaining:=remaining-take;
    exit when remaining=0;
  end loop;
  if remaining<>0 then raise exception 'Insufficient stock for requested quantity' using errcode='22023'; end if;
end $$;

create function aw_private.stock_move(p_id uuid,p_kind text,p_source uuid,p_destination uuid,p_lines jsonb,p_note text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid(); v_admin boolean:=aw_private.is_active_admin(); v_own uuid; v_depot uuid; v_transit uuid;
  v_source text; v_dest text; v_existing public.stock_documents%rowtype; v_line record; v_phase text; v_to uuid;
  v_note text:=btrim(coalesce(p_note,''));
begin
  if v_actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
  perform aw_private.stock_lock();
  v_admin:=aw_private.is_active_admin();
  v_own:=aw_private.stock_own_truck();
  if not v_admin and v_own is null then raise exception 'No active assignment' using errcode='42501'; end if;
  if p_id is null or p_kind is null or p_kind not in ('load','return','transfer','damage') or p_source is null
     or p_lines is null or jsonb_typeof(p_lines)<>'array' or char_length(v_note)>300 then raise exception 'Invalid request' using errcode='22023'; end if;
  if jsonb_array_length(p_lines) not between 1 and 100 then raise exception 'Invalid line count' using errcode='22023'; end if;
  v_depot:=aw_private.stock_depot();v_transit:=aw_private.stock_transit();
  select kind into v_source from public.locations where id=p_source and active;
  select kind into v_dest from public.locations where id=p_destination and active;
  if p_kind='load' then
    if p_source<>v_depot or v_dest is distinct from 'truck' or (not v_admin and p_destination is distinct from v_own) then raise exception 'Forbidden load' using errcode='42501'; end if;
  elsif p_kind='return' then
    if v_source is distinct from 'truck' or p_destination is distinct from v_depot or (not v_admin and p_source is distinct from v_own) then raise exception 'Forbidden return' using errcode='42501'; end if;
  elsif p_kind='transfer' then
    if v_source is distinct from 'truck' or v_dest is distinct from 'truck' or p_source=p_destination or (not v_admin and p_source is distinct from v_own) then raise exception 'Forbidden transfer' using errcode='42501'; end if;
  else
    if v_source is null or v_source='transit' or p_destination is not null or v_note='' or (not v_admin and p_source is distinct from v_own) then raise exception 'Forbidden damage' using errcode='42501'; end if;
  end if;
  select * into v_existing from public.stock_documents where id=p_id;
  if found then
    if v_existing.actor_id=v_actor and v_existing.kind=p_kind and v_existing.source_id=p_source and v_existing.destination_id is not distinct from p_destination
      and v_existing.payload=p_lines and v_existing.note=v_note then return p_id; end if;
    raise exception 'Request id already used' using errcode='40001';
  end if;
  if (select count(distinct value->>'product_id') from jsonb_array_elements(p_lines))<>jsonb_array_length(p_lines) then raise exception 'Duplicate product line' using errcode='22023'; end if;
  insert into public.stock_documents(id,kind,status,source_id,destination_id,actor_id,payload,note,closed_at,closed_by)
    values(p_id,p_kind,case when p_kind='transfer' then 'pending' else 'applied' end,p_source,p_destination,v_actor,p_lines,v_note,
    case when p_kind='transfer' then null else now() end,case when p_kind='transfer' then null else v_actor end);
  v_phase:=case when p_kind='transfer' then 'send' when p_kind='damage' then 'damage' else 'move' end;
  v_to:=case when p_kind='transfer' then v_transit else p_destination end;
  for v_line in select value item from jsonb_array_elements(p_lines) order by value->>'product_id' loop
    if jsonb_typeof(v_line.item)<>'object' or coalesce(v_line.item->>'packs','') !~ '^[1-9][0-9]{0,8}$' then raise exception 'Invalid quantity' using errcode='22023'; end if;
    perform aw_private.stock_allocate(p_id,v_phase,(v_line.item->>'product_id')::uuid,p_source,v_to,(v_line.item->>'packs')::bigint);
  end loop;
  return p_id;
end $$;

create function aw_private.stock_finish_transfer(p_id uuid,p_accept boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid(); v_admin boolean:=aw_private.is_active_admin(); v_own uuid; d public.stock_documents%rowtype; v record;
  v_status text; v_to uuid;
begin
  if v_actor is null or p_id is null or p_accept is null then raise exception 'Invalid transfer' using errcode='42501'; end if;
  perform aw_private.stock_lock();
  v_admin:=aw_private.is_active_admin();
  v_own:=aw_private.stock_own_truck();
  select * into d from public.stock_documents where id=p_id and kind='transfer' for update;
  if not found or (not v_admin and (v_own is null or d.destination_id<>v_own)) then raise exception 'Forbidden transfer' using errcode='42501'; end if;
  v_status:=case when p_accept then 'applied' else 'rejected' end;
  if d.status=v_status then return p_id; end if;
  if d.status<>'pending' then raise exception 'Transfer already closed' using errcode='40001'; end if;
  v_to:=case when p_accept then d.destination_id else d.source_id end;
  for v in select lot_id,packs from public.stock_entries where document_id=p_id and phase='send' order by lot_id loop
    perform aw_private.stock_apply(p_id,case when p_accept then 'receive' else 'reject' end,v.lot_id,aw_private.stock_transit(),v_to,v.packs);
  end loop;
  update public.stock_documents set status=v_status,closed_at=now(),closed_by=v_actor where id=p_id;
  return p_id;
end $$;

create function aw_private.stock_quantity(p_location uuid,p_product uuid)
returns bigint language sql stable security invoker set search_path='' as $$
  select coalesce(sum(b.packs),0)::bigint from public.stock_balances b join public.purchase_lots t on t.id=b.lot_id join public.purchase_lines l on l.id=t.purchase_line_id where b.location_id=p_location and l.product_id=p_product;
$$;
create function aw_private.stock_revision(p_location uuid,p_product uuid)
returns bigint language sql stable security invoker set search_path='' as $$
  select coalesce(max(e.id),0) from public.stock_entries e join public.purchase_lots t on t.id=e.lot_id join public.purchase_lines l on l.id=t.purchase_line_id where (e.from_id=p_location or e.to_id=p_location) and l.product_id=p_product;
$$;
create function aw_private.stock_submit_count(p_id uuid,p_location uuid,p_product uuid,p_counted bigint,p_expected bigint,p_revision bigint,p_note text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid();v_admin boolean:=aw_private.is_active_admin();v_own uuid;d public.stock_counts%rowtype;v_note text:=btrim(coalesce(p_note,''));
begin
  if v_actor is null then raise exception 'Forbidden count' using errcode='42501'; end if;
  perform aw_private.stock_lock();
  v_admin:=aw_private.is_active_admin();
  v_own:=aw_private.stock_own_truck();
  if not v_admin and (v_own is null or p_location is distinct from v_own) then raise exception 'Forbidden count' using errcode='42501'; end if;
  if p_id is null or p_counted is null or p_counted not between 0 and 9007199254740991 or p_expected is null or p_revision is null or char_length(v_note)>300
    or not exists(select 1 from public.locations where id=p_location and active and kind in ('depot','truck')) or not exists(select 1 from public.products where id=p_product) then raise exception 'Invalid count' using errcode='22023'; end if;
  select * into d from public.stock_counts where id=p_id;
  if found then
    if d.actor_id=v_actor and d.location_id=p_location and d.product_id=p_product and d.counted_packs=p_counted and d.expected_packs=p_expected and d.stock_revision=p_revision and d.note=v_note then return p_id; end if;
    raise exception 'Count id already used' using errcode='40001';
  end if;
  if aw_private.stock_quantity(p_location,p_product)<>p_expected or aw_private.stock_revision(p_location,p_product)<>p_revision then raise exception 'Stock changed; recount' using errcode='40001'; end if;
  insert into public.stock_counts(id,location_id,product_id,expected_packs,counted_packs,stock_revision,actor_id,note)
    values(p_id,p_location,p_product,p_expected,p_counted,p_revision,v_actor,v_note);
  return p_id;
end $$;
create function aw_private.stock_review_count(p_id uuid,p_accept boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare d public.stock_counts%rowtype;v_actor uuid:=auth.uid();v_status text;
begin
  if v_actor is null or not aw_private.is_active_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if p_id is null or p_accept is null then raise exception 'Invalid review' using errcode='22023'; end if;
  perform aw_private.stock_lock();
  if not aw_private.is_active_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  select * into d from public.stock_counts where id=p_id for update;
  if not found then raise exception 'Count not found' using errcode='22023'; end if;
  v_status:=case when not p_accept then 'rejected' when d.counted_packs>d.expected_packs then 'surplus' else 'approved' end;
  if d.status=v_status then return p_id; end if;
  if d.status<>'submitted' then raise exception 'Count already reviewed' using errcode='40001'; end if;
  if p_accept then
    if aw_private.stock_quantity(d.location_id,d.product_id)<>d.expected_packs or aw_private.stock_revision(d.location_id,d.product_id)<>d.stock_revision then raise exception 'Stock changed; recount' using errcode='40001'; end if;
    if d.counted_packs<d.expected_packs then
      insert into public.stock_documents(id,kind,status,source_id,actor_id,payload,note,closed_at,closed_by)
        values(d.id,'inventory','applied',d.location_id,v_actor,jsonb_build_object('count_id',d.id),d.note,now(),v_actor);
      perform aw_private.stock_allocate(d.id,'inventory',d.product_id,d.location_id,null,d.expected_packs-d.counted_packs);
    end if;
    -- Surpluses are flagged, never create stock with an invented cost or provenance.
  end if;
  update public.stock_counts set status=v_status,reviewed_at=now(),reviewed_by=v_actor where id=p_id;
  return p_id;
end $$;

-- One safe, scoped response; no acquisition prices, even for admin in this view.
-- Admin-only raw tables and Achats retain audit and lot original cost.
create function aw_private.stock_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_admin boolean:=aw_private.is_active_admin();v_own uuid;v_depot uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  v_own:=aw_private.stock_own_truck();v_depot:=aw_private.stock_depot();
  if not v_admin and v_own is null then raise exception 'No assignment' using errcode='42501'; end if;
  return jsonb_build_object(
    'admin',v_admin,'own',v_own,'depot',v_depot,
    'locations',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'code',code,'kind',kind) order by code) from public.locations where active and (v_admin or kind in ('truck','depot'))),'[]'::jsonb),
    'products',coalesce((select jsonb_agg(jsonb_build_object('id',id,'code',code,'name',name,'brand',brand,'bottles_per_pack',bottles_per_pack,'active',active) order by code) from public.products),'[]'::jsonb),
    'balances',coalesce((select jsonb_agg(to_jsonb(q)) from (
      select b.location_id,l.product_id,sum(b.packs)::bigint packs,aw_private.stock_revision(b.location_id,l.product_id) revision
      from public.stock_balances b join public.purchase_lots t on t.id=b.lot_id join public.purchase_lines l on l.id=t.purchase_line_id
      where v_admin or b.location_id in (v_own,v_depot) group by b.location_id,l.product_id) q),'[]'::jsonb),
    'documents',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
      select d.id,d.kind,d.status,d.source_id,d.destination_id,d.created_at,d.note,
        coalesce((select jsonb_agg(jsonb_build_object('lot_number',t.lot_number,'product_id',l.product_id,'packs',e.packs) order by t.received_on,t.lot_number)
         from public.stock_entries e join public.purchase_lots t on t.id=e.lot_id join public.purchase_lines l on l.id=t.purchase_line_id where e.document_id=d.id and e.phase not in ('receive','reject')),'[]'::jsonb) allocations
      from public.stock_documents d where v_admin or d.source_id=v_own or d.destination_id=v_own
      order by (d.status='pending') desc,d.created_at desc limit 300) q),'[]'::jsonb),
    'counts',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
      select id,location_id,product_id,expected_packs,counted_packs,status,note,created_at from public.stock_counts where v_admin or location_id=v_own
      order by (status='submitted') desc,created_at desc limit 200) q),'[]'::jsonb)
  );
end $$;

revoke all on function aw_private.stock_lock(),aw_private.stock_apply(uuid,text,uuid,uuid,uuid,bigint),aw_private.stock_depot(),aw_private.stock_transit(),aw_private.stock_own_truck(),aw_private.stock_receive_lot(uuid),aw_private.stock_on_lot(),aw_private.stock_protect_packaging(),aw_private.stock_allocate(uuid,text,uuid,uuid,uuid,bigint),aw_private.stock_quantity(uuid,uuid),aw_private.stock_revision(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function aw_private.stock_move(uuid,text,uuid,uuid,jsonb,text),aw_private.stock_finish_transfer(uuid,boolean),aw_private.stock_submit_count(uuid,uuid,uuid,bigint,bigint,bigint,text),aw_private.stock_review_count(uuid,boolean),aw_private.stock_overview() from public,anon,authenticated,service_role;
grant execute on function aw_private.stock_move(uuid,text,uuid,uuid,jsonb,text),aw_private.stock_finish_transfer(uuid,boolean),aw_private.stock_submit_count(uuid,uuid,uuid,bigint,bigint,bigint,text),aw_private.stock_review_count(uuid,boolean),aw_private.stock_overview() to authenticated;
create function public.aw_stock_move(p_id uuid,p_kind text,p_source uuid,p_destination uuid,p_lines jsonb,p_note text) returns uuid language sql security invoker set search_path='' as $$ select aw_private.stock_move(p_id,p_kind,p_source,p_destination,p_lines,p_note); $$;
create function public.aw_stock_finish_transfer(p_id uuid,p_accept boolean) returns uuid language sql security invoker set search_path='' as $$ select aw_private.stock_finish_transfer(p_id,p_accept); $$;
create function public.aw_stock_submit_count(p_id uuid,p_location uuid,p_product uuid,p_counted bigint,p_expected bigint,p_revision bigint,p_note text) returns uuid language sql security invoker set search_path='' as $$ select aw_private.stock_submit_count(p_id,p_location,p_product,p_counted,p_expected,p_revision,p_note); $$;
create function public.aw_stock_review_count(p_id uuid,p_accept boolean) returns uuid language sql security invoker set search_path='' as $$ select aw_private.stock_review_count(p_id,p_accept); $$;
create function public.aw_stock_overview() returns jsonb language sql stable security invoker set search_path='' as $$ select aw_private.stock_overview(); $$;
revoke all on function public.aw_stock_move(uuid,text,uuid,uuid,jsonb,text),public.aw_stock_finish_transfer(uuid,boolean),public.aw_stock_submit_count(uuid,uuid,uuid,bigint,bigint,bigint,text),public.aw_stock_review_count(uuid,boolean),public.aw_stock_overview() from public,anon,authenticated,service_role;
grant execute on function public.aw_stock_move(uuid,text,uuid,uuid,jsonb,text),public.aw_stock_finish_transfer(uuid,boolean),public.aw_stock_submit_count(uuid,uuid,uuid,bigint,bigint,bigint,text),public.aw_stock_review_count(uuid,boolean),public.aw_stock_overview() to authenticated;
notify pgrst,'reload schema';
