# Mission 03-B — Achats et lots d'origine

Périmètre : projet AW Distribution de développement uniquement. Saisie manuelle de factures fournisseurs et lots d'achat. Le prix de vente catalogue par bouteille est distinct du coût d'achat.

## Fonctionnement

1. Administration > Achats. Sélectionner un fournisseur actif, numéro de facture, dates de facture et de réception.
2. Ajouter une ou plusieurs lignes : produit actif, nombre entier de packs reçus, coût original par pack **ou** par bouteille tel que saisi sur la facture (DT, trois décimales maximum). Quantité de bouteilles et montant calculés exactement. L'unité de vente reste le pack complet, facturé à la bouteille.
3. Enregistrer le brouillon, vérifier les montants, modifier si besoin. L'annulation conserve l'historique. Une référence normalisée est unique par fournisseur pour une facture non annulée.
4. Ouvrir puis valider après réception effective de tous les articles. Une seule transaction crée un lot distinct par ligne et fige l'achat. La liste « Lots d'achat » affiche quantité initiale, prix d'origine et montant total, fournisseur et facture. Deux achats d'un même produit à des prix différents restent distincts.
5. Aucun calcul de TVA, remise, frais, paiement, dette, stock disponible ou FIFO n'est effectué ici. Une facture contenant des remises/taxes non résolues doit être rapprochée avant utilisation réelle. OCR, documents de vente et gestion de stock viendront ultérieurement.

La quantité est limitée à 100 000 packs par ligne, 100 lignes par facture; la liste charge 200 factures, 300 lots, 1 000 références. Dates au plus tard aujourd'hui (Africa/Tunis). Sélection d'articles du catalogue; un changement de conditionnement ou une fiche désactivée bloque la validation jusqu'à revue.

## Architecture et contrôle

- Migration `20261221193631_aw_purchase_lots.sql` : factures/états et dates, lignes calculées en millimes, lots reliés à une ligne immuable et audit privé (snapshot par version).
- Le lot référence directement la ligne source : quantité, format, coût unitaire, unité du coût et montant originaux. Une valeur par pack non divisible en millimes par bouteille n'est ni moyennée, ni arrondie, ni remplacée par un tarif catalogue. Les futurs mouvements doivent respecter ce coût et les conversions figées.
- Droits minimum : tables publiques en RLS admin actif, SELECT seulement, pas d'écriture directe. Deux RPC exposées SECURITY INVOKER appellent des commandes internes protégées par identité et rôle, search_path fixe; transactions avec verrou de facture, version et contraintes. Les confirmations répétées de la même version ne créent pas de double lot; les brouillons invalides échouent en entier. Les numéros techniques de lots ne sont pas des numéros fiscaux et peuvent avoir des trous (séquences PostgreSQL, y compris tests). Aucune suppression de facture confirmée.
- Pas de secret ni données personnelles réelles dans le dépôt. Audit privé sans accès API.

## Vérification

- Typecheck trois workspaces, 5 tests partagés, build Next.js configuré de test : réussis.
- Migrations locales et tests SQL identité, catalogue, achats avec PGlite : réussis.
- Migration sur Supabase AW dédiée : appliquée. Test distant `supabase/tests/purchase_lots.sql` réussi : création/modification de brouillon, rollback de ligne invalide, doublon fournisseur/référence, refus version obsolète et édition confirmée, lot par ligne, confirmation idempotente, prix par pack 3,200 et par bouteille 0,575 conservés, annulation, changement de conditionnement, refus coûts aux chauffeurs/compte désactivé/anon, audit. Les fixtures ont été annulées; après test : 0 factures, 0 lignes, 0 lots, 0 événements achat; 3 profils et les références existantes conservés.
- Supabase advisors : deux tables d'audit privées sans politique volontairement (aucun accès API), avertissement Auth existant sur la protection des mots de passe divulgués désactivée; index inutilisés sur peu de données à conserver. Ne pas mettre en production avant revue.
- Recette HTTP sur le déploiement réel à effectuer par le propriétaire. Ajouter un fournisseur de test et utiliser un produit de test. Ne pas saisir de factures client réelles.

## Suite

Mission 04 : intégrer les lots confirmés au stock central via un mouvement initial idempotent et atomique; distinguer les quantités d'origine du stock disponible. FIFO par emplacement, conserver le coût exact et tester chargements/retours et concurrence avant les ventes. OCR, rapprochement fiscal et facture officielle sont encore hors périmètre.
- Test navigateur mobile Playwright avec API simulée : création et modification du brouillon, confirmation explicite, deux achats (3,200 DT par pack puis 0,575 DT par bouteille), deux lots et montants exacts, affichage RTL, accès chauffeur masqué et aucune erreur/debordement : réussi. Ce test ne remplace pas la recette HTTP Supabase/Vercel réelle.

**Mission 04 :** la validation crédite désormais le stock central automatiquement; le tarif de vente est révisé au pack, les coûts d’achat originaux restent inchangés. Voir [Mission 04](MISSION-04.md).
