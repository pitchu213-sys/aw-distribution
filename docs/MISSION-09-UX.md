# Mission 09 — Refonte UX/UI AW Distribution

## Organisation

La route authentifiée `/connexion` ouvre l'accueil adapté au rôle. Administration : menu latéral rétractable sur ordinateur, cartes principales et barre de navigation sur mobile. Les huit espaces disposent de leurs propres indicateurs et opérations : Ventes, Achats, Stock, Clients, Flotte, Finances, Rapports, Paramètres. Les achats et les règlements fournisseur sont ensemble. Les lots sont accessibles dans Stock. Les remises et clôtures sont dans Flotte, tandis que les charges et le journal financier sont dans Finances. Le capital et les corrections restent protégés conformément à Mission 08.

L'accueil affiche les quatre indicateurs de la journée (ventes, marge commerciale, charges, marge après frais/ pertes) et les créances clients. La « trésorerie globale » demandée correspond à la caisse centrale disponible (réservations de chèques déduites) + espèces encore comptabilisées dans les camions + valeur du stock au coût d'origine. Les remises déclarées non réceptionnées sont affichées à part; les créances et dettes ne font pas partie de ce total indicatif. Les données non chargées affichent un tiret, pas un zéro fictif. Aucun calcul SQL n'a été modifié. Rapport financier : présentation comparative tabulaire et graphiques côte à côte sur grand écran, cartes sur mobile; les filtres et exports existants restent disponibles.

Le centre de notifications lit les échéances réelles disponibles (factures, chèques, dépenses, documents véhicule), les validations en attente, les réceptions récentes et les ruptures de stock (quantité nulle, aucun seuil arbitraire). Les alertes sont classées par urgence, tâche ou information. Les liens ouvrent les espaces de traitement correspondants. Le statut lu et l'historique observé d'un appareil sont locaux au navigateur et isolés par compte (aucun détail financier sensible conservé dans l'archive); pas de synchronisation multi-appareil sans évolution de la base. Les rappels push existants sont inchangés. L'accueil signale aussi les demandes interrompues mémorisées dans la session.

L'accueil chauffeur présente en priorité le solde du camion, ses ventes et son stock, le bouton Clients & Vente, puis le stock/chargement, les factures, la caisse et le véhicule. Le parcours client → produits → offres/quantités → paiement → aperçu facture → confirmation reste inchangé. Les données financières chauffeur sont lues par le RPC existant et contrôlé par rôle.

## Vérifications

- Tests unitaires `apps/admin-web/tests/workspace-data.test.mjs` : calcul des indicateurs, montants nuls/indisponibles, priorité des échéances, chèques réservés, redirections et unicité des routes.
- `npm run check` inclut les tests partagés (millimes, PDF, XLSX) et ceux de l'interface; compilation TypeScript de tous les workspaces.
- Aucun changement de migration, DB, Auth ou RPC, aucun enregistrement métier modifié.
- Recette visuelle et manipulation réelle de la nouvelle interface à réaliser sur téléphone et ordinateur avec les comptes existants. Le navigateur Chromium de l'environnement local était indisponible; ne pas considérer cette recette comme exécutée.
