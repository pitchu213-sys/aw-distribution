# Mission 08 — Gestion financière unifiée

Le projet AW Distribution reste indépendant. Le parcours /connexion de l'administrateur dispose de trois espaces : Tableau de bord, Dépenses et Paramètres.

## Règles de gestion

- Caisse globale : banque et espèces du dépôt dans un seul solde; les espèces camion restent dans le camion jusqu'à la remise validée. Solde disponible = solde comptabilisé moins les chèques en attente. Les achats à crédit restent possibles; les paiements ne doivent pas dépasser le disponible.
- Le capital de départ est un apport réel supplémentaire au solde déjà enregistré, pas une réinitialisation des mouvements existants. Il n'est pas inventé ni prérempli. Les apports futurs et prélèvements personnels sont tracés et requièrent le mot de passe du compte administrateur. Un prélèvement personnel n'est pas une charge.
- Une correction financière protégée conserve l'opération initiale et crée une contre-écriture avec motif. Périmètre : capital, dépenses centrales, règlements de ces dépenses, règlements fournisseur, dépenses véhicules déjà enregistrées. Les annulations commerciales et retours de ventes antérieurs gardent leur propre procédure.
- Frais ponctuels ou mensuels, catégories administrables, chauffeur/camion facultatifs, dépenses payées ou à régler, justificatif facultatif. La rémunération est saisissable à tout moment; aucun salaire fixe imposé. Les chauffeurs conservent les catégories véhicules existantes.
- Les chèques réservent la trésorerie dès leur émission; validation débitée une seule fois, rejet libère la réservation. Rappels échéances et chèques par notifications de l'administrateur; génération mensuelle des charges récurrentes par tâche planifiée.
- Dashboard : position actuelle (caisse, stock à coût de lot, créances, dettes) et marge/résultat de gestion filtrés par période et emplacement, PDF et XLSX. Les charges sont comptées à leur date, payées ou non. Le résultat n'est pas un bilan comptable/fiscal certifié; timbres et ajustements d'achat non ventilés dans la marge. Les anciennes factures non régularisées ne créent pas de dette supposée.

## Sécurité et données

Migrations appliquées exclusivement au projet Supabase AW : `20261223191222_aw_global_finance.sql` et `20261223191231_aw_global_reminders.sql`. Les écritures sont transactionnelles et idempotentes, les tables financières privées et les RPC réservées au rôle approprié. La route `/api/global-command` exige une authentification Supabase fraîche par mot de passe, sur le même compte administrateur; la session de confirmation est utilisable une fois. Aucun mot de passe stocké, ni clé service-role nécessaire. L'ancien apport de caisse non protégé est désactivé. Les fonctions de rappels existantes ont été étendues, sans autre projet modifié.

## Validation

- `npm run check` et build web avec variables de test : réussis; tests export XLSX et lecture indépendante du classeur avec openpyxl.
- Tests SQL dédiés : `supabase/tests/global_finance.sql` et `supabase/tests/supplier_finance.sql` (transactions annulées). Contrôles session récente, idempotence, solde, chèques, corrections, récurrences, rôles et données de rapport. Les fixtures ne persistent pas.
- Fonction de rappels AW déployée, tests de sélection/ack sans envoi réel de notification.
- À vérifier avec l'utilisateur : véritable confirmation par mot de passe, affichage mobile, PDF physique, réception de notification après activation sur téléphone, recette simultanée des deux camions et sauvegarde/restauration avant utilisation commerciale. Validation fiscale avec le comptable à part.
