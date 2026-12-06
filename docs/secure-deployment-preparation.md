# Préparation du déploiement sécurisé — aucune autorisation de production

Un projet Supabase indépendant par client. Aucun tenant_id ajouté. Aucun projet en ligne créé et aucune commande distante exécutée.

## Ordre et dépendances SQL

L’ordre exact des **18** sources est dans `supabase/release/manifest.json` ; chaque source est identifiée par SHA256. `ordered-review.sql` conserve toutes les gardes originales et ajoute un refus inconditionnel. Il s’agit d’un dossier de revue, pas d’un installateur de production.

1. Sources d’autorisation et FK `profiles.custom_role_id` RESTRICT.
2. Résolveur effectif et adaptateur Sites.
3. Références Sites, RLS Sites, RPC et affectations professionnelles.
4. Planning, données RH, faits minimaux et remplacements.
5. Import atomique, puis synchronisation des absences.
6. Persistance et droits périscolaires.
7. Contrôles transversaux, colonnes/besoins/historique RH, transaction des besoins.
8. Storage : fichiers privés, permissions `documents.*` et périmètre RH principal.

Les sources des étapes 8–18 dépendent notamment de la base `agentis_sql_test`, de marqueurs de revue et de propriétaires locaux. **Leur portage vers le projet réel reste nécessaire : ne pas simplement retirer les gardes.** Les deux migrations bloquantes historiques restent inchangées et interdisent toute exécution globale irréfléchie. Ne pas appliquer les fixtures ni les scripts `local-bootstrap` à un projet existant.

Avant un portage : vérifier schéma/contraintes/types/defaults, propriétaires et appartenance des opérateurs, ACL de tables/colonnes/séquences/fonctions, toutes les politiques cumulées, triggers et fonctions SECURITY DEFINER. Toute divergence avec les métadonnées approuvées impose un arrêt. Confirmer les versions exactes Auth/Storage du projet cible : les essais locaux ne prouvent pas leur identité avec les services managés.

## Sauvegarde complète et restauration

Un dump SQL seul n’inclut pas les octets Storage. Une sauvegarde complète comprend :

- archive PostgreSQL custom de toutes les données nécessaires, dont Auth, public, private et métadonnées Storage ; rôles/attributs/appartenances/ACL sauvegardés séparément ;
- tous les objets des buckets, chemins, tailles, empreintes SHA256 et paramètres des buckets ;
- versions/digests des moteurs, manifeste des sources SQL et de l’application ; configuration et secrets conservés dans un coffre distinct, jamais dans Git ;
- une restauration indépendante, avec comparaison schéma/propriétaires/RLS/fonctions/triggers/contraintes, données et séquences, puis connexion Auth et téléchargement réel d’un document restauré.

Préparer une fenêtre de maintenance. Le bandeau applicatif seul ne bloque pas les accès directs PostgREST, RPC ou Storage. Suspendre les entrées et tâches productrices, laisser finir les requêtes et vérifier le gel avant la copie cohérente base + objets. Si le fournisseur ne permet pas ce gel, exiger une stratégie versionnée/PITR et un protocole de réconciliation démontré ; ne pas déclarer une copie à chaud cohérente sans preuve.

Commandes de référence pour l’opérateur **après autorisation**, avec des services PostgreSQL configurés dans un fichier libpq protégé hors dépôt et sans secret en ligne de commande :

```sh
pg_dump 'service=agentis_backup_source' --format=custom --file=database.dump
pg_dumpall --database='service=agentis_backup_source' --roles-only --file=roles.sql
sha256sum database.dump roles.sql
pg_restore --list database.dump
```

Ces commandes sont à exécuter uniquement avec les droits de lecture complets vérifiés. `roles.sql` est sensible. Chiffrer les archives, limiter leurs permissions et conserver la clé hors des archives. L’export des objets dépend du backend réel (Storage/S3) ; il ne doit pas être remplacé par la seule copie de `storage.objects`.

Restauration dans une destination **neuve et explicitement identifiée**, sans écraser l’origine : rôles approuvés, base vide, `pg_restore --exit-on-error --single-transaction`, objets puis services compatibles. Sur Supabase managé, ne pas rejouer aveuglément les rôles système et schémas gérés : droits et méthode de restauration fournisseur à confirmer. Tester les comptes et les refus d’accès avant ouverture.

Le test local `--release-validation` restaure dans un second conteneur sans réseau, ports ni montage du dépôt ; données et identités exclusivement fictives. Il n’autorise aucune de ces commandes à distance.

## Retour arrière

Avant intervention : archiver l’ancienne application, configuration, ACL/politiques/fonctions, schéma et données/objets cohérents, et enregistrer les versions.

