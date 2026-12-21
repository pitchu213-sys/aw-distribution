# Mission 03-A — Catalogue produits et fournisseurs

Périmètre : AW Distribution uniquement, base dédiée de développement. Le propriétaire a confirmé les trois connexions web de test (administrateur, deux chauffeurs). Aucun changement des projets Hatchery.

## Livraison

- Produits : code unique, marque, désignation, catégorie, volume en ml, bouteilles/carton, cartons/palette facultatifs, prix indicatif de vente par pack initialement facultatif en millimes entiers (corrigé : par bouteille, voir ci-dessous).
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

## Correction après validation utilisateur : prix à la bouteille

- Vente par packs entiers exclusivement. Quantité facturée = packs × bouteilles/pack. Prix unitaire de facture = prix par bouteille. Le montant se calcule exactement en millimes entiers; aucun prix du pack indépendant.
- Migration `20261221192226_aw_bottle_unit_pricing.sql` appliquée sur AW dédié. Ancienne colonne conservée en lecture seule; aucune conversion automatique, y compris pour un ancien montant non divisible exactement. Les anciennes valeurs ne sont pas utilisables pour la vente. Un produit existait : toutes ses valeurs d’origine et ses deux écritures d’audit sont intactes, nouveau prix à confirmer dans la fiche.
- Le formulaire réel affiche le prix par bouteille et le prix calculé du pack. La démo web et Android utilisent également la règle bouteille/pack; les prix de démonstration synthétiques ont été adaptés.
- Tests partagés (5), typechecks, build web, SQL local et SQL distant réussis. L’accès reste réservé à l’administrateur; l’écriture de l’ancien champ a été refusée par le test. Aucune donnée commerciale injectée, aucun changement de compte. Recette HTTP réelle et déploiement à confirmer.
- Préparer achats et lots ensuite; ne pas transformer ou arrondir un coût d’achat fournisseur pour le faire correspondre au tarif de vente.
- Navigateur mobile avec réponses API simulées : saisie à 0,700 DT/bouteille, pack calculé à 4,200 DT, modification, affichage liste, ancien prix à confirmer sans pré-remplissage puis confirmation manuelle (ancien montant conservé), régression rôles/connexion/RTL : réussi.

**Décision révisée en Mission 04 :** prix de vente au pack et quantités facturées en packs (voir [Mission 04](MISSION-04.md)); les deux anciens champs restent en lecture seule.
