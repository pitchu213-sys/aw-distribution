# Supabase — AW Distribution

**Dedicated development database only.** Never point this repository, migration, test, seed or environment at any Hatchery or other unrelated project.

Mission 02-A applied these versioned migrations to the newly created AW Distribution project, after checking that it was healthy and empty:

1. `20261221181929_aw_identity_foundation.sql`: authorization profiles, fleet, driver assignments, locations, RLS, explicit grants and the two generic trucks/central depot.
2. `20261221182053_aw_harden_foundation.sql`: remove unnecessary execution grants from the automatic-RLS event-trigger function if present, and add a composite foreign-key index.

3. `20261221190305_aw_catalogue_foundation.sql`: products, suppliers, integer-millime indicative selling prices, admin-only column grants/RLS, optimistic version and private catalogue audit. No purchase, stock or financial transactions.

4. `20261221192226_aw_bottle_unit_pricing.sql`: canonical selling price per bottle, former pack input retained read-only (not converted or used in sales), unchanged RLS and audit.

5. `20261221193631_aw_purchase_lots.sql`: manual purchase drafts, exact cost snapshots, atomic confirmation and lots, admin-only private commands and audit; no stock balance or financial movements.

6. `20261221203020_aw_stock_fifo.sql`: confirmed sale price per pack, immutable lot cost, purchase receipt stock trigger, existing lot backfill, serialized FIFO stock movement commands and safe per-role stock snapshot, transit and inventory.

7. `20261222174917_aw_commercial_sales.sql`: trois tarifs, clients, ventes atomiques, stock FIFO, retours par lot, annulations et encaissements alloués aux factures; registre de demandes idempotent.

The live migration history and filenames match. The real project identifier and secrets are deliberately not committed. Do not reapply these scripts to an already migrated project or reset a remote database.

## Verification

`tests/identity_rls.sql` runs the SQL access matrix inside a transaction that rolls back all synthetic Auth users and records. Execute it only as the database owner in an isolated AW development or QA database after migrations. It does not test real Supabase Auth login, session refresh, API exposure or mobile clients. See [Mission 02-A](../docs/MISSION-02A.md) for the tested results and pending work.

As of Mission 02-B, three manually created test Auth accounts have been provisioned with one administrator and two distinct driver assignments. The separate web identity-test route uses these accounts; the dashboard and Android sales/stock demos are still fictitious. Actual identifiers and passwords are not committed. Keep the Data API enabled, automatic access grants disabled, RLS enabled and `aw_private` out of exposed schemas. Do not put service-role/secret keys in public environment variables or Git.

Mission 03-A: `tests/catalogue_rls.sql` validates catalogue permissions, constraints, versions and audit in a rollback-only transaction. Both local and dedicated remote SQL tests passed. No products, suppliers or audit fixtures remained after verification. The private audit table deliberately has RLS enabled without a public access policy. Real catalogue HTTP operations still require acceptance testing. See [Mission 03-A](../docs/MISSION-03A.md).

Catalogue correction: a previously entered product was preserved with identical original row fields, its new bottle price remains unset until the administrator confirms it. New clients write only `sale_price_bottle_millimes`; legacy clients cannot write the old price. Refresh the web app after deployment.

Mission 03-B: run `tests/purchase_lots.sql` in the dedicated development/QA database as owner. Tests roll back rows, but internal non-fiscal lot sequence values may be consumed. Both local and dedicated remote SQL verification passed. See [Mission 03-B](../docs/MISSION-03B.md).

Mission 04: `tests/stock_fifo.sql` was executed locally and on the dedicated AW database with rollback. No test rows remained. Earlier catalogue/purchase regression tests now use the confirmed pack sale price field. The old price fields are read-only. Stock is real in the development database; do not use customer data before production acceptance. See [Mission 04](../docs/MISSION-04.md).

Mission 05: `tests/commercial.sql` runs in a rollback-only transaction. Test only the dedicated AW database. See [Mission 05](../docs/MISSION-05.md).

Mission 05-B : migration `20261222184738_aw_driver_experience.sql` (photos sous RLS, agrégats chauffeur du jour, snapshot original de facture), tests `tests/driver_ui.sql` avec rollback. Aucun changement des commandes de vente/stock.
