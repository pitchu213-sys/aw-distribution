# AW Distribution

Monorepo indépendant pour une activité de distribution de boissons en gros : administration web et application Android chauffeur, avec deux camions au démarrage.

**Mission 01 — fondations / version 0.1.0.** Les écrans utilisent exclusivement des données fictives. Aucun compte réel, aucune base distante, aucune facture fiscale et aucune mutation réelle ne sont activés. Ne pas l'utiliser en production.

## Démarrage local

Node.js 24 recommandé (voir `.nvmrc`), npm workspaces.

```bash
npm ci
npm run check
npm run dev:web
```

Ouvrir http://localhost:3000. Le point de contrôle `/api/health` indique explicitement que la base est non connectée.

Pour l'application chauffeur :

```bash
npm run dev:mobile
```

Suivre les instructions Expo pour un terminal Android compatible. La compilation Android native, les appareils physiques, le Bluetooth et les builds APK commerciaux restent à valider. Ne pas placer les clés API dans le code ou le fichier de configuration public.

## Structure

- `apps/admin-web` : Next.js / TypeScript, accueil et vues de consultation FR/AR.
- `apps/chauffeur-mobile` : Expo / React Native, accueil chauffeur, stock, clients et brouillon de vente simulé.
- `packages/shared` : types, données synthétiques, formatage des millimes, conversion d'unités et tests.
- `supabase` : dossier réservé aux migrations et tests de politiques d'accès.
- `docs/ARCHITECTURE.md` : décisions et règles à préserver.
- `docs/MISSIONS.md` : étapes et critères de validation.

La prochaine mission porte sur la base de données, les utilisateurs et la sécurité. Aucun projet Supabase existant ne doit être réutilisé.
