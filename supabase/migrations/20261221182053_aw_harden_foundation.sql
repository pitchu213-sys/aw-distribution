-- Tighten the built-in automatic RLS event-trigger helper, if present.
-- Its owner and event trigger are left intact; API roles must not execute it.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    if not exists (
      select 1 from pg_catalog.pg_proc p
      where p.oid = to_regprocedure('public.rls_auto_enable()')
        and p.prorettype = 'event_trigger'::regtype
    ) then
      raise exception 'public.rls_auto_enable is not an event trigger; review before changing grants';
    end if;
    execute 'revoke execute on function public.rls_auto_enable() from public, anon, authenticated, service_role';
  end if;
end $$;

-- Cover the composite FK separately from history and open-assignment indexes.
create index driver_assignments_driver_role_fk_idx on public.driver_assignments(driver_id, driver_role);
