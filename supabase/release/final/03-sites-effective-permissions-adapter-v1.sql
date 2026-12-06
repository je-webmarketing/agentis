-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 03/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/sites-effective-permissions-adapter-v1.sql; SHA256 79ca122eaab606f076ab064f992a30daad3577052e9d9dc02018405d7784a1bf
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '79ca122eaab606f076ab064f992a30daad3577052e9d9dc02018405d7784a1bf'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 3<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>2
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=2 AND source_sha256='17b37481583811683dfae80aab109297d5c58aad974dac3e6e7ed0fa14ca0b65') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path = pg_catalog;
DO $$ BEGIN
  IF current_setting('agentis.release_permissions_isolated_review',true) IS DISTINCT FROM 'approved'
     OR to_regprocedure('public.agentis_effective_permissions_v1()') IS NULL THEN
    RAISE EXCEPTION 'Préconditions de revue/résolveur manquantes';
  END IF;
  IF to_regprocedure('private.agentis_sites_authorized(text,bigint,bigint)') IS NOT NULL THEN
    RAISE EXCEPTION 'Adaptateur existant : remplacement non autorisé';
  END IF;
END $$;
CREATE FUNCTION private.agentis_sites_authorized(action text, candidate_id bigint, candidate_structure_id bigint)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog
AS $body$
DECLARE ctx jsonb; required_permission text; scope_type text;
BEGIN
  required_permission := CASE action WHEN 'view' THEN 'sites.view'
    WHEN 'create' THEN 'sites.create' WHEN 'edit' THEN 'sites.edit' ELSE NULL END;
  IF required_permission IS NULL THEN RETURN false; END IF;
  ctx := public.agentis_effective_permissions_v1();
  IF ctx->'version' IS DISTINCT FROM '1'::jsonb
     OR pg_catalog.jsonb_typeof(ctx->'permissions') IS DISTINCT FROM 'array'
     OR pg_catalog.jsonb_typeof(ctx->'scope') IS DISTINCT FROM 'object'
     OR ctx->'complete' IS DISTINCT FROM 'true'::jsonb OR ctx->'active' IS DISTINCT FROM 'true'::jsonb
     OR ctx->>'user_id' IS DISTINCT FROM auth.uid()::text THEN RETURN false; END IF;
  IF NOT ((ctx->'permissions') ? required_permission OR (ctx->'permissions') ? '*') THEN RETURN false; END IF;
  scope_type := ctx->'scope'->>'type';
  CASE scope_type
    WHEN 'global' THEN RETURN true;
    WHEN 'structure' THEN RETURN candidate_structure_id IS NOT NULL AND
      (ctx->'scope'->'structureIds') ? candidate_structure_id::text;
    WHEN 'site' THEN RETURN candidate_id IS NOT NULL AND (ctx->'scope'->'siteIds') ? candidate_id::text;
    -- Pas d'invention d'une règle d'écriture de sites depuis une portée service/personnelle.
    -- La projection de références doit être définie avant d'ouvrir ces lignes en SELECT.
    ELSE RETURN false;
  END CASE;
END;
$body$;
ALTER FUNCTION private.agentis_sites_authorized(text,bigint,bigint) OWNER TO postgres;
REVOKE ALL PRIVILEGES ON FUNCTION private.agentis_sites_authorized(text,bigint,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.agentis_sites_authorized(text,bigint,bigint) TO authenticated;
-- Aucun marqueur AGENTIS_SITES_MANAGED_REVIEWED_V1 attribué automatiquement.
-- L'ancien correctif sites reste bloqué tant que sa revue complète n'a pas eu lieu.

COMMENT ON FUNCTION private.agentis_sites_authorized(text,bigint,bigint) IS 'AGENTIS_SITES_MANAGED_REVIEWED_V1';

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(3,'79ca122eaab606f076ab064f992a30daad3577052e9d9dc02018405d7784a1bf');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 3,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_sites_authorized');
COMMIT;
