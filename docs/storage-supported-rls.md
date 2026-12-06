# Storage Agentis — frontière RLS officiellement supportée

## Sources et portée de la consultation

- Guide officiel : https://supabase.com/docs/guides/storage/security/access-control . Consulté le 6 décembre 2026 depuis sa source officielle GitHub : https://github.com/supabase/supabase/blob/master/apps/docs/content/guides/storage/security/access-control.mdx . Le guide indique que Storage s’appuie sur RLS, refuse les uploads sans politique et que la clé de service contourne entièrement RLS.
- Article KB indiqué par l’utilisateur : https://supabase.com/kb/troubleshooting/revoking-privileges-on-storage-pg_cron-vault-and-extension-objects-has-no-effect-916576 . L’accès direct a été refusé par le proxy (403), y compris lors d’une tentative hors sandbox. Son contenu n’est pas présenté comme directement consulté. La conclusion relative aux ACL internes provient du constat fourni par l’utilisateur et des ACL/grantors présents dans les métadonnées locales.

Aucun accès à un projet Supabase, donnée métier réelle ou secret n’a eu lieu. Seule la documentation publique a été demandée.

## Décision technique

Les grants natifs CRUD à anon/authenticated sont compatibles avec une frontière RLS : un GRANT ne fournit pas à lui seul une ligne autorisée. Le lot final ne tente plus de les révoquer ou de s’attribuer le rôle supabase_storage_admin. `18-acl-owner.sql` est retiré de l’ordre actif et reste uniquement un arrêt explicite pour les anciennes références. Les anciens candidats `managed/` restent historiques et inchangés.

La frontière exige ensemble : trois buckets privés ; propriétaire natif inchangé ; RLS activée sur objects ET buckets ; aucune politique utilisateur sur buckets ; exactement quatre politiques objects ciblant authenticated, contrôlant permissions et périmètre et excluant les backups ; rôle anon sans politique ni EXECUTE du helper ; aucun LOGIN, BYPASSRLS, SUPERUSER, CREATEROLE/CREATEDB/REPLICATION ou héritage pour les rôles ordinaires ; pas de privilèges non couverts par RLS (TRUNCATE/TRIGGER/REFERENCES/MAINTAIN), ni GRANT OPTION ordinaire. Des droits natifs CRUD résiduels sont recensés, pas supprimés ni présentés comme révoqués.

## Chemins SQL indirects : examen ciblé

Les définitions public/private déjà exportées dans les métadonnées locales ne contiennent pas de référence Storage ni de SQL dynamique (`EXECUTE`/`set_config`) dans le périmètre relevé. Les fonctions ajoutées/remplacées par les étapes 01–17 sont celles déjà revues ; leurs versions scellées sont réutilisées, sans nouvel audit général ni répétition des suites métier.

Le contrôle réel est toutefois conditionné au catalogue cible après étape 17 : les fichiers locaux ne prouvent pas l’absence d’une autre RPC ou d’un rôle ajouté en production. `18-review-indirect.sql` fournit un résultat JSON sans données personnelles, comptes Auth, mots de passe ou corps de fonctions : rôles pouvant se connecter et appartenances, ACL/grantors, colonnes, vues dépendant de Storage, signatures/empreintes des routines public/private/graphql_public/storage et dépendances de fonctions connues du catalogue.

Les routines sont classées par accès potentiel anon/authenticated, SECURITY DEFINER, langage, configuration, référence Storage, SQL dynamique, modification de session ou SQL externe. Les fonctions scellées sont reconnues par leur définition effective, pas seulement par leur nom. Le contrôle refuse une vue Storage lisible par un rôle ordinaire ou une routine public/private/graphql_public non scellée et exécutable qui donne une voie de SQL dynamique/session/externe ou une lecture Storage privilégiée. Il détecte aussi une modification de catalogue après la revue.

**Limite explicite :** pg_depend et une recherche textuelle ne donnent pas un graphe d’appels exhaustif pour PL/pgSQL, SQL construit, extensions et code C. Les valeurs de configuration autres que search_path ne sont pas affichées : seule leur empreinte est exposée. Les signatures/empreintes et dépendances doivent donc être revues explicitement par l’opérateur avec les sources déjà disponibles, et les routines suspectes faire l’objet d’une lecture ciblée de leur définition dans le contexte protégé de l’opérateur. L’approbation n’est jamais remplie automatiquement. Une fonction inconnue/suspecte entraîne un arrêt et une correction distincte, pas une nouvelle permission ou une exception de convenance.

## Rôles SQL pouvant se connecter

La RLS fondée sur auth.uid() suppose que l’utilisateur final ne peut pas ouvrir une session SQL et choisir lui-même request.jwt.claims. anon et authenticated doivent rester NOLOGIN et sans appartenance. Les schémas réellement exposés par le Data API doivent être relevés dans le Dashboard : ce lot supporte uniquement public et le schéma GraphQL standard graphql_public. Exposer storage/private/auth comme schéma RPC générique est refusé. Les réglages pgrst.db_schemas visibles en base sont inventoriés ; un réglage externe au catalogue ne peut être confirmé par ce SQL seul et exige une attestation opérateur explicite.

Les logins de la plateforme (authenticator, administrateurs, services Auth/Storage, pooler, etc.) sont des identités de confiance, pas des comptes utilisateurs Agentis. Leurs noms réels, attributs et appartenances doivent être relevés ; aucun nom manquant n’est inventé ou automatiquement accepté. L’opérateur fournit la liste explicite des logins de confiance, sans espaces après les virgules. Un nouveau login ou changement de routine/ACL après approbation invalide la revue.

Les relevés locaux confirment l’absence d’héritage et de privilèges super/BYPASS pour les rôles ordinaires, mais ne contiennent pas leur attribut LOGIN ni un inventaire complet des logins actuels. Ces faits restent à vérifier par les scripts ciblés sur la cible lors d’une autorisation ultérieure. Le lot refuse un état contraire ; il ne transforme pas cette inconnue en validation de production.

## Risque résiduel accepté ou bloquant

- La compromission d’une clé service_role, d’un administrateur ou d’un rôle natif de confiance permet de contourner RLS. Ils ne doivent jamais être fournis au navigateur ou à un utilisateur final. Les anciens déploiements et producteurs privilégiés doivent être effectivement arrêtés pendant la bascule.
- Les ACL internes restent capables d’autoriser des opérations SQL si un accès SQL indirect non revu est introduit. Une nouvelle RPC, un rôle de connexion, une vue ou des privilèges non-RLS doivent invalider l’approbation. Le lot ne prétend pas révoquer les ACL internes.
- Les URL signées déjà émises peuvent rester utilisables jusqu’à expiration. Le passage en privé ne supprime pas des copies déjà téléchargées ou mises en cache. Ne pas rétablir un bucket public pour faire fonctionner un ancien lien.
- Les opérations natives Storage de confiance peuvent continuer avec une clé de service même sous gel SQL public. Leur arrêt opérationnel reste indispensable.

Le reçu final 18 est accompagné du registre privé `agentis_storage_rls_review` : stratégie platform_managed_rls, empreinte du catalogue revu, logins explicitement approuvés, empreinte des quatre politiques finales et native_acls_modified=false. Ce n’est pas un reçu de révocation d’ACL. La réouverture exige aussi ce registre et refuse une dérive des politiques/du catalogue.