- Erreur dans une transaction SQL : arrêt sur première erreur et ROLLBACK ; aucune poursuite partielle.
- Erreur après validation d’un lot : maintenir les écritures bloquées. Revenir à une application compatible et restaurer la sauvegarde **en destination indépendante** ; vérifier Auth, données, objets, RLS et périmètres avant bascule.
- Si de nouvelles écritures ont déjà été acceptées, un simple retour au dump perdrait ces opérations : arrêt et réconciliation, aucun écrasement automatique.
- Ne jamais rétablir automatiquement les anciennes politiques anonymes, les buckets publics ou les permissions personnalisées héritées. Le retour arrière privilégie le maintien de la maintenance à une réouverture non sûre.
- Les liens signés déjà émis peuvent rester utilisables jusqu’à expiration ; les caches et anciennes URL publiques ne sont pas révoqués par un changement RLS seul. Prévoir purge/versionnement et rotation évaluée.

## Nouveau client indépendant

1. Après autorisation distincte, l’opérateur crée le projet client, choisit région, versions et plan de sauvegarde adaptés. Aucun clonage des données/Auth d’un autre client.
2. Configurer Auth, domaines de redirection stricts, expéditeur e-mail vérifié et rétention. Aucun wildcard arbitraire ni URL d’un autre client.
3. Installer un baseline **public/private sans données métier ni fixtures**, avec schémas Auth/Storage natifs du fournisseur. Le bootstrap de test n’est pas ce baseline de production.
4. Exécuter le précontrôle d’identité du projet et de compatibilité, puis les correctifs portés dans l’ordre du manifeste. Arrêt sur toute divergence. Ne pas lancer toutes les migrations existantes.
5. Créer des buckets privés `documents-rh`, `agent-documents` si reprise historique, et `agentis-backups` accessible à l’administration serveur seulement. Vérifier les permissions et tester les accès directs anonymes, pas seulement l’interface.
6. Provisionner le premier super_admin via Auth et associer exactement son UUID au profil standard actif ; aucun profil d’un autre projet. Vérifier un second accès de secours avant ouverture.
7. Recompiler l’application pour chaque instance : les variables publiques Next.js sont intégrées au build. Configurer les secrets dans le gestionnaire d’environnement de l’instance : URL et clé publique du bon projet ; clés privilégiées uniquement côté serveur, jamais `NEXT_PUBLIC_*`. Configuration distincte par client, aucun changement des fichiers .env existants pendant cette préparation.
8. Publier les documents légaux approuvés via les opérations administratives autorisées avant l’ouverture des parcours soumis à acceptation ; ne pas contourner la garde légale. Tester invitation, connexion, SSR, permissions/périmètres, données légales réelles, agents, planning, import, absences, documents, historique et sauvegarde/restauration. Ne pas désactiver les CGU pour passer ces essais.
9. Autorisation explicite finale avant DNS, déploiement, bascule ou accès client.

## Invitations et documents

L’essai utilise GoTrue réel et la page réelle de choix du mot de passe. Le transport Resend est capturé sur une API locale compatible et produit un fichier MIME fictif : cela **ne valide pas** la délivrabilité, la réputation du domaine ou la configuration Resend réelle. Ces vérifications restent indispensables avant ouverture.

Le moteur officiel Storage est testé avec JWT utilisateurs et fichiers fictifs. Les anciens chemins sont conservés ; leur téléchargement passe désormais par une URL signée, pas une URL publique. Un lien signé est un secret porteur temporaire : ne pas le journaliser. La privatisation des buckets doit être coordonnée avec cette application compatible. Toute politique inconnue sur d’autres usages de Storage impose une revue avant remplacement.

## Désactivation des agents et historique

Le CASCADE confirmé de `agent_historique.agent_id` reste intact. Une suppression définitive peut donc supprimer l’historique associé. Favoriser l’étude d’un statut inactif/archivage, sans inventer ici la règle de clôture des contrats, affectations futures, comptes et remplacements. Toute mise en œuvre doit refuser les nouvelles affectations, préserver l’historique et définir le traitement des engagements existants. Aucune nouvelle règle de désactivation n’est activée dans cette mission.

## État de décision

Les tests locaux ne suffisent pas à autoriser la production. Le portage des gardes, le baseline nouveau client, la compatibilité des services managés, le gel cohérent et la restauration fournisseur, la délivrabilité des invitations et la conservation de l’historique restent des points de passage explicites. NO GO production tant que ces préconditions ne sont pas levées et l’autorisation donnée.

