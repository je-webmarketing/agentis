-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 02/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/effective-permissions-v1.sql; SHA256 17b37481583811683dfae80aab109297d5c58aad974dac3e6e7ed0fa14ca0b65
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='5s';

DO $managed_preflight$
DECLARE expected_database text := current_setting('agentis.release_database',true);
BEGIN
 IF current_setting('agentis.release_authorized',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_project_reviewed',true) IS DISTINCT FROM 'approved'
 OR private.agentis_release_recovery_ready_v1() IS DISTINCT FROM true
 OR current_setting('agentis.release_writers_frozen',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '17b37481583811683dfae80aab109297d5c58aad974dac3e6e7ed0fa14ca0b65'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 2<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
  RAISE EXCEPTION 'Reviewed postgres operator required' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='postgres' AND rolbypassrls AND NOT rolsuper)
 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN('anon','authenticated') AND(rolsuper OR rolbypassrls))
 OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname IN('anon','authenticated')) THEN
  RAISE EXCEPTION 'Unexpected managed role boundaries' USING ERRCODE='42501';
 END IF;
 PERFORM pg_advisory_xact_lock(20261129,180018);
END $managed_preflight$;

DO $$BEGIN
 IF to_regclass('private.agentis_release_steps') IS NULL THEN
  RAISE EXCEPTION 'Previous managed stages missing';END IF;
 IF (SELECT count(*) FROM private.agentis_release_steps)<>1
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=1 AND source_sha256='b98dea3ad49ca104533e1b90b6b704c58dc806876eed371f6136f2bd16bcfb43') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path = pg_catalog;
DO $guard$
BEGIN
  IF current_setting('agentis.release_permissions_isolated_review',true) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'Interdit : revue isolée des métadonnées et de la sécurité requise';
  END IF;
  IF current_user <> 'postgres' THEN RAISE EXCEPTION 'Propriétaire attendu postgres : revue de droits requise'; END IF;
  IF to_regprocedure('public.agentis_effective_permissions_v1()') IS NOT NULL THEN
    RAISE EXCEPTION 'Fonction déjà présente : ne pas remplacer une définition inconnue';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='postgres' AND rolbypassrls AND NOT rolsuper) THEN
    RAISE EXCEPTION 'Métadonnées propriétaire différentes du relevé approuvé';
  END IF;
  -- Le propriétaire de la fonction doit pouvoir lire TOUTES les lignes sources.
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname IN ('profiles','security_roles','security_role_permissions','responsable_site_affectations')
      AND (NOT has_table_privilege('postgres',c.oid,'SELECT') OR
           (c.relrowsecurity AND NOT EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname='postgres' AND (r.rolsuper OR r.rolbypassrls))
            AND (c.relowner <> (SELECT oid FROM pg_roles WHERE rolname='postgres') OR c.relforcerowsecurity)))
  ) THEN RAISE EXCEPTION 'Lecture complète des sources non démontrée'; END IF;
  IF (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relkind IN ('r','p')
        AND c.relname IN ('profiles','security_roles','security_role_permissions','responsable_site_affectations')) <> 4 THEN
    RAISE EXCEPTION 'Tables sources requises absentes ou non conformes';
  END IF;
  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('profiles','id'),('profiles','role'),('profiles','actif'),('profiles','custom_role_id'),
      ('profiles','structure_id'),('profiles','site_id'),('profiles','service_id'),('profiles','agent_id'),
      ('security_roles','id'),('security_roles','active'),('security_roles','scope_type'),
      ('security_role_permissions','role_id'),('security_role_permissions','permission_key'),
      ('responsable_site_affectations','profile_id'),('responsable_site_affectations','site_id'),
      ('responsable_site_affectations','actif')) required(table_name,column_name)
    WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns c WHERE c.table_schema='public'
      AND c.table_name=required.table_name AND c.column_name=required.column_name)
  ) THEN RAISE EXCEPTION 'Colonnes sources indispensables absentes'; END IF;
  -- Types maintenant confirmés : ne pas appliquer sur un schéma divergent.
  IF EXISTS (SELECT 1 FROM (VALUES
      ('profiles','id','uuid'),
      ('profiles','role','text'),
      ('profiles','actif','bool'),
      ('profiles','custom_role_id','int8'),
      ('profiles','structure_id','int8'),
      ('profiles','site_id','int8'),
      ('profiles','service_id','int8'),
      ('profiles','agent_id','int8'),
      ('security_roles','id','int8'),
      ('security_roles','key','text'),
      ('security_roles','name','text'),
      ('security_roles','base_role','text'),
      ('security_roles','scope_type','text'),
      ('security_roles','is_system','bool'),
      ('security_roles','active','bool'),
      ('security_role_permissions','id','int8'),
      ('security_role_permissions','role_id','int8'),
      ('security_role_permissions','permission_key','text'),
      ('security_role_permissions','created_at','timestamptz'),
      ('responsable_site_affectations','id','int8'),
      ('responsable_site_affectations','profile_id','uuid'),
      ('responsable_site_affectations','site_id','int8'),
      ('responsable_site_affectations','principal','bool'),
      ('responsable_site_affectations','actif','bool'),
      ('responsable_site_affectations','created_at','timestamptz'),
      ('responsable_site_affectations','updated_at','timestamptz')) expected(table_name,column_name,udt_name)
    WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns c
      WHERE c.table_schema='public' AND c.table_name=expected.table_name
        AND c.column_name=expected.column_name AND c.udt_name=expected.udt_name)) THEN
    RAISE EXCEPTION 'Types sources différents des métadonnées approuvées';
  END IF;
