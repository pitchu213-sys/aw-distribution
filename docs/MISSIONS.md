# Plan de développement et critères d'acceptation

Une mission à la fois. Ne pas passer à une mission suivante sans preuve des tests pertinents. Toute modification de données réelles ou déploiement en production nécessite une validation dédiée. Utiliser exclusivement le dépôt AW Distribution.

| Mission | Livraison | Critère essentiel |
|---|---|---|
| 01 | Monorepo, web, application Android, partagé, écrans fictifs FR/AR, documentation et API health | Typecheck, tests partagés, build web, export bundle Android. Pas d'écriture distante |
| 02 | Supabase dédié, migrations, Auth, rôles, comptes et camions | Tests positifs/négatifs par rôle et matrice d'accès; aucune lecture de coût par chauffeur |
| 03 | Produits, unités, fournisseurs, achats manuels et brouillon OCR | Lot et coût exact après validation, doublon refusé |
| 04 | Stock hybride et FIFO, chargement/retour/transfert/journal/inventaire | Tests quantité/lot/coût, invariants, concurrence, idempotence |
| 05 | Clients, ventes, remises, crédits et retours | Transaction atomique, dette affichée sans plafond, correction originale conservée |
| 06 | Journal financier, caisse, dépenses, recouvrements, clôtures | Réconciliation et clôture, contrôle des accès, remboursement |
| 07 | Chauffeur - intégration réelle : parcours, brouillons locaux et reprise | Android réel, connectivité, aucune duplication, états brouillon/confirmé |
| 08 | Administration et rapports | Calculs vérifiés contre un jeu de données connu, accès, filtres |
| 09 | Documents A4, scan, imprimante, mises à jour APK | Échantillons OCR, validation fiscale, imprimante et téléphone physiques |
| 10 | Sauvegarde, export, recette terrain, livraison | Restore testé, simulation de journées complètes avec deux camions, aucune donnée fictive en production |

## État Mission 02-A

Base d’identité et RLS appliquées et vérifiées sur le projet de développement dédié. Voir [le rapport 02-A](MISSION-02A.md). Mission 02-B : comptes de test et page web d’identité créés. Voir [le rapport 02-B](MISSION-02B.md). Les trois connexions de test ont été confirmées par le propriétaire. Login final par nom d’utilisateur et Android restent ouverts.

## État Mission 03-A

Catalogue produits/fournisseurs avec écritures réelles réservées à l’administrateur, contraintes, audit privé et tests RLS locaux et distants réussis. Interface FR/AR testée avec un serveur simulé; recette HTTP réelle du catalogue à faire. Voir [Mission 03-A](MISSION-03A.md). Correction confirmée : vente en packs complets, facture en bouteilles avec prix par bouteille; ancien champ prix/pack conservé en lecture seule. Mission 03-B : achats manuels, brouillon puis validation atomique avec lots et coût d’achat original par lot; aucune moyenne ni dernier prix. Scan/OCR à traiter ensuite.

## État Mission 03-B

Achats manuels en brouillon, validation atomique, lots individuels au coût original, protections et tests SQL distants réussis. Voir [Mission 03-B](MISSION-03B.md). Suite : recette navigateur réelle, stock/FIFO (Mission 04) et OCR ultérieur.

## État Mission 04

Stock FIFO, réception achat, chargements, retours, transferts en transit, casse et comptages avec revue; prix de vente au pack (décision révisée), TVA non calculée provisoirement, à confirmer avec le comptable. Voir [Mission 04](MISSION-04.md). Tests SQL locaux/distants et build réussis; recette HTTP réelle et concurrence multi-session encore à vérifier.

## Mission 02 : instructions pour Codex

Lire ARCHITECTURE.md, vérifier le répertoire et la branche, exécuter les tests de mission 01. Préparer la base Supabase exclusivement AW Distribution (projet confirmé par l'utilisateur, jamais un projet existant non lié). Exiger une validation distincte avant toute utilisation d'une base réelle.

Livrables : schéma initial des profils, affectations, camions, emplacements et autorisations, migrations versionnées, modèle de login username via Supabase Auth sans système de mots de passe artisanal, contrôles serveur et RLS/Grants testés. Aucun moteur financier ou FIFO complet dans cette mission. Séparer identité du conducteur et camion, permettre désactivation et vérifier session/compte actif pour les opérations. Pour les comptes démo : utiliser uniquement des identifiants de test, secrets fournis par environnement local, pas de mot de passe dans Git. Ajouter validation des variables, vérifier et documenter les permissions de table et de stockage. Ne pas publier de clé, ne pas exécuter de reset distant.

Tests : accès admin, chauffeur 01 et 02 dans leurs périmètres, anonyme refusé, compte désactivé refusé, aucun coût ou accès à caisse d'un autre chauffeur. Rapporter commandes, résultats bruts pertinents, branche/commit, modifications, limites et étapes restantes. Ne pas annoncer un test non exécuté.

## État Mission 05

Vente passage et ventes camion, trois tarifs, création client depuis les comptes autorisés, paiements et retours par lot, annulations tracées. Tests SQL dédiés réussis; validation HTTP sur téléphone, concurrence multi-session et facturation A4 à faire. Voir [Mission 05](MISSION-05.md). Mission 06 : dépenses, remise de caisse, clôture des journées et réconciliation.

## État Mission 05-B
Refonte chauffeur : accueil sécurisé, cartes clients, vente guidée, photos réelles, paiement indépendant, aperçu facture de test A4 et réouverture historique. Voir [Mission 05-B](MISSION-05B.md). Recette sur téléphone et imprimante indispensable avant usage réel.

## État Mission 07
Réception avec règlement atomique, comptes fournisseurs, suivi chèques et échéances, justificatifs, Bon de réception PDF et lecture photo optionnelle. Voir [Mission 07](MISSION-07.md). OCR réel à activer avec les identifiants du client; recette mobile et imprimante à effectuer.

## État Mission 08
Caisse globale, capital et corrections protégées, dépenses centrales et récurrentes, réservations chèques, tableau de bord et rapports de gestion PDF/XLSX. Voir [Mission 08](MISSION-08.md). Les tests SQL et build sont réussis; confirmation Auth sur téléphone, notifications physiques et recette finale restent à effectuer.

## Mission 09 — Refonte UX/UI (avant recette terrain et documents)
Organisation hiérarchique et responsive des espaces administrateur et chauffeur, nouvelle synthèse quotidienne et centre de notifications. [Documentation](MISSION-09-UX.md). Aucune migration ni règle métier modifiée. La validation physique des documents et de l'imprimante, les notifications push réelles et la recette finale restent nécessaires.
