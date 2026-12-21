# Mission 02-A — Database identity and access foundation

Status: applied and verified on the **dedicated AW Distribution development project**, 21 December 2026. No other Supabase project was modified.

## Scope and design

- `profiles`: immutable Auth identity reference, unique normalized username, admin/driver role and activation state. The password and email remain in Supabase Auth. No database password table.
- `trucks`: two generic initial records, CAM-01 and CAM-02; no registrations or driver identity yet.
- `driver_assignments`: separates a physical truck from the driver account, preserves closed assignments, one open assignment per driver and truck, role FK excludes admin assignment.
- `locations`: DEPOT, CAM-01 and CAM-02 initially; transit locations can be introduced by the transfer workflow later.
- RLS on all four public tables, explicit grants. `anon` has no table access; authenticated users can only SELECT scoped rows. Even the administrator cannot write via the client directly. A server-only workflow must authorize and audit each future mutation.
- Two security-definer boolean authorization helpers are confined to a private, non-exposed schema, have fixed search paths, use the authenticated subject internally, and have no anonymous EXECUTE grant. Do not expose that schema via Data API.
- Hardened the pre-existing automatic RLS event-trigger function by revoking client execution while leaving the trigger enabled.

## Verification performed

1. Supabase CLI 3.7.0 generated the two migration files locally. After applying through Supabase, filenames were aligned with the actual remote migration versions.
2. Both migrations and the access test succeeded against an isolated local PGlite PostgreSQL engine using a minimal simulated Auth schema and roles. This is a SQL syntax/behavior check; not a full local Supabase stack.
3. Tested against the actual dedicated Supabase PostgreSQL project using `tests/identity_rls.sql`, once after the first migration and again after hardening. Results passed:
   - administrator sees all scoped test profiles, trucks, locations and assignment history;
   - driver 1 and driver 2 see their current truck/location and own profile only;
   - disabled profile, unauthenticated role, and anonymous Auth session denied;
   - unassigned driver sees own profile but no truck or location;
   - direct role escalation, reassignment and admin direct write grants denied;
   - duplicate active driver/truck assignments, admin assignment and invalid truck location rejected.
4. After rollback: **0 Auth users, 0 profiles, 0 driver assignments, 2 trucks, 3 locations, 4 RLS-enabled tables**. No synthetic fixtures retained.
5. Security advisor after hardening: no findings returned. Automatic RLS event trigger remains enabled; anon/authenticated EXECUTE denied. Performance advisor reports three informational unused indexes on the empty assignment table; kept intentionally for later history/FK queries. Re-evaluate after genuine workload.
6. Migration history: `20261221181929` and `20261221182053`, exact names in this repository.

## Next: Mission 02-B

- Create the login/identity provisioning flow using server-side Supabase Auth, with a private username resolution, input validation, rate limiting, secure session handling and generic errors. No custom password storage; never expose service-role keys.
- Provision owner and two driver test accounts (secure password setup/rotation) and assign them to CAM-01 and CAM-02.
- Test actual HTTP/SDK login, refresh/logout, disabled account behavior, protected endpoints and admin-only mutations. Validate direct Data API privileges using actual authenticated requests.
- Connect web/mobile to authenticated session and assigned truck; retain the public demo as a separate, clearly labeled mode until this is tested.
- Product catalog, purchase cost, stock movements and FIFO accounting remain later missions; no such tables or functionality have been created by 02-A.

No Vercel configuration, APK, real client data, OCR, financial transactions, or production deployment was changed in this mission.
