-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 01/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/authorization-sources-v1.sql; SHA256 b98dea3ad49ca104533e1b90b6b704c58dc806876eed371f6136f2bd16bcfb43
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'b98dea3ad49ca104533e1b90b6b704c58dc806876eed371f6136f2bd16bcfb43'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 1<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF to_regclass('private.agentis_release_steps') IS NOT NULL THEN
  RAISE EXCEPTION 'Release ledger already exists: no automatic replay';END IF;
END $$;
CREATE TABLE private.agentis_release_steps(
 stage integer PRIMARY KEY CHECK(stage BETWEEN 1 AND 18),
 source_sha256 text NOT NULL, applied_at timestamptz NOT NULL DEFAULT clock_timestamp());
REVOKE ALL ON private.agentis_release_steps FROM PUBLIC,anon,authenticated,service_role;
ALTER TABLE private.agentis_release_steps ENABLE ROW LEVEL SECURITY;

SET LOCAL search_path = pg_catalog;
DO $guard$
DECLARE t regclass; fk record; column_number smallint; admin_oid oid;
BEGIN
  IF current_setting('agentis.release_permissions_isolated_review',true) IS DISTINCT FROM 'approved'
     OR current_setting('agentis.release_sources_indirect_writers_reviewed',true) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'Revue isolée et inventaire des écritures indirectes obligatoires';
  END IF;
  IF current_setting('agentis.release_assigned_role_deletion_strategy',true) IS DISTINCT FROM 'restrict_reviewed' THEN
    RAISE EXCEPTION 'Marqueur de revue RESTRICT absent : aucune exécution non revue';
  END IF;
  IF current_user <> 'postgres' THEN RAISE EXCEPTION 'Opérateur/propriétaire postgres requis'; END IF;
  SELECT oid INTO STRICT admin_oid FROM pg_roles WHERE rolname='postgres' AND rolbypassrls;
  IF to_regprocedure('private.agentis_is_standard_super_admin_v1()') IS NOT NULL THEN
    RAISE EXCEPTION 'Helper déjà existant : aucune définition inconnue remplacée';
  END IF;
  IF NOT has_schema_privilege('authenticated','private','USAGE') THEN
    RAISE EXCEPTION 'USAGE private à examiner séparément';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname IN ('anon','authenticated') AND (r.rolbypassrls OR r.rolsuper))
     OR EXISTS (SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname IN ('anon','authenticated')) THEN
    RAISE EXCEPTION 'Rôle ordinaire privilégié ou héritage inattendu';
  END IF;
  FOREACH t IN ARRAY ARRAY['public.profiles'::regclass,'public.security_roles'::regclass,
    'public.security_role_permissions'::regclass,'public.responsable_site_affectations'::regclass] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid=t AND c.relowner=admin_oid
                   AND c.relrowsecurity AND NOT c.relforcerowsecurity AND c.relkind='r') THEN
      RAISE EXCEPTION 'Métadonnées de table inattendues : %',t;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner))) a
               WHERE c.oid=t AND a.grantee=0)
       OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid=t AND attacl IS NOT NULL AND cardinality(attacl)>0) THEN
      RAISE EXCEPTION 'ACL PUBLIC/colonnes inattendues : %',t;
    END IF;
  END LOOP;
  -- L'inventaire complet doit coïncider avec les métadonnées confirmées.
  IF (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='profiles')<>1
     OR (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='security_roles')<>1
     OR (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='security_role_permissions')<>1
     OR EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='responsable_site_affectations') THEN
    RAISE EXCEPTION 'Politiques additionnelles/inventaire incomplet : arrêt';
  END IF;
  -- Noms des politiques non fournis : résolution par catalogue, pas d'invention.
  -- Vérification de leur signature avant remplacement.
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public'
      AND tablename IN ('security_roles','security_role_permissions')
      AND (cmd<>'ALL' OR permissive<>'PERMISSIVE' OR roles<>ARRAY['authenticated']::name[]
           OR qual IS NULL OR with_check IS NULL
           OR qual !~ 'current_user_role\(\)' OR with_check !~ 'current_user_role\(\)')) THEN
    RAISE EXCEPTION 'Politique historique non conforme à la revue';
  END IF;
END;
$guard$;

CREATE FUNCTION private.agentis_is_standard_super_admin_v1()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $body$
  SELECT EXISTS (SELECT 1 FROM public.profiles p
    WHERE p.id=auth.uid() AND p.actif IS TRUE
      AND p.role='super_admin' AND p.custom_role_id IS NULL);
$body$;
ALTER FUNCTION private.agentis_is_standard_super_admin_v1() OWNER TO postgres;
REVOKE ALL PRIVILEGES ON FUNCTION private.agentis_is_standard_super_admin_v1() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.agentis_is_standard_super_admin_v1() TO authenticated;

