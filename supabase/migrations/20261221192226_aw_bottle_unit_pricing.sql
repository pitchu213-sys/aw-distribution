-- Preserve every existing value and audit entry. The original input's unit
-- may be ambiguous; never silently divide, round or promote it.
alter table public.products add column sale_price_bottle_millimes bigint
  check (sale_price_bottle_millimes between 1 and 999999999999);

-- The former input remains readable for reconciliation, not writable or usable
-- as a selling price. Existing admin RLS policies and audit triggers remain.
revoke insert (sale_price_pack_millimes), update (sale_price_pack_millimes)
  on public.products from authenticated;
grant insert (sale_price_bottle_millimes), update (sale_price_bottle_millimes)
  on public.products to authenticated;
comment on column public.products.sale_price_pack_millimes is
  'Legacy value from Mission 03-A, read-only; unit not confirmed. Never use to calculate a sale or silently convert.';
comment on column public.products.sale_price_bottle_millimes is
  'Optional confirmed catalogue selling price per bottle, in integer millimes. Pack price is bottles_per_pack times this value.';
comment on table public.products is
  'Product reference. Whole-pack sales; indicative selling price per bottle in integer millimes. No purchase costs or tax assumptions.';
notify pgrst, 'reload schema';
