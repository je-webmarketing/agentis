# Étape 18 — Storage Supabase managé, contrôle par RLS

Les ACL internes de Storage restent gérées par la plateforme. Le lot ne demande plus leur révocation : droits CRUD natifs résiduels et autorisations de lignes sont distincts. Aucun SET ROLE, changement de propriétaire, auto-attribution de privilège ou désactivation de protection native n'est proposé. L'ancien `18-acl-owner.sql` est un arrêt explicite ; ne pas le lancer dans le nouveau parcours.

## 1. Avant 01–17 : privatisation et gel

Après autorisation de production : confirmer le projet, exporter les définitions via 00-capture et comparer les 17 anciennes politiques à l'inventaire exact `$storage_expected$` du candidat managé 18. Toute politique inconnue = arrêt.

Dashboard → Storage → Configuration : désactiver Public et vérifier l'état privé de `documents-rh`, `agent-documents`, `agentis-backups`. Ne supprimer aucun objet ni bucket.

Dashboard → Storage → Policies : retirer les 17 politiques excessives inventoriées de `storage.objects`. Conserver RLS activée. N'en créer aucune immédiatement : sans politique utilisateur, le défaut est le refus malgré les grants CRUD natifs. Vérifier que buckets possède aussi RLS et aucune politique permettant à un utilisateur ordinaire de lire/modifier ses réglages. Ne modifier aucun trigger, helper ou ACL natif.

Arrêter les producteurs applicatifs et privilégiés comme décrit au README, exécuter le gel public, puis 01–17 dans l'ordre. La clé de service contourne RLS : une maintenance visuelle seule ne constitue pas ce gel.

## 2. Helper et revue de la frontière SQL

Exécuter `18a-helper.sql` comme postgres revu, avec les paramètres communs et le hash de source 18. Les 17 reçus, l'inventaire initial, les buckets privés et les empreintes des neuf protections natives restent obligatoires. Le helper est propriétaire postgres, search_path sécurisé, sans EXECUTE PUBLIC/anon. Tant que le lot est gelé ou confiné, il retourne false.

Cette transaction prépare aussi les fonctions privées de contrôle et le registre `agentis_storage_rls_review`. Elles sont inaccessibles aux utilisateurs ordinaires et n'écrivent pas dans Storage.

Exécuter `18-review-indirect.sql` : une ligne JSON de métadonnées, aucun compte Auth ni mot de passe. Revoir explicitement :

- anon/authenticated NOLOGIN, sans héritage, super/BYPASS ni capacité de création/élévation ;
- chaque rôle LOGIN, ses appartenances et sa nature de service/opérateur de confiance, jamais un compte Agentis ;
- les schémas réellement exposés par le Data API : public et éventuellement graphql_public standard uniquement ; ne pas exposer storage, private ou auth comme RPC générique. Les valeurs hors base doivent être confirmées dans le Dashboard, pas déduites d’un réglage SQL absent ;
- grants/grantors résiduels : CRUD sans grant option ordinaire toléré ; TRUNCATE/TRIGGER/REFERENCES/MAINTAIN ordinaires refusés car non protégés par RLS ;
- vues dépendant de Storage et fonctions/RPC public/private/graphql_public/storage : dépendances, définitions déjà scellées, SQL dynamique, modification de session, appels privilégiés ou externes. Les indicateurs/catalogues ne prouvent pas à eux seuls un graphe complet : consulter les définitions suspectes dans le contexte protégé de l'opérateur et arrêter sur un chemin non maîtrisé.

Après ces vérifications, renseigner dans le fichier opérateur :

- `release_storage_rls_reviewed=approved` ;
- `release_storage_indirect_paths_reviewed=approved` ;
- `release_storage_login_roles_reviewed=approved` ;
- `release_storage_api_schemas_reviewed=approved` et `release_storage_exposed_api_schemas` avec la liste effectivement observée ;
- `release_storage_inventory_sha256` avec le hash réellement obtenu ;
- `release_storage_trusted_login_roles` avec les noms réellement revus, séparés par des virgules sans espaces.

