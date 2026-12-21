# AW Distribution

Monorepo indépendant pour une activité de distribution de boissons en gros : administration web et application Android chauffeur, avec deux camions au démarrage.

**Version 0.1.0 — démonstration, identité et catalogue (Mission 03-B).** Le tableau de bord et l’application Android utilisent toujours exclusivement des données fictives. La route web séparée `/connexion` vérifie de vrais comptes de test et leurs droits dans la base de développement AW dédiée. L’administrateur peut gérer les fiches produits et fournisseurs dans cette route; ces fiches sont enregistrées dans Supabase. La quantité de vente est en packs complets; le prix et la quantité facturée sont par bouteille. Le prix du pack est calculé, et les prix antérieurs doivent être confirmés. Achats manuels de test : brouillon fournisseur puis validation créant les lots et conservant leur coût exact. Aucun stock disponible, paiement, dette ou facture fiscale créé. Ne pas l’utiliser en production.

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

Les trois connexions web de test ont été confirmées par le propriétaire. La recette HTTP réelle du catalogue et des achats, le stock, les ventes, le login final par nom d’utilisateur et les accès Android restent à valider ou à intégrer. Voir `docs/MISSION-03A.md` et `docs/MISSION-03B.md`. Aucun projet Supabase existant non lié ne doit être réutilisé.
