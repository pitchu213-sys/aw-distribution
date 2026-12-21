# AW Distribution

Monorepo indépendant pour une activité de distribution de boissons en gros : administration web et application Android chauffeur, avec deux camions au démarrage.

**Version 0.1.0 — démonstration et test d’identité (Mission 02-B).** Le tableau de bord et l’application Android utilisent toujours exclusivement des données fictives. La route web séparée `/connexion` vérifie de vrais comptes de test et leurs droits dans la base de développement AW dédiée. Aucune facture fiscale, aucune opération de stock ou financière réelle. Ne pas l’utiliser en production.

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

La validation réelle des connexions web et des sessions reste nécessaire. Les opérations métier, le login final par nom d’utilisateur et les accès Android ne sont pas encore intégrés. Aucun projet Supabase existant non lié ne doit être réutilisé.