END;
$guard$;

-- SECURITY DEFINER nécessaire : les politiques actuelles masquent rôles/permissions
-- aux profils personnalisés ordinaires. Projection minimale, aucune écriture/dynamique.
CREATE FUNCTION public.agentis_effective_permissions_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  actor uuid := auth.uid();
  profile_data jsonb;
  role_data jsonb;
  effective_permissions jsonb;
  scope_type text;
  scope_data jsonb;
  identifier text;
  standard_permissions constant jsonb := $standard${"super_admin":["*"],"admin_rh":["periscolaire.view","periscolaire.create","periscolaire.edit","periscolaire.delete","dashboard.view","planning.view","planning.create","planning.edit","planning.delete","planning.export","supervision.view","supervision.manage","agents.view","agents.create","agents.edit","agents.export","absences.view","absences.create","absences.edit","absences.delete","absences.export","documents.view","documents.create","documents.edit","documents.delete","documents.export","formations.view","formations.create","formations.edit","formations.delete","formations.export","habilitations.view","habilitations.create","habilitations.edit","habilitations.delete","habilitations.export","visites_medicales.view","visites_medicales.create","visites_medicales.edit","visites_medicales.delete","visites_medicales.export","temps.view","temps.edit","temps.export","rapports.view","rapports.export","sites.view","sites.create","sites.edit","services.view","postes.view","structures.view"],"responsable_rh":["periscolaire.view","periscolaire.create","periscolaire.edit","dashboard.view","planning.view","planning.create","planning.edit","planning.export","supervision.view","agents.view","agents.create","agents.edit","agents.export","absences.view","absences.create","absences.edit","absences.export","documents.view","documents.create","documents.edit","documents.delete","documents.export","formations.view","formations.create","formations.edit","formations.export","habilitations.view","habilitations.create","habilitations.edit","habilitations.export","visites_medicales.view","visites_medicales.create","visites_medicales.edit","visites_medicales.export","temps.view","temps.edit","temps.export","rapports.view","rapports.export","sites.view","services.view","postes.view","structures.view"],"responsable_site":["periscolaire.view","periscolaire.create","periscolaire.edit","dashboard.view","planning.view","planning.create","planning.edit","supervision.view","agents.view","absences.view","absences.create","absences.edit","documents.view","documents.create","documents.edit","formations.view","habilitations.view","visites_medicales.view","temps.view","rapports.view","sites.view","services.view","postes.view"],"chef_service":["periscolaire.view","dashboard.view","planning.view","planning.create","planning.edit","supervision.view","agents.view","absences.view","absences.create","absences.edit","documents.view","documents.create","documents.edit","formations.view","habilitations.view","visites_medicales.view","temps.view","rapports.view","services.view","postes.view"],"agent":["periscolaire.view","dashboard.view","planning.view","absences.view","documents.view","formations.view","habilitations.view","visites_medicales.view","temps.view"]}$standard$::jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'Authentification requise' USING ERRCODE='42501'; END IF;
  SELECT pg_catalog.to_jsonb(p) INTO STRICT profile_data
    FROM public.profiles p WHERE p.id=actor;
  IF profile_data->'actif' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'Profil inactif' USING ERRCODE='42501';
  END IF;
  IF NOT (standard_permissions ? (profile_data->>'role')) THEN
    RAISE EXCEPTION 'Rôle standard inconnu' USING ERRCODE='42501';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(profile_data) field(key,value)
    WHERE key IN ('custom_role_id','structure_id','site_id','service_id','agent_id')
      AND value IS NOT NULL AND value !~ '^-?(0|[1-9][0-9]*)$') THEN
    RAISE EXCEPTION 'Identifiant de périmètre non conforme au contrat validé' USING ERRCODE='42501';
  END IF;
  IF profile_data->>'custom_role_id' IS NOT NULL THEN
    SELECT pg_catalog.to_jsonb(r) INTO STRICT role_data
      FROM public.security_roles r WHERE r.id=(profile_data->>'custom_role_id')::bigint;
    IF role_data->'active' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'Rôle personnalisé inactif' USING ERRCODE='42501';
    END IF;
    scope_type := role_data->>'scope_type';
    -- Lecture complète sous le propriétaire audité. Vraiment vide => [], pas héritage.
    SELECT COALESCE(pg_catalog.jsonb_agg(rp.permission_key ORDER BY rp.permission_key),'[]'::jsonb)
      INTO effective_permissions FROM public.security_role_permissions rp
      WHERE rp.role_id=(profile_data->>'custom_role_id')::bigint;
  ELSE
    effective_permissions := standard_permissions->(profile_data->>'role');
    scope_type := CASE profile_data->>'role'
      WHEN 'super_admin' THEN 'global' WHEN 'admin_rh' THEN 'global'
      WHEN 'responsable_rh' THEN 'structure' WHEN 'responsable_site' THEN 'site'
      WHEN 'chef_service' THEN 'service' WHEN 'agent' THEN 'self' ELSE NULL END;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements_text(effective_permissions) permission(key)
    WHERE key IS NULL OR (key <> '*' AND key !~ '^(dashboard|periscolaire|planning|supervision|agents|absences|documents|formations|habilitations|visites_medicales|temps|rapports|sites|services|postes|structures|administration|utilisateurs|roles|permissions|parametres|journaux|securite)[.](view|create|edit|delete|export|manage)$')) THEN
    RAISE EXCEPTION 'Permission explicite invalide' USING ERRCODE='42501';
  END IF;

  CASE scope_type
    WHEN 'global' THEN scope_data := pg_catalog.jsonb_build_object('type','global');
    WHEN 'structure' THEN
      identifier := profile_data->>'structure_id';
      scope_data := pg_catalog.jsonb_build_object('type','structure','structureIds',
        CASE WHEN identifier IS NULL THEN '[]'::jsonb ELSE pg_catalog.jsonb_build_array(identifier) END);
    WHEN 'site' THEN
      identifier := profile_data->>'site_id';
      scope_data := pg_catalog.jsonb_build_object('type','site','siteIds',
        CASE WHEN identifier IS NULL THEN '[]'::jsonb ELSE pg_catalog.jsonb_build_array(identifier) END);
    WHEN 'service' THEN
      identifier := profile_data->>'service_id';
      scope_data := pg_catalog.jsonb_build_object('type','service','serviceIds',
        CASE WHEN identifier IS NULL THEN '[]'::jsonb ELSE pg_catalog.jsonb_build_array(identifier) END);
    WHEN 'self' THEN
      scope_data := pg_catalog.jsonb_build_object('type','self','agentId',profile_data->>'agent_id');
    ELSE RAISE EXCEPTION 'Périmètre invalide' USING ERRCODE='42501';
  END CASE;
  IF profile_data->>'custom_role_id' IS NULL AND profile_data->>'role'='responsable_site' THEN
    SELECT pg_catalog.jsonb_set(scope_data, '{siteIds}',
      COALESCE(pg_catalog.jsonb_agg(DISTINCT source.site_id ORDER BY source.site_id),'[]'::jsonb))
      INTO scope_data
    FROM (
      SELECT profile_data->>'site_id' AS site_id WHERE profile_data->>'site_id' IS NOT NULL
      UNION SELECT a.site_id::text FROM public.responsable_site_affectations a
        WHERE a.profile_id=actor AND a.actif IS TRUE AND a.site_id IS NOT NULL
    ) source;
  END IF;
  -- Réponse minimale : aucun email, nom, autre profil ou corps de rôle.
  RETURN pg_catalog.jsonb_build_object('version',1,'complete',true,'user_id',actor::text,
    'active',true,'role',profile_data->>'role','custom_role_id',profile_data->>'custom_role_id',
    'permissions',effective_permissions,'scope',scope_data);
