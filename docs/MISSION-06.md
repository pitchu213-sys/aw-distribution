# Mission 06 — Caisse et véhicules

## Parcours

- Chauffeur /connexion : **Caisse** et **Mon véhicule** sur l'accueil. Le jour est implicite (Africa/Tunis), sans ouverture manuelle. Le chauffeur remet l'intégralité du solde théorique; il saisit le comptage réel et justifie un écart. Le solde théorique est réservé immédiatement; seul le montant effectivement reçu et confirmé est crédité au dépôt. Une clôture en attente n'empêche pas la journée suivante. Aucune nouvelle vente du même jour après clôture. Les mouvements de stock et l'inventaire restent indépendants et disponibles dans Stock.
- Dépenses : carburant, réparation, vignette, assurance, visite technique, divers; montant exact en millimes, kilométrage, note, justificatif photo optionnel. Une dépense payée depuis le camion est débitée dès l'enregistrement. Une déclaration de paiement depuis le dépôt par le chauffeur attend la validation administrative avant débit. Une contestation n'efface jamais une dépense déjà payée. Les frais non débités ne sont pas comptés comme payés.
- Admin : **Caisse & véhicules**. Caisse dépôt, apport de caisse documenté (distinct du chiffre d'affaires), soldes par camion, comparaison mensuelle marge commerciale FIFO et marge après frais payés, validations des dépenses et des remises. Les écarts sont journalisés, pas de modification silencieuse des ventes.
- Documents : date de début, expiration, image facultative; renouvellement avec historique, indépendant d'une dépense ou lié à son enregistrement sans double débit.
- Notifications : service worker sans cache de données métier, manifeste PWA, abonnement volontaire par appareil dans Mon véhicule. Les rappels utilisent les paliers 30, 15, 7, 3 jours, puis quotidiennement à partir de l'expiration. Supabase Cron appelle le service AW toutes les heures de 08:00 à 19:00 heure de Tunis; les envois acceptés ne sont pas répétés au même palier. Les notifications n'affichent pas de données de caisse ou de clients. Le compte actif (administrateur ou chauffeur affecté) contrôle la portée. Déconnexion : désabonnement de l'appareil.

## Déploiement développement

- Migrations AW `20261222220251_aw_cash_vehicle.sql` puis `20261222220308_aw_vehicle_push.sql`.
- Edge Function `aw-vehicle-reminders`, Web Push via VAPID, vérifie un jeton serveur dédié (la vérification JWT gateway est désactivée; le jeton aléatoire est vérifié en base avant lecture des tâches ou des clés).
- Configuration uniquement dans Vault du projet AW : `aw_push_public_key`, `aw_push_private_key`, `aw_push_cron_token`, `aw_push_function_url`. Les valeurs ne figurent jamais dans le dépôt. Le job est activé; le premier appel de contrôle a renvoyé HTTP 200 (0 abonnement, 0 envoi). L'envoi réel nécessite une souscription et un document arriver à échéance. Vérifier les autorisations du navigateur, les restrictions Android et l'écran verrouillé sur les téléphones.
- Toutes les écritures financières passent par fonctions validant le rôle, la caisse, les montants et l'identifiant de demande. Le solde commercial utilisé pour un remboursement tient compte des dépenses et remises. Les tables privées n'ont pas d'accès direct utilisateur. Les contrôles RLS informatifs sur ces tables sont intentionnels. La protection Auth contre les mots de passe compromis reste désactivée (configuration existante à traiter avant production).

## Recette

- `npm run check`, `npm run build:web` : TypeScript, 6 tests partagés et build.
- `supabase/tests/finance.sql` : intégrité commerciale héritée, débit, clôture, validation, séparation des rôles et camions, indisponibilité après clôture, dédoublonnage, expiration; fixtures annulées.
- `supabase/tests/push.sql` : sélection des chauffeurs, refus d'accès, hôte autorisé, paliers et dédoublonnage; transaction annulée, aucun envoi réel. Exécuter seulement sur base de développement/QA dédiée.
- Après déploiement Vercel, tester /connexion avec les comptes réels de test. Une clôture verrouille réellement les ventes du jour de ce camion : pour la recette, n'effectuer la clôture qu'en fin de session, choisir un camion de test et vérifier le montant avant confirmation.
- Aucun document fiscal réel ni déploiement Android/billing validé. Les comptes et la base restent de développement.