-- Empêche les opérations non encadrées par RLS, sans toucher postgres/service_role.
REVOKE ALL PRIVILEGES ON TABLE public.profiles, public.security_roles,
  public.security_role_permissions, public.responsable_site_affectations FROM anon, authenticated;
GRANT SELECT ON TABLE public.profiles, public.responsable_site_affectations TO authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE public.security_roles,public.security_role_permissions TO authenticated;
-- profiles conserve sa seule politique SELECT propre ; liens sans politique restent
-- fermés en accès direct, lisibles par la RPC effective au propriétaire audité.

DO $replace_policies$
DECLARE p record;
BEGIN
  FOR p IN SELECT tablename,policyname FROM pg_policies WHERE schemaname='public'
    AND tablename IN ('security_roles','security_role_permissions') LOOP
    EXECUTE pg_catalog.format('DROP POLICY %I ON public.%I',p.policyname,p.tablename);
  END LOOP;
END;
$replace_policies$;
CREATE POLICY agentis_standard_admin_roles_v1 ON public.security_roles
  AS PERMISSIVE FOR ALL TO authenticated
  USING (private.agentis_is_standard_super_admin_v1())
  WITH CHECK (private.agentis_is_standard_super_admin_v1());
CREATE POLICY agentis_standard_admin_permissions_v1 ON public.security_role_permissions
  AS PERMISSIVE FOR ALL TO authenticated
  USING (private.agentis_is_standard_super_admin_v1())
  WITH CHECK (private.agentis_is_standard_super_admin_v1());
CREATE POLICY agentis_standard_admin_roles_fence_v1 ON public.security_roles
  AS RESTRICTIVE FOR ALL TO authenticated
  USING (private.agentis_is_standard_super_admin_v1())
  WITH CHECK (private.agentis_is_standard_super_admin_v1());
CREATE POLICY agentis_standard_admin_permissions_fence_v1 ON public.security_role_permissions
  AS RESTRICTIVE FOR ALL TO authenticated
  USING (private.agentis_is_standard_super_admin_v1())
  WITH CHECK (private.agentis_is_standard_super_admin_v1());

DO $restrict_assigned_role$
DECLARE c record; definition text; profile_column smallint; role_column smallint;
BEGIN
  SELECT attnum INTO STRICT profile_column FROM pg_attribute WHERE attrelid='public.profiles'::regclass AND attname='custom_role_id' AND NOT attisdropped;
  SELECT attnum INTO STRICT role_column FROM pg_attribute WHERE attrelid='public.security_roles'::regclass AND attname='id' AND NOT attisdropped;
  SELECT * INTO STRICT c FROM pg_constraint WHERE conrelid='public.profiles'::regclass
    AND confrelid='public.security_roles'::regclass AND contype='f'
    AND conkey=ARRAY[profile_column]::smallint[] AND confkey=ARRAY[role_column]::smallint[];
  IF c.confdeltype<>'n' OR NOT c.convalidated THEN RAISE EXCEPTION 'FK SET NULL validée attendue'; END IF;
  definition:=pg_get_constraintdef(c.oid);
  IF position('ON DELETE SET NULL' IN definition)=0 THEN RAISE EXCEPTION 'Définition FK non reconnue'; END IF;
  -- Préserve nom, ON UPDATE, MATCH et différabilité : change uniquement DELETE.
  definition:=replace(definition,'ON DELETE SET NULL','ON DELETE RESTRICT');
  EXECUTE pg_catalog.format('ALTER TABLE public.profiles DROP CONSTRAINT %I',c.conname);
  EXECUTE pg_catalog.format('ALTER TABLE public.profiles ADD CONSTRAINT %I %s',c.conname,definition);
END;
$restrict_assigned_role$;
-- Un rôle attribué ne peut plus être supprimé, y compris via un appel privilégié
-- qui respecte les contraintes. Désactivation laisse custom_role_id renseigné : refus
-- par la RPC, jamais assimilation à un rôle standard. Pas de modification de données.
DO $verify$
DECLARE t regclass; privilege text;
BEGIN
  FOREACH t IN ARRAY ARRAY['public.profiles'::regclass,'public.security_roles'::regclass,
    'public.security_role_permissions'::regclass,'public.responsable_site_affectations'::regclass] LOOP
    FOREACH privilege IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER','REFERENCES'] LOOP
      IF has_table_privilege('anon',t,privilege) THEN RAISE EXCEPTION 'Droit anon résiduel : % %',t,privilege; END IF;
    END LOOP;
    FOREACH privilege IN ARRAY ARRAY['TRUNCATE','TRIGGER','REFERENCES'] LOOP
      IF has_table_privilege('authenticated',t,privilege) THEN RAISE EXCEPTION 'Droit non RLS résiduel'; END IF;
    END LOOP;
  END LOOP;
END;
$verify$;

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(1,'b98dea3ad49ca104533e1b90b6b704c58dc806876eed371f6136f2bd16bcfb43');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 1,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_is_standard_super_admin_v1');
COMMIT;