La passerelle locale reproduit le routage Auth/Storage et le CORS du proxy ; elle n’est pas le proxy managé. Les liens Auth exigent la route `/auth/v1/verify` et une liste de redirections strictes vers `/auth/set-password`. L’essai de sauvegarde du backend fichier conserve dans un manifeste séparé, via le module natif du moteur, aussi les attributs étendus `user.*` (type MIME, cache, ETag), modes et propriétaires : comparer uniquement les octets du fichier est insuffisant.

Le fichier `supabase/release/new-client-schema.review.sql` est un export de structure public/private sans lignes métier. Sa garde impose une base locale vierge dédiée et PostgreSQL 17.6. Il ne remplace pas un installateur approuvé pour Supabase managé. L’essai nouveau client utilise une clé de signature distincte et vérifie le refus d’un jeton de l’instance source.

Deux erreurs ESLint de `DocumentsTab.tsx` (effet de chargement et sélection d’icône) et l’avertissement `_redirectTo` préexistaient aux corrections de cette préparation ; ils restent hors chantier comme demandé. TypeScript et les tests sont évalués séparément.

Précondition constatée sur une base vierge : le propriétaire technique des tables publiques doit disposer de `REFERENCES(id)` sur `auth.users` pour créer les clés étrangères, avec accès au schéma Auth. Ce besoin ne justifie aucun droit de lecture des comptes aux utilisateurs ordinaires. Le fournisseur doit confirmer les droits de son opérateur ; ne pas recopier les attributions du bootstrap local.

## Résultat de la préparation locale — 29 novembre 2026

257 tests applicatifs réussis ; 738 assertions SQL avec ROLLBACK vérifié. Les 213 cas HTTP et 35 tests services/SDK ont réussi lors de la passe initiale de cette mission ; ils ne sont pas présentés comme relancés lors de la dernière passe ciblée. Les 38 cas Auth/SSR/navigateur de la passe complète réussissent. Son échec d’installation vierge (droit technique REFERENCES sur auth.users manquant) a été corrigé dans le montage local, puis les quatre cas de préparation ont tous réussi, dont l’installation vierge et la restauration. Cela couvre 39 cas Auth/SSR/navigateur distincts, sans compter deux fois les trois cas communs.

Restauration sur cluster indépendant : schéma, propriétaires, ACL/RLS, données et séquences identiques ; fichiers, propriétaires, modes et attributs étendus identiques ; connexion Auth et téléchargement Storage réels réussis. Installation vierge : tables métier initialement vides, premier propriétaire authentifié, permissions exactes et rejet du jeton de l’instance source sous une clé distincte. Compilation de production et TypeScript réussis. Ressources Docker dédiées retirées ; aucun déploiement ni accès distant.

Les 18 candidats sont ordonnés et vérifiés localement, mais ne sont pas encore des correctifs activables sur la cible de production. NO GO production : portage/revue des gardes, compatibilité des services managés, protocole fournisseur de sauvegarde/restauration et délivrabilité réelle restent à valider.

## Ajout au périmètre applicatif global — service et contact du compte (4 décembre 2026)

Les deux corrections locales validées sont incluses dans le futur déploiement global sécurisé, sans publication isolée supplémentaire :

- `app/dashboard/mon-espace/page.tsx` utilise `loadPersonalAgent` dans `lib/services/AgentDisplayData.ts` pour résoudre `agents.service_id → services.nom`. Absence de rattachement, référence non visible et erreur de lecture sont distinguées ; le texte historique `agents.service` ne fait plus référence pour cet affichage.
- `app/dashboard/agents/[id]/AgentProfile.tsx` intègre `AccountContactEmail.tsx` avec le libellé « Email de contact du compte ». Seul `profiles.contact_email` est lu avec le client de session, après vérification de l’identité, du profil actif et de la visibilité du dossier. Les emails RH restent inchangés, sans repli vers `profiles.email` ou `login_identifier`. L’adresse Auth technique n’est jamais utilisée comme contact.
- Inclure également `tests/agent-display-data.test.cjs` dans la revue et les validations du lot global. Résultats déjà acquis : 11 nouveaux tests simulés, 46 tests ciblés au total réussis ; TypeScript, ESLint ciblé et compilation production réussis. Aucun test relancé lors de cet ajout documentaire. Les fixtures existantes/nouvellement invitées ne constituent pas une vérification du compte réel 113.

### Blocage RLS toujours ouvert : lecture RH de contact_email

**Les 18 correctifs SQL ne débloquent pas cette lecture pour les autres comptes.** L’étape 1 (`supabase/manual/authorization-sources-v1.sql`, lignes 70–75) et sa version managée (`supabase/release/managed/01-authorization-sources-v1.sql`, lignes 106–111) accordent SELECT à authenticated mais conservent explicitement la seule politique SELECT existante de profiles. D’après les métadonnées déjà confirmées, celle-ci est limitée à `auth.uid() = id`. Le GRANT ne donne donc pas accès aux profils d’autrui. Un admin_rh ou responsable_rh ne peut pas déduire de son rôle ni de sa visibilité sur agents un droit SELECT sur profiles dans son périmètre. Lire son propre profil demeure distinct de lire le compte d’un autre agent.

