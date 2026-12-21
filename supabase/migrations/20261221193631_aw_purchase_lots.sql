-- Mission 03-B. Manual purchase documents and immutable original-cost lots.
-- No available-stock balances, tax calculation, supplier debt or payment.
create table public.purchase_invoices (
  id uuid primary key,
  supplier_id uuid not null references public.suppliers(id) on delete restrict,
  supplier_name text not null,
  invoice_reference text not null check (invoice_reference=btrim(invoice_reference) and char_length(invoice_reference) between 1 and 120),
  invoice_date date not null,
  received_on date not null,
  status text not null default 'draft' check (status in ('draft','confirmed','cancelled')),
  amount_millimes bigint not null default 0 check (amount_millimes between 0 and 9007199254740991),
  version integer not null default 1 check (version>0),
  created_by uuid not null references public.profiles(user_id) on delete restrict,
  updated_by uuid not null references public.profiles(user_id) on delete restrict,
  confirmed_by uuid references public.profiles(user_id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  confirmed_at timestamptz,
  check ((status='confirmed')=(confirmed_at is not null and confirmed_by is not null))
);
create unique index purchase_invoice_supplier_reference on public.purchase_invoices(supplier_id, lower(invoice_reference)) where status<>'cancelled';
create index purchase_invoice_supplier_idx on public.purchase_invoices(supplier_id);
create index purchase_invoice_date_idx on public.purchase_invoices(invoice_date desc,id);
create index purchase_invoice_creator_idx on public.purchase_invoices(created_by);
create index purchase_invoice_updater_idx on public.purchase_invoices(updated_by);
create index purchase_invoice_confirmer_idx on public.purchase_invoices(confirmed_by);

create table public.purchase_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.purchase_invoices(id) on delete restrict,
  position integer not null check (position between 1 and 100),
  product_id uuid not null references public.products(id) on delete restrict,
  product_name text not null,
  product_brand text not null,
  product_code text not null,
  size_ml integer not null check (size_ml>0),
  bottles_per_pack integer not null check (bottles_per_pack between 1 and 1000),
  packs integer not null check (packs between 1 and 100000),
  cost_basis text not null check (cost_basis in ('bottle','pack')),
  unit_cost_millimes bigint not null check (unit_cost_millimes between 1 and 99999999),
  -- Exact integer millimes: never divide a pack cost or round it to a bottle price.
  amount_millimes bigint generated always as
    (packs::bigint*unit_cost_millimes*case when cost_basis='bottle' then bottles_per_pack else 1 end) stored,
  check (amount_millimes between 1 and 9007199254740991),
  unique(invoice_id,position)
);
create index purchase_lines_product_idx on public.purchase_lines(product_id);

-- A lot references one immutable confirmed line: source quantity, pack size,
-- original cost and invoice need not be copied or recalculated from the catalogue.
create table public.purchase_lots (
  id uuid primary key default gen_random_uuid(),
  lot_number bigint generated always as identity unique,
  purchase_line_id uuid not null unique references public.purchase_lines(id) on delete restrict,
  received_on date not null,
  created_at timestamptz not null default now()
);
create index purchase_lots_receipt_idx on public.purchase_lots(received_on,id);

create table aw_private.purchase_events (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.purchase_invoices(id) on delete restrict,
  actor_id uuid not null references public.profiles(user_id) on delete restrict,
  action text not null check (action in ('create','edit','confirm','cancel')),
  version integer not null,
  snapshot jsonb not null,
  occurred_at timestamptz not null default now(),
  unique(invoice_id,version)
);
create index purchase_events_actor_idx on aw_private.purchase_events(actor_id);

alter table public.purchase_invoices enable row level security;
alter table public.purchase_lines enable row level security;
alter table public.purchase_lots enable row level security;
alter table aw_private.purchase_events enable row level security;
revoke all on public.purchase_invoices,public.purchase_lines,public.purchase_lots,aw_private.purchase_events from public,anon,authenticated,service_role;
grant select on public.purchase_invoices,public.purchase_lines,public.purchase_lots to authenticated;
revoke all on sequence public.purchase_lots_lot_number_seq from public,anon,authenticated,service_role;
create policy purchase_invoices_admin_read on public.purchase_invoices for select to authenticated using ((select aw_private.is_active_admin()));
create policy purchase_lines_admin_read on public.purchase_lines for select to authenticated using ((select aw_private.is_active_admin()));
create policy purchase_lots_admin_read on public.purchase_lots for select to authenticated using ((select aw_private.is_active_admin()));

