# Mission 04 — Stock, FIFO, mouvements et inventaire

## Décisions utilisateur

- Vente et facturation provisoires en packs entiers : prix par pack, quantité en packs, montant = quantité × prix unitaire pack en millimes. La TVA n'est pas calculée pour l'instant à la demande du propriétaire, **sans présumer d'une exonération fiscale**. Validation comptable et format fiscal restent nécessaires avant facturation réelle.
- Le prix de vente pack confirmé est indépendant du coût d'origine de chaque achat. Le champ canonique est `sale_price_per_pack_millimes`. Les anciennes valeurs pack ambiguës et les prix bouteille précédemment confirmés restent intacts, en lecture seule. La fiche produit propose le résultat exact du prix bouteille historique × format d'origine, à vérifier et à confirmer manuellement.
- Les achats gardent l'unité de prix d'origine (pack ou bouteille); aucune moyenne et aucun arrondi forcé.

## Livraison et fonctionnement

- Confirmation d'un achat : le/les lots sont créés et crédités dans le dépôt pendant la même transaction. Le stock initial reprend les lots déjà confirmés une seule fois, sans réécrire leurs coûts, avec verrou de migration pour empêcher une réception manquée.
- Soldes par emplacement et lot, journal append-only. Chaque mouvement déplace une quantité entière de packs, avec allocation FIFO (date de réception, puis numéro de lot). Paramètres d'achat immuables. Le conditionnement d'un SKU déjà reçu ne peut pas changer ; créer une nouvelle référence.
- Chargement autonome et supplémentaire : dépôt → camion du chauffeur. Retour : camion → dépôt. Le stock ne peut pas devenir négatif.
- Transfert camion → camion : réservation logique en transit au départ; réception confirmée par le conducteur destinataire ou administrateur, ou rejet après retour physique au camion d'origine. Les quantités en transit sont exclues du stock disponible sur les deux camions. Historique de la répartition par lot.
- Casse : sortie du stock avec motif obligatoire. Les chauffeurs déclarent la casse de leur camion, l'administrateur peut intervenir dans les emplacements.
- Inventaire par emplacement/produit : quantité théorique/physique, version de journal au comptage, revue admin. Un déficit validé sort selon FIFO; un surplus est signalé à justifier sans inventer un coût ou une origine; comptage périmé refusé. Pas d'ajout automatique d'un surplus.
- Web `/connexion`: onglet Stock pour administrateur et chauffeur affecté. Soldes, mouvements et inventaires FR/AR. Chauffeur voit dépôt et son camion, et les transferts qui le concernent (les codes des autres camions sont disponibles pour sélectionner une destination, pas leurs soldes). Aucun coût d'achat retourné à l'interface chauffeur. L'application Android Expo et l'accueil public restent des démonstrations.
- Les bons A4 et imprimantes restent à la mission 09. Quantité en packs uniquement, pas de capacité véhicule figée à ce stade.

## Architecture et protections

Migration `20261221203020_aw_stock_fifo.sql`, base dédiée AW. Quatre tables publiques RLS avec lecture admin et aucune écriture directe, RPC invoker + commandes privées contrôlant le rôle réel, aucun secret dans le navigateur. Le verrou transactionnel partagé sérialise réceptions, chargements et autres mouvements pour cette petite entreprise. Le journal et les soldes sont mis à jour atomiquement; identifiants de requête stables et répétitions idempotentes. La UI retient la demande non confirmée dans la session pour réessayer exactement la même opération; après fermeture complète de session, vérifier le journal avant de recommencer.

Les numéros de lots et de journal sont techniques; des tests annulés peuvent laisser des trous de séquence sans mouvements ni marchandises. Les listes chargent les 300 mouvements / 200 comptages récents, demandes ouvertes en priorité. FIFO nécessite également un rangement physique conforme aux lots affichés. Les quantités d'origine dans Achats ne sont pas le solde disponible, consulter Stock.

## Vérifications

- `npm run check` : trois typechecks, 5 tests partagés réussis; build Next.js configuré pour test réussi.
- SQL PGlite local : toutes les migrations (6) et tests identité, catalogue, achats, stock réussis; rollback des fixtures.
- Migration Supabase dédiée appliquée, version 20261221203020. Test réel `supabase/tests/stock_fifo.sql` réussi : réception idempotente, FIFO de deux lots de coûts différents, chargement supplémentaire, manque de stock sans écriture partielle, retour, transfert en transit/réception/rejet et répétition, casse, inventaires et écarts (surplus, déficit, révision obsolète), réconciliation journal/solde et permissions.
- État distant après rollback : 0 lots, 0 mouvements, 0 écritures, 0 soldes, 0 comptages, 2 produits et 3 profils conservés; 2 prix bouteille historiques conservés, 0 nouveaux prix pack à confirmer.
- Advisor sécurité : avertissement existant de protection des mots de passe divulgués désactivée (à traiter avant production); deux tables d'audit privées sans politiques volontairement fermées. Aucun changement Auth.
- Navigateur mobile Playwright avec API simulée : chargement, reprise après perte de réponse avec même ID sans doublon, retour, transfert et réception par le seul destinataire, inventaire et approbation admin, RTL, absence d’erreurs ou débordement horizontal : réussi. Parcours HTTP réel non démontré par ce test.
- Tests multi-session simultanés sur PostgreSQL réel et recette sur deux téléphones à effectuer avant exploitation. La sérialisation a été implémentée, les tests SQL ont été séquentiels. Publication Vercel et parcours HTTP réel à vérifier.

## Suite

Le propriétaire teste avec une facture et des produits de test, confirme la réception, charge les deux camions, retourne/transfère des packs, puis valide l'inventaire. Confirmer les nouveaux prix pack. Mission 05 : clients, ventes atomiques, remises, crédit et retours, consommation FIFO stock camion et coûts d'origine. Aucun paiement, vente, dette ou impôt calculé dans cette mission.
