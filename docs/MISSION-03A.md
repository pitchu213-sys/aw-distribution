# Mission 03-A — Catalogue produits et fournisseurs

Périmètre : AW Distribution uniquement, base dédiée de développement. Le propriétaire a confirmé les trois connexions web de test (administrateur, deux chauffeurs). Aucun changement des projets Hatchery.

## Livraison

- Produits : code unique, marque, désignation, catégorie, volume en ml, bouteilles/carton, cartons/palette facultatifs, prix indicatif de vente par pack facultatif en millimes entiers.
- Fournisseurs : code unique, nom, téléphone/adresse facultatifs.
- Page `/connexion` : onglets produits et fournisseurs pour l’administrateur, recherche, création, modification, archivage et restauration; FR/AR. Modification conditionnée à la version pour éviter l’écrasement silencieux.
- RLS et privilèges explicites : administrateur actif seulement, colonnes d’écriture limitées, suppression interdite. Audit privé de la modification avec acteur et anciennes/nouvelles valeurs. Chauffeurs, anonymes et comptes désactivés exclus du catalogue à cette étape.
- Aucun coût d’achat, lot, stock, achat, vente, facture fiscale ou mouvement financier créé. Le prix indicatif de vente n’est jamais un coût d’achat.

## Vérification

| Contrôle | Résultat |
|---|---|
| Migrations locales PostgreSQL (PGlite), tests identité et catalogue avec rollback | Réussi |
| Migration 20261221190305 sur Supabase AW dédié | Appliquée |
| Test SQL distant `supabase/tests/catalogue_rls.sql` | Réussi : accès admin, prix exact, contraintes, version périmée, audit, refus autres rôles, rollback |
| État après test distant | 0 produits, 0 fournisseurs, 0 audit catalogue; 3 profils, 2 affectations conservés |
| `npm run check` | Typecheck des trois workspaces, 4 tests partagés réussis |
| Build Next.js avec configuration de test | Réussi |
| Navigateur mobile Playwright, backend simulé | Création produit/fournisseur, prix 3,200 → 3,500, archivage, onglets masqués aux chauffeurs; connexion, erreurs, session, déconnexion, RTL et absence de débordement vérifiés |
| Recette HTTP réelle du catalogue et déploiement Vercel | À confirmer |

Le test SQL utilise des fixtures synthétiques annulées dans une transaction. Il ne prouve pas à lui seul le parcours HTTP réel; le navigateur utilise des réponses simulées. Aucun secret, identifiant personnel ni clé API enregistré dans Git.

Conseiller Supabase : RLS sans politique sur l’audit privé intentionnel (pas d’accès API); protection contre les mots de passe divulgués désactivée, à examiner avant production. Trois index d’affectation signalés inutilisés sur une petite base de développement; conservés. Aucun réglage Auth modifié.

## Recette propriétaire

Ouvrir le déploiement de test, se connecter à `/connexion` en administrateur; créer un produit et un fournisseur de test, vérifier après actualisation, modifier et archiver. Vérifier que les comptes chauffeur n’affichent pas ces onglets. Ne pas saisir de données réelles.

## Suite

Mission 03-B : achat manuel en brouillon puis validation atomique et attribution de lots au coût d’achat original exact (jamais une moyenne ni le dernier prix). Le scan OCR sera une aide à la saisie avec validation humaine. FIFO, stock, ventes, documents et fiscalité restent à traiter selon le plan.
