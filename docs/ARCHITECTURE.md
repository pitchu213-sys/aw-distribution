# Architecture technique — AW Distribution

Version 0.1 — cadrage de développement, 21/12/2026. Mono-entreprise. Distribution de boissons en gros, démarrage avec un dépôt et deux camions, nombre de camions extensible. Aucune donnée réelle dans les exemples ni dans le code. Le matériel et les règles fiscales sont à confirmer avant mise en production.

## 1. Architecture et environnement

- Un monorepo TypeScript / npm workspaces. Interface web Next.js (App Router), API côté serveur, application chauffeur Expo / React Native Android (APK signé). Supabase Auth, PostgreSQL et stockage privé ; hébergement web/API sur Vercel après validation.
- Projet dédié exclusivement à AW Distribution, indépendant de tous les autres projets. Une seule base de développement initiale contenant des données fictives. Avant de charger des données client, créer une séparation test/production, fixer les accès et valider la procédure de restauration. Ne jamais réinitialiser une base contenant des données réelles.
- GitHub, Supabase, Vercel gérés par le développeur (accord de propriété, export et coûts à formaliser). API OCR/IA au nom du client ; clés serveur uniquement. Ne pas publier d'informations d'identification du client dans le dépôt.
- Online avec cache local clairement daté et brouillons. Une vente n'est officielle qu'après confirmation serveur. Aucun solde ne peut être modifié hors ligne. En cas d'absence de réponse, consulter le statut du même identifiant de demande avant toute tentative. Le modèle offline-first complet est hors périmètre initial.
- Bilingue français/arabe, RTL. Interface chauffeur mobile simplifiée ; gestionnaire web responsive. Identité AW Distribution : marine et turquoise, documents A4. Le logo définitif est un actif client séparé à intégrer avec son accord.
- APK distribué à deux téléphones, notification d'une version disponible et lien authentifié ; mise à jour manuelle par consentement, même signature, rollback planifié. Vérifier les règles Android de distribution commerciale en vigueur.

## 2. Données et responsabilité

Schéma conceptuel uniquement (pas de migration en mission 01). UUID internes, clés étrangères et contraintes, noms de champs cohérents, dates UTC avec présentation Africa/Tunis. Quantités physiques et facturées en packs entiers; conversion bouteille/palette selon le format figé. Montants monétaires comptabilisés en millimes entiers ; précision intermédiaire décimale exacte/rationnelle pour prix par unité, conversion et TVA, stratégie d'arrondi déterministe validée avec le comptable. Jamais d'arrondi flottant non maîtrisé sur une ligne de facture ou un journal. Les produits peuvent évoluer, mais les paramètres utilisés par une transaction sont figés dans ses lignes.

| Domaine | Entités prévues |
|---|---|
| Identité | profiles, roles, permissions, trucks, driver_assignments, locations |
| Référentiels | products, units/conversions, prices, price_rules, customers, suppliers |
| Achats | purchase_invoices, purchase_lines, purchase_receipts, purchase_lots, supplier_payments, supplier_returns |
| Stock | stock_lot_balances, stock_movements, transfers, transfer_lines, inventories, inventory_counts, damages |
| Vente | sales, sale_lines, lot_allocations, customer_payments, payment_allocations, customer_returns, corrections, invoice_documents |
| Finance | financial_accounts, financial_transactions/entries, expenses, cash_closures, cash_handovers |
| Support | audit_events, idempotency_requests, alerts, document_sequences, stored_documents, app_versions |

Le schéma définitif doit être approuvé et testé avant d'être appliqué. Aucune table financière ne peut être modifiée directement par un client mobile ou une UI.

## 3. Authentification et autorisations