Exécuter `18-approve-rls-review.sql`. La liste n'est pas préremplie et aucune approbation n'est automatique. Un login manquant, une routine suspecte, un privilège hors RLS ou un mauvais hash bloque l'approbation. Si un privilège non-CRUD non révocable existe réellement pour un rôle ordinaire, l'alternative n'est pas sûre et le lot s'arrête ; ne pas supprimer ce contrôle pour réussir.

## 3. Quatre politiques Dashboard exactes

Dashboard → Storage → Policies → New policy → Custom policy. Table **storage.objects**, rôle cible **authenticated uniquement**, politiques permissives. Les autres politiques doivent être absentes.

| Nom | Méthode | Champ | Définition |
|---|---|---|---|
| agentis_files_select | SELECT | USING | `bucket_id IN ('documents-rh','agent-documents') AND private.agentis_document_file_authorized_v1('view',name)` |
| agentis_files_insert | INSERT | WITH CHECK | `bucket_id IN ('documents-rh','agent-documents') AND private.agentis_document_file_authorized_v1('create',name)` |
| agentis_files_update | UPDATE | USING **et WITH CHECK** | `bucket_id IN ('documents-rh','agent-documents') AND private.agentis_document_file_authorized_v1('edit',name)` dans les deux champs |
| agentis_files_delete | DELETE | USING | `bucket_id IN ('documents-rh','agent-documents') AND private.agentis_document_file_authorized_v1('delete',name)` |

Ne pas ajouter de OR par rôle standard, ni de règle anon/PUBLIC. Aucune politique ne donne accès utilisateur à agentis-backups. Les clients administratifs serveur de confiance restent une frontière distincte.

`18b-policies-owner.sql` reste l'équivalent SQL optionnel si un opérateur est déjà habilité ; il n'est pas requis pour la voie Dashboard. Si l'interface ne permet pas de contrôler séparément USING et WITH CHECK pour UPDATE, ne pas appliquer une approximation : utiliser une voie officielle permettant ces deux expressions. Aucun droit d'ACL propriétaire n'est demandé par le parcours Dashboard.

## 4. Vérification et reçu final

Exécuter `18c-verify-receipt.sql` comme postgres revu. Il ne tente aucune mutation des ACL natives. Il vérifie RLS, propriétaire natif, trois buckets privés, helper/EXECUTE, les neuf fonctions natives, les quatre politiques exactes, les droits résiduels compatibles RLS, les chemins SQL et la stabilité de l'inventaire des logins/routines/ACL.

Le reçu 18 est accompagné du registre : `strategy=platform_managed_rls`, `native_acls_modified=false`, empreinte de l'inventaire revu et empreinte des quatre politiques. **Il n'atteste pas une révocation des ACL.** Une dérive après approbation ou entre reçu et réouverture entraîne un refus. En cas d'erreur, le reçu ne s'écrit pas et le gel demeure.

La réouverture 99 exige ce registre, le même catalogue et les mêmes politiques, puis les contrôles applicatifs. Les buckets ne repassent jamais en public. Les URL signées déjà émises peuvent rester valides jusqu'à expiration ; aucune absence de copies/cache antérieurs n'est prétendue.

## Arrêt et reprise

Conserver la maintenance et le gel sur toute erreur. Ne jamais rétablir les 17 anciennes politiques, attribuer des privilèges supplémentaires ou falsifier le registre. Retirer seulement les quatre nouvelles politiques connues si une fermeture supplémentaire est nécessaire. Les réparations/révisions d'inventaire demandent une nouvelle revue explicite, pas un remplacement silencieux du reçu. Les producteurs Auth/Storage de confiance doivent être arrêtés par la voie opérationnelle officielle.
