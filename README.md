# AW Distribution

Monorepo indépendant pour une activité de distribution de boissons en gros : administration web et application Android chauffeur, avec deux camions au démarrage.

**Version 0.1.0 — démonstration, achats, stock et ventes (Mission 05).** Le tableau de bord et l’application Android utilisent toujours exclusivement des données fictives. La route web séparée `/connexion` vérifie de vrais comptes de test et leurs droits dans la base de développement AW dédiée. L’administrateur peut gérer les fiches produits et fournisseurs dans cette route; ces fiches sont enregistrées dans Supabase. La vente est désormais prévue au prix par pack, quantité facturée en packs; les anciens prix sont conservés en lecture seule et les prix pack doivent être confirmés. Pas de calcul fiscal provisoirement. Achats manuels de test : confirmation créant les lots, conservant leur coût exact et créditant le dépôt. Stock par emplacement, chargement, retour, transfert en transit, casse, inventaire, FIFO et journal accessibles sur /connexion selon le rôle. Ventes, clients, trois tarifs, encaissements, crédit, retours par lot et annulation sont intégrés à /connexion dans la base de développement. Caisse commerciale par emplacement (encaissements/remboursements, sans clôture). Aucun document fiscal officiel; ne pas calculer la TVA sans décision comptable. Ne pas l’utiliser en production.

## Démarrage local

Node.js 24 recommandé (voir `.nvmrc`), npm workspaces.

```bash
npm ci
npm run check
npm run dev:web
```

Ouvrir http://localhost:3000 pour la démo fictive. Le point de contrôle `/api/health` décrit cette démo et ne certifie pas la disponibilité de Supabase.

Pour tester les accès réels sur le web, copier `apps/admin-web/.env.local.example` vers `apps/admin-web/.env.local`, renseigner uniquement l’URL du projet AW dédié et sa clé **publishable** moderne. Redémarrer/build le web, ouvrir `/connexion` et utiliser le compte de test provisionné. Ne jamais fournir une clé secret/service-role au navigateur. Voir `docs/MISSION-02B.md`.

Pour l'application chauffeur :

```bash
npm run dev:mobile
```

Suivre les instructions Expo pour un terminal Android compatible. La compilation Android native, les appareils physiques, le Bluetooth et les builds APK commerciaux restent à valider. Ne pas placer les clés API dans le code ou le fichier de configuration public.

## Structure

- `apps/admin-web` : Next.js / TypeScript, accueil et vues de consultation FR/AR.
- `apps/chauffeur-mobile` : Expo / React Native, accueil chauffeur, stock, clients et brouillon de vente simulé.
- `packages/shared` : types, données synthétiques, formatage des millimes, conversion d'unités et tests.
- `supabase` : migrations appliquées à la base de développement dédiée et tests RLS.
- `docs/ARCHITECTURE.md` : décisions et règles à préserver.
- `docs/MISSIONS.md` : étapes et critères de validation.

Les trois connexions web de test ont été confirmées par le propriétaire. La recette HTTP réelle et simultanée des flux, le login final par nom d’utilisateur et les accès Android restent à valider ou à intégrer. Voir `docs/MISSION-03A.md`, `docs/MISSION-03B.md` `docs/MISSION-04.md` et `docs/MISSION-05.md`. Aucun projet Supabase existant non lié ne doit être réutilisé.

Mission 05-B : espace chauffeur web entièrement distinct, tableau de bord, navigation clients, vente par photos du stock de son camion, paiement séparé, aperçu et PDF A4 de test. Ajouter les photos réelles dans Produits → Modifier. Voir `docs/MISSION-05B.md`; facturation fiscale et imprimante Bluetooth non validées.

Mission 06 : **Caisse & véhicules** dans /connexion : dépenses par camion, remise intégrale du solde et confirmation responsable, documents et rappels push, comparaison mensuelle de la marge après frais. Voir `docs/MISSION-06.md`. Notifications sur téléphone à activer et tester par appareil.

### Mission 07 — Achats et comptes fournisseurs
Voir [documentation](docs/MISSION-07.md) : réception, lots, paiements fournisseurs, chèques, échéances, bons PDF et analyse optionnelle des photos de facture.

### Mission 08 — Gestion financière
Dans /connexion : **Tableau de bord**, **Dépenses**, **Paramètres**. Caisse globale unifiée, capital et corrections par confirmation du mot de passe administrateur, chèques réservés, charges et échéances, rapports PDF/XLSX. Voir [documentation](docs/MISSION-08.md). Capital de départ à saisir uniquement si les fonds ne sont pas déjà comptabilisés. Les chiffres de gestion ne constituent pas un bilan fiscal certifié. Les essais physiques restent nécessaires.

### Mission 09 — Refonte UX/UI
Nouvel accueil adaptatif, huit espaces administrateur, navigation mobile et menu ordinateur rétractable, synthèse financière du jour, centre d'alertes et nouvelle page chauffeur. Voir [documentation](docs/MISSION-09-UX.md). Les règles financières et parcours de vente sont préservés; lecture des alertes et archive observée locales à chaque navigateur.