L’examen ciblé des 18 sources ne trouve ni politique élargissant ce SELECT, ni fonction de lecture ciblée de contact_email pour un dossier tiers. Le résolveur effectif de l’étape 2 identifie exclusivement l’utilisateur courant via auth.uid() et restitue ses permissions/périmètres ; il n’est pas une API de consultation du contact d’un autre utilisateur. Les protections de l’étape 14 sur agent_coordonnees ne synchronisent pas profiles.contact_email et ne changent pas la politique de profiles.

Conséquence après application des 18 correctifs en l’état : le nouveau champ RH peut afficher « Aucun compte visible : lecture non confirmée », même si le compte et son contact existent. Ce message n’assimile pas une ligne masquée à un email vide. La correction du service est indépendante et reste soumise à la lecture autorisée de services.

**Prérequis à résoudre avant de déclarer cette fonctionnalité RH complète :** valider le droit de consulter le seul contact d’un compte lié à un agent, par rôle et périmètre principal ; définir notamment le cas des rôles personnalisés, des profils inactifs et de plusieurs comptes liés au même agent. Puis préparer, après autorisation distincte, une lecture minimale contrôlant conjointement permissions et périmètre, sans rendre lisibles les autres champs d’autorisation de profiles et sans ajouter de contournement service_role. Ne pas modifier la politique propre existante pour masquer le blocage. Prévoir les refus hors périmètre et la confidentialité, puis un essai isolé de cette lecture ciblée.

Aucune permission, fonction, migration ou garde SQL n’est modifiée par cette documentation. Les 18 sources, leurs versions managées, les invitations Brevo, le reset, les CGU, la supervision et les deux corrections applicatives restent conservés. Aucun déploiement global n’est autorisé par cet ajout.

## Lot final local — 6 décembre 2026

Le dossier [supabase/release/final](../supabase/release/final/README.md) réalise la nouvelle stratégie de bascule et de reprise. Ses copies 01–17 conservent les contrôles antérieurs et remplacent uniquement la condition de restauration par un choix explicite enregistré : restauration réellement vérifiée, ou reprise ciblée sur données de test avec acceptation de perte et export des définitions. Aucun résultat fictif n'atteste une restauration réelle. Les candidats managés et les sources historiques restent inchangés ; leurs anciennes conditions ne doivent pas être supprimées manuellement.

L'étape 18 est séparée : helper postgres soumis aux empreintes natives, ACL internes conservées sous responsabilité de la plateforme, revue des rôles de connexion/chemins SQL et quatre politiques RLS via Dashboard, puis vérification exacte et reçu final attestant la stratégie RLS (pas une révocation). Le lot contient maintenance, gel du Data API public y compris service_role, confinement, réparation uniquement vers les versions sûres scellées, reprise vérifiée et réouverture sans anon. Les producteurs Auth/Storage privilégiés demandent toujours un arrêt opérationnel officiel : ce gel SQL ne prétend pas suspendre les services managés.

L'archive applicative `releases/global-secure-application/application.tar.gz` inclut les deux corrections d'affichage, les autres travaux locaux et les protections déjà validées, sans .env ni SQL/fixtures. Les limitations de lecture de profiles.contact_email ne sont pas contournées. Les tests nouveaux sont consignés dans `supabase/release/final/validation.json` ; ils ne remplacent pas les résultats métier précédents ni une preuve d'habilitation de l'opérateur Storage en production. Aucun script du lot ne constitue une autorisation d'intervention distante.

## Architecture Storage supportée — révision du 6 décembre 2026

La condition d'ACL propriétaire est retirée du parcours actif du lot final. Le nouveau parcours officiel repose sur trois buckets privés, RLS objects/buckets, quatre politiques authenticated et le contrôle des chemins SQL/rôles de connexion. Les droits CRUD natifs résiduels sont conservés et recensés ; des privilèges hors RLS, un rôle ordinaire LOGIN/élevé ou un chemin indirect non maîtrisé imposent l'arrêt. Le registre et le reçu 18 indiquent explicitement `platform_managed_rls` et `native_acls_modified=false`. Voir [l'analyse ciblée et les limites](storage-supported-rls.md) et [les instructions Dashboard](../supabase/release/final/storage/DASHBOARD.md). Les assertions anciennes concernant la nécessité de révoquer les ACL natifs ne s'appliquent plus à ce parcours ; les candidats historiques restent conservés.