- Le propriétaire gère les accès (nom d'utilisateur + mot de passe), distinct de l'identité du camion. Les conducteurs sont affectés à leur camion et l'affectation conserve l'historique. Supabase Auth effectue l'authentification et la vérification des mots de passe ; un nom d'utilisateur d'interface nécessite une résolution côté serveur vers une identité Auth privée associée (email/téléphone). Ne pas inventer un système de mots de passe ou exposer la table de correspondance. Définir récupération, limitation des tentatives, messages d'erreur non révélateurs et révocation des sessions/contrôle du statut actif lors d'opérations sensibles.
- Propriétaire : achats, coûts, prix, finances, stocks, clients, utilisateurs, approbation inventaires et clôtures. Chauffeur : opérations de son camion, client commun, recouvrement, nouveau client, chargement autonome, retour, demande de transfert, dépenses, déclaration de clôture, inventaire. Coûts d'achat et marges exclus des réponses chauffeur.
- Vérifier session et droits côté API et transaction, pas seulement l'interface. Grants minimaux et RLS sur toutes les tables exposées, ressources fiscales et fichiers privés. RLS testée pour admin, chauffeur 01, chauffeur 02, anonyme, compte désactivé. Ne jamais exposer clé secrète/service_role, ni prendre les rôles depuis des métadonnées modifiables par l'utilisateur. Les vues et fonctions privilégiées requièrent revue explicite des permissions et de l'identité appelante.

## 4. Moteur de stock (mission prioritaire à tester)

Stock hybride : journal append-only et solde matérialisé par lot et emplacement, mis à jour dans la même transaction PostgreSQL. Quantité non négative, mouvements idempotents. Achat et réception validés : lot distinct avec coût d'origine, prix et référence fournisseur; suivi des frais d'achat lorsque validés. FIFO automatique par ancienneté déterministe par emplacement, coût d'origine conservé lors des transferts et ventes; pas de moyenne ni dernier prix. Le rangement physique doit respecter FIFO. Achats, chargements, stock et ventes gérés en packs complets; palette comme conversion auxiliaire. Les quantités de vente doivent être des packs entiers positifs. Conserver les conversions par produit et les figer par transaction.

Chargement autonome, supplémentaire possible en cours de journée ; déduit dépôt et crédite camion atomiquement. Retour dépôt total ou partiel ; le reste reste en camion. Transfert camion à camion : envoi -> en transit -> réception confirmée; stock en transit non vendable, conservation du lot. Rejet/annulation par mouvement inverse documenté. Inventaire physique dépôt/camion, écart et approbation admin avant régularisation. Casse simple au départ, avec traçabilité et coût.

Concurrence : verrouiller les lignes concernées dans un ordre déterministe, choisir FIFO dans la transaction et refuser le stock insuffisant ; tester la vente simultanée, les transferts et le rejeu d'une requête.

## 5. Vente, tarifs et crédits

Décision révisée avant Mission 04 : prix de vente unitaire par pack en millimes entiers, quantité facturée = packs vendus, montant de ligne = quantité × prix par pack. TVA provisoirement non calculée dans le prototype, sans conclusion sur l'exonération réelle; validation comptable préalable. Le coût d'achat d'origine (pack ou bouteille) reste indépendant. Tarification flexible selon produit, paliers de quantité, tarif client, seuil minimal et permission de remise par chauffeur. Définir et valider la priorité en cas de conflit. Le serveur calcule et fige prix, quantité, taxes, coût alloué et montant. Les chauffeurs partagent le fichier clients, peuvent créer un nouveau client et vendre au comptant ou à crédit; rechercher les doublons. Client peut avoir zone/camion habituel et plafond de crédit configurable (libre, avertissement, blocage). Le contrôle concurrent du plafond est serveur et transactionnel.

Paiement espèces uniquement dans v1; vente totalement payée, partiellement payée ou à crédit. Chaque vente crée une facture, dette éventuelle, mouvements stock FIFO et encaissement éventuel dans une transaction unique. Les versements sont liés aux dettes d'origine et ne sont pas du nouveau chiffre d'affaires. Règle d'affectation des paiements sur plusieurs factures à valider. Les deux camions peuvent recouvrer le même client, dans les limites d'autorisation et sans écriture concurrente incohérente.

Retour client lié à la vente d'origine, quantité plafonnée à celle vendue nette des retours. Retour vendable reprend le coût d'origine du lot; produit endommagé isolé. Correction prix d'origine, avoir/remboursement/crédit selon règle approuvée. Correction et annulation par mouvements inverses et nouvelle transaction, jamais suppression. Avant clôture : chauffeur sur ses opérations, après clôture : seulement administrateur avec trace et traitement des périodes validées.

## 6. Finance

Journal financier + soldes matérialisés, évènements immuables, références source, horodatage, responsable et motif. Comptes distincts clients, fournisseurs, caisse dépôt, caisse par camion et dépenses; comptabilité opérationnelle et non déclaration fiscale complète. Les transferts entre caisses ne sont pas des revenus. Encaissements, dépenses et remboursement affectent le compte approprié. Dépenses admin/chauffeur, reçu facultatif, source des fonds et catégorie. Clôture journalière : montant attendu, déclaré, reçu, écarts, approbation propriétaire, verrouillage des opérations chauffeur. Réconciliation automatisée journal ↔ soldes et stock.
 
## 7. Documents et OCR

- Facture A4 (pas Bon de livraison), modèle professionnel AW, PDF partagé ou imprimé. Numéro attribué côté serveur selon règles fiscales confirmées et dernière séquence réelle; pas de numéro fiscal en mode démo. Mention des montants en lettres. Ne pas valider ni publier une facture officielle avant confirmation TVA/HT/TTC (l'absence de calcul dans le prototype ne constitue pas une validation fiscale), autres taxes, mentions, règles de séquence et de correction par le comptable.
- Bon de sortie A4 pour chargement dépôt -> camion y compris chargement supplémentaire (mouvement de transfert technique) : numéro, date, destination, chauffeur, véhicule, produits, quantité et unité. Documents de transfert entre camions, retour et recouvrement liés aux opérations.
- A4 uniquement. ZJA403 Bluetooth est une candidate non validée. Tester VRAI PDF, impression depuis Android, SDK disponible, lisibilité, consommables et coût; conserver mécanisme de partage/impression système en secours. Pas de support thermique 80 mm dans v1.
- Achat fournisseur : saisie manuelle ou photo/PDF OCR + API IA, réponse structurée, mise en correspondance avec référentiels, champs incertains signalés, revue humaine obligatoire des quantités, prix, unités, taxes, totaux et réception réelle. Contrôle doublons fournisseur + référence ; justificatif original conservé en bucket privé. Confirmation seule crée purchase/lot et écritures, avec idempotence. Factures réelles, fournisseur IA, politique de confidentialité et plafond de consommation à valider; aucune clé ni document dans le repo.

## 8. Statistiques et sécurité opérationnelle

Analyses : ventes par période, produit, camion, client; marge d'origine (hors ambiguïtés fiscales), prix historiques, stock faible, rotation, âge et retard créances, rendement des camions après dépenses. Alertes internes, aucun push v1. Export Excel ; sauvegardes quotidiennes, fichiers et base inclus, restauration testée dans une base isolée, procédure opérationnelle/plan révisé avant production. Données d'ouverture manuelles (stocks par lot/coût, clients/dettes, fournisseurs/dettes, caisses); estimations clairement identifiées. Aucun chiffre de démo ne doit apparaître comme résultat réel.

## 9. En attente de validation

- Régime et taux de TVA/timbres éventuels, facturation réglementaire, HT/TTC, coût fiscal et arrondis; règles de paiement/remboursement, ordre des tarifs et numéros de départ réels.
- Factures fournisseurs réelles anonymisées pour tests OCR, prestataire IA et budget.
- Appareil imprimante Android et SDK, téléphones de validation, inscription de distribution commerciale et conservation de la clé de signature.
- Choix du plan d'hébergement compatible avec usage commercial et sauvegardes; coût et accord de traitement/restitution de données, relecture du comptable.

## Références techniques (à revalider lors de l'implémentation)

- https://docs.expo.dev/guides/monorepos/
- https://docs.expo.dev/build-reference/apk/
- https://nextjs.org/docs/app/getting-started/route-handlers
- https://supabase.com/docs/guides/auth/passwords
- https://supabase.com/docs/guides/database/postgres/row-level-security
- https://supabase.com/changelog

## 10. Décisions Mission 05 (22/12/2026)

Les chauffeurs choisissent librement Normal, Offre 1 ou Offre 2, en packs entiers; seul l’admin fixe les tarifs. Les clients sont communs, créables par admin/chauffeur. Afficher le solde global sans plafond bloquant. Les règlements d’anciennes dettes sont alloués par ordre des ventes non soldées; caisse = emplacement ayant réellement reçu l’argent. Vente passage = dépôt, caisse dépôt. Retour exact sur lot de la vente d’origine, marchandise abîmée sortie séparément; remboursement explicite si le compte de vente devient créditeur. Le retour physique vise l’emplacement vendeur; remboursement par la caisse du compte qui l’enregistre. Le chauffeur annule sa vente seule si aucun retour ou règlement ultérieur lié, sinon admin; l’admin annule le restant avec récupération physique et rembourse le montant net. Aucune suppression d’historique. Les chiffres sont des écritures commerciales de test, pas des documents fiscaux. Pas de TVA calculée tant que le comptable n’a pas validé les règles.
