-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 07/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/sites-professional-assignments-v2.sql; SHA256 f4b17567a904e7bd0f6283bdb46926cb55c56739a493a6ad0bbba9454d7bd33f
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'f4b17567a904e7bd0f6283bdb46926cb55c56739a493a6ad0bbba9454d7bd33f'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 7<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>6
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=6 AND source_sha256='6d09ee5ca1f4de57b02efb2ff8b7b8f5f96b0a35ffe065fa0254245c43ab3026') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $guard$ BEGIN
 IF current_user<>'postgres' OR current_setting('agentis.release_sites_business_metadata_reviewed',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_sites_isolated_review',true) IS DISTINCT FROM 'approved'
 OR to_regprocedure('private.agentis_planning_row_scope_v2(jsonb,jsonb)') IS NULL
 OR to_regprocedure('private.agentis_require_active_professional_site_v2()') IS NOT NULL THEN
 RAISE EXCEPTION 'Revue des affectations professionnelles requise'; END IF;
END; $guard$;
CREATE FUNCTION private.agentis_require_active_professional_site_v2() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE current_row jsonb:=to_jsonb(NEW); previous_row jsonb; ctx jsonb; permission text; enabled boolean;
BEGIN
 IF TG_TABLE_SCHEMA<>'public' OR TG_TABLE_NAME NOT IN ('agents','agent_affectations') THEN
 RAISE EXCEPTION 'Table inattendue'; END IF;
 IF TG_OP='UPDATE' THEN
  previous_row:=to_jsonb(OLD);
  IF current_row->'site_id' IS NOT DISTINCT FROM previous_row->'site_id'
   AND current_row->'service_id' IS NOT DISTINCT FROM previous_row->'service_id'
   AND current_row->'agent_id' IS NOT DISTINCT FROM previous_row->'agent_id'
   AND current_row->'actif' IS NOT DISTINCT FROM previous_row->'actif' THEN RETURN NEW; END IF;
 END IF;
 IF TG_TABLE_NAME='agent_affectations' AND current_row->'actif'='false'::jsonb THEN RETURN NEW; END IF;
 ctx:=public.agentis_effective_permissions_v1();
 permission:=CASE WHEN TG_OP='INSERT' AND TG_TABLE_NAME='agents' THEN 'agents.create' ELSE 'agents.edit' END;
 IF TG_TABLE_NAME='agents' THEN
  current_row:=jsonb_set(current_row,'{agent_id}',current_row->'id');
  IF TG_OP='UPDATE' THEN previous_row:=jsonb_set(previous_row,'{agent_id}',previous_row->'id'); END IF;
 END IF;
 IF NOT ((ctx->'permissions') ? permission OR (ctx->'permissions') ? '*')
 OR private.agentis_planning_row_scope_v2(ctx,current_row) IS DISTINCT FROM true THEN
 RAISE EXCEPTION 'Affectation professionnelle non autorisée' USING ERRCODE='42501'; END IF;
 IF TG_OP='UPDATE' AND private.agentis_planning_row_scope_v2(ctx,previous_row) IS DISTINCT FROM true THEN
 RAISE EXCEPTION 'Affectation professionnelle source hors périmètre' USING ERRCODE='42501'; END IF;
 IF NEW.site_id IS NULL THEN RETURN NEW; END IF;
 SELECT s.actif INTO enabled FROM public.sites s WHERE s.id=NEW.site_id FOR SHARE;
 IF enabled IS DISTINCT FROM true THEN
 RAISE EXCEPTION 'Site inactif : nouvelle affectation professionnelle interdite' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END; $body$;
ALTER FUNCTION private.agentis_require_active_professional_site_v2() OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_require_active_professional_site_v2() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_active_agent_site_v2 BEFORE INSERT OR UPDATE ON public.agents
FOR EACH ROW EXECUTE FUNCTION private.agentis_require_active_professional_site_v2();
CREATE TRIGGER agentis_active_professional_site_v2 BEFORE INSERT OR UPDATE ON public.agent_affectations
FOR EACH ROW EXECUTE FUNCTION private.agentis_require_active_professional_site_v2();

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(7,'f4b17567a904e7bd0f6283bdb46926cb55c56739a493a6ad0bbba9454d7bd33f');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 7,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_require_active_professional_site_v2');
COMMIT;