EXCEPTION
  WHEN no_data_found OR too_many_rows THEN
    RAISE EXCEPTION 'Profil ou rôle non vérifiable' USING ERRCODE='42501';
END;
$function$;
ALTER FUNCTION public.agentis_effective_permissions_v1() OWNER TO postgres;
REVOKE ALL PRIVILEGES ON FUNCTION public.agentis_effective_permissions_v1() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.agentis_effective_permissions_v1() TO authenticated;

DO $verify$
DECLARE fn oid := 'public.agentis_effective_permissions_v1()'::regprocedure;
BEGIN
  IF has_function_privilege('anon',fn,'EXECUTE') THEN RAISE EXCEPTION 'EXECUTE anon résiduel'; END IF;
  IF NOT has_function_privilege('authenticated',fn,'EXECUTE') THEN RAISE EXCEPTION 'EXECUTE authenticated absent'; END IF;
  IF (SELECT proowner FROM pg_proc WHERE oid=fn) <> (SELECT oid FROM pg_roles WHERE rolname='postgres') THEN
    RAISE EXCEPTION 'Propriétaire inattendu';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
             WHERE p.oid=fn AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'EXECUTE PUBLIC résiduel';
  END IF;
END;
$verify$;
-- Reste un essai sans persistance. Toute activation nécessite une autorisation distincte.

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(2,'17b37481583811683dfae80aab109297d5c58aad974dac3e6e7ed0fa14ca0b65');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 2,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('public.agentis_effective_permissions_v1');
COMMIT;