-- Internal audit helper. Never exposed or granted to clients.
create function aw_private.record_purchase_event(p_id uuid,p_action text)
returns void language sql security invoker set search_path='' as $$
  insert into aw_private.purchase_events(invoice_id,actor_id,action,version,snapshot)
  select i.id,(select auth.uid()),p_action,i.version,
    jsonb_build_object('invoice',to_jsonb(i),'lines',
      coalesce((select jsonb_agg(to_jsonb(l) order by l.position) from public.purchase_lines l where l.invoice_id=i.id),'[]'::jsonb),
      'lots',coalesce((select jsonb_agg(to_jsonb(t) order by l.position) from public.purchase_lots t join public.purchase_lines l on l.id=t.purchase_line_id where l.invoice_id=i.id),'[]'::jsonb))
  from public.purchase_invoices i where i.id=p_id;
$$;
revoke all on function aw_private.record_purchase_event(uuid,text) from public,anon,authenticated,service_role;

-- A private transactional command is privileged solely to prevent clients
-- bypassing the workflow with direct writes. Authorization runs before data use.
create function aw_private.save_purchase_draft(p_id uuid,p_expected_version integer,p_supplier_id uuid,p_reference text,p_invoice_date date,p_received_on date,p_lines jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  v_actor uuid := auth.uid();
  v_invoice public.purchase_invoices%rowtype;
  v_supplier public.suppliers%rowtype;
  v_product public.products%rowtype;
  v_line record;
  v_packs integer;
  v_basis text;
  v_cost bigint;
  v_total numeric;
  v_action text;
begin
  if v_actor is null or not aw_private.is_active_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if p_id is null or p_supplier_id is null or p_reference is null or char_length(btrim(p_reference)) not between 1 and 120
     or p_invoice_date is null or p_received_on is null or p_invoice_date > (now() at time zone 'Africa/Tunis')::date
     or p_received_on > (now() at time zone 'Africa/Tunis')::date
     or p_lines is null or jsonb_typeof(p_lines)<>'array' then raise exception 'Invalid purchase header' using errcode='22023'; end if;
  if jsonb_array_length(p_lines) not between 1 and 100 then raise exception 'Invalid purchase line count' using errcode='22023'; end if;
  select * into v_invoice from public.purchase_invoices where id=p_id for update;
  if found then
    if v_invoice.status<>'draft' or p_expected_version is distinct from v_invoice.version then raise exception 'Purchase changed or closed' using errcode='40001'; end if;
    v_action:='edit';
  else
    if p_expected_version is not null then raise exception 'Purchase not found' using errcode='40001'; end if;
    v_action:='create';
  end if;
  select * into v_supplier from public.suppliers where id=p_supplier_id and active for share;
  if not found then raise exception 'Supplier unavailable' using errcode='22023'; end if;
  if v_action='create' then
    insert into public.purchase_invoices(id,supplier_id,supplier_name,invoice_reference,invoice_date,received_on,created_by,updated_by)
    values(p_id,p_supplier_id,v_supplier.name,btrim(p_reference),p_invoice_date,p_received_on,v_actor,v_actor);
  else
    update public.purchase_invoices set supplier_id=p_supplier_id,supplier_name=v_supplier.name,invoice_reference=btrim(p_reference),
      invoice_date=p_invoice_date,received_on=p_received_on,version=version+1,updated_by=v_actor,updated_at=now() where id=p_id;
    -- Only draft lines may be replaced, in the same transaction; prior versions
    -- are retained as complete snapshots in the private audit.
    delete from public.purchase_lines where invoice_id=p_id;
  end if;
  for v_line in select e.value item,e.ordinality pos from jsonb_array_elements(p_lines) with ordinality as e(value,ordinality)
    order by e.value->>'product_id',e.ordinality loop
    if jsonb_typeof(v_line.item)<>'object'
       or coalesce(v_line.item->>'packs','') !~ '^[1-9][0-9]{0,5}$'
       or coalesce(v_line.item->>'unit_cost_millimes','') !~ '^[1-9][0-9]{0,7}$'
       or coalesce(v_line.item->>'bottles_per_pack','') !~ '^[1-9][0-9]{0,3}$'
       or coalesce(v_line.item->>'cost_basis','') not in ('bottle','pack') then raise exception 'Invalid purchase line' using errcode='22023'; end if;
    v_packs:=(v_line.item->>'packs')::integer; v_basis:=v_line.item->>'cost_basis'; v_cost:=(v_line.item->>'unit_cost_millimes')::bigint;
    if v_packs>100000 then raise exception 'Invalid pack quantity' using errcode='22023'; end if;
    select * into v_product from public.products where id=(v_line.item->>'product_id')::uuid and active for share;
    if not found or v_product.bottles_per_pack is distinct from (v_line.item->>'bottles_per_pack')::integer then
      raise exception 'Product unavailable or packaging changed' using errcode='22023';
    end if;
    insert into public.purchase_lines(invoice_id,position,product_id,product_name,product_code,product_brand,size_ml,bottles_per_pack,packs,cost_basis,unit_cost_millimes)
      values (p_id,v_line.pos,v_product.id,v_product.name,v_product.code,v_product.brand,v_product.size_ml,v_product.bottles_per_pack,v_packs,v_basis,v_cost);
  end loop;
  select sum(amount_millimes) into v_total from public.purchase_lines where invoice_id=p_id;
  if v_total is null or v_total>9007199254740991 then raise exception 'Invalid purchase amount' using errcode='22023'; end if;
  update public.purchase_invoices set amount_millimes=v_total::bigint where id=p_id;
  perform aw_private.record_purchase_event(p_id,v_action);
  return p_id;
end $$;

create function aw_private.transition_purchase(p_id uuid,p_expected_version integer,p_action text)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  v_actor uuid := auth.uid();
  v_invoice public.purchase_invoices%rowtype;
  v_total numeric;
  v_line record;
  v_product public.products%rowtype;
begin
  if v_actor is null or not aw_private.is_active_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if p_action is null or p_action not in ('confirm','cancel') or p_id is null or p_expected_version is null then raise exception 'Invalid purchase action' using errcode='22023'; end if;
  select * into v_invoice from public.purchase_invoices where id=p_id for update;
  if not found then raise exception 'Purchase not found' using errcode='40001'; end if;
  -- Retries of the same committed transition are harmless.
  if ((p_action='confirm' and v_invoice.status='confirmed') or (p_action='cancel' and v_invoice.status='cancelled'))
     and v_invoice.version=p_expected_version+1 then return p_id; end if;
  if v_invoice.status<>'draft' or v_invoice.version<>p_expected_version then raise exception 'Purchase changed or closed' using errcode='40001'; end if;
  if p_action='confirm' then
    perform 1 from public.suppliers where id=v_invoice.supplier_id and active for share;
    if not found then raise exception 'Supplier unavailable' using errcode='22023'; end if;
    for v_line in select * from public.purchase_lines where invoice_id=p_id order by product_id,position loop
      select * into v_product from public.products where id=v_line.product_id and active for share;
      if not found or v_product.bottles_per_pack is distinct from v_line.bottles_per_pack or v_product.size_ml is distinct from v_line.size_ml then
        raise exception 'Product unavailable or packaging changed; review draft' using errcode='22023';
      end if;
    end loop;
    select sum(amount_millimes) into v_total from public.purchase_lines where invoice_id=p_id;
    if v_total is null or v_total<>v_invoice.amount_millimes then raise exception 'Inconsistent purchase amount' using errcode='22023'; end if;
    insert into public.purchase_lots(purchase_line_id,received_on)
      select id,v_invoice.received_on from public.purchase_lines where invoice_id=p_id order by position;
    update public.purchase_invoices set status='confirmed',confirmed_at=now(),confirmed_by=v_actor,
      updated_by=v_actor,updated_at=now(),version=version+1 where id=p_id;
  else
    update public.purchase_invoices set status='cancelled',updated_by=v_actor,updated_at=now(),version=version+1 where id=p_id;
  end if;
  perform aw_private.record_purchase_event(p_id,p_action);
  return p_id;
end $$;
revoke all on function aw_private.save_purchase_draft(uuid,integer,uuid,text,date,date,jsonb),aw_private.transition_purchase(uuid,integer,text) from public,anon,authenticated,service_role;
grant execute on function aw_private.save_purchase_draft(uuid,integer,uuid,text,date,date,jsonb),aw_private.transition_purchase(uuid,integer,text) to authenticated;

-- Exposed RPC wrappers are SECURITY INVOKER. Only authenticated callers can
-- execute; the private command re-checks the active admin identity.
create function public.aw_save_purchase_draft(p_id uuid,p_expected_version integer,p_supplier_id uuid,p_reference text,p_invoice_date date,p_received_on date,p_lines jsonb)
returns uuid language sql security invoker set search_path='' as $$
  select aw_private.save_purchase_draft(p_id,p_expected_version,p_supplier_id,p_reference,p_invoice_date,p_received_on,p_lines);
$$;
create function public.aw_transition_purchase(p_id uuid,p_expected_version integer,p_action text)
returns uuid language sql security invoker set search_path='' as $$
  select aw_private.transition_purchase(p_id,p_expected_version,p_action);
$$;
revoke all on function public.aw_save_purchase_draft(uuid,integer,uuid,text,date,date,jsonb),public.aw_transition_purchase(uuid,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.aw_save_purchase_draft(uuid,integer,uuid,text,date,date,jsonb),public.aw_transition_purchase(uuid,integer,text) to authenticated;
comment on table public.purchase_lots is 'One lot per confirmed purchase line. Original quantities and cost are in the immutable source line; not available stock.';
comment on table public.purchase_invoices is 'Manual supplier document, amount before any automatic fiscal treatment. Confirmation creates lots, not inventory balances or payments.';
notify pgrst,'reload schema';
