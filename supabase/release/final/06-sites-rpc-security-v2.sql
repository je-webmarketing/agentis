-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 06/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/sites-rpc-security-v2.sql; SHA256 6d09ee5ca1f4de57b02efb2ff8b7b8f5f96b0a35ffe065fa0254245c43ab3026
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '6d09ee5ca1f4de57b02efb2ff8b7b8f5f96b0a35ffe065fa0254245c43ab3026'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 6<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>5
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=5 AND source_sha256='ec995098be29cb7e13893c676dfa74c2ee8bbed061a2fd0ce088a7336bfe4628') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $guard$ BEGIN
 IF current_user<>'postgres' OR current_setting('agentis.release_sites_business_metadata_reviewed',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_sites_isolated_review',true) IS DISTINCT FROM 'approved'
 OR to_regprocedure('private.agentis_planning_row_scope_v2(jsonb,jsonb)') IS NULL
 OR to_regprocedure('public.planning_candidate_agents()') IS NULL
 OR to_regprocedure('public.get_visible_agent_affectations()') IS NULL THEN
 RAISE EXCEPTION 'RPC réelles et revue Sites requises'; END IF;
END; $guard$;
CREATE OR REPLACE FUNCTION public.planning_candidate_agents()
RETURNS TABLE(id bigint,nom text,service_id bigint,est_polyvalent boolean,site_id bigint,structure_id bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE ctx jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF NOT ((ctx->'permissions') ? 'planning.view' OR (ctx->'permissions') ? '*') THEN
 RAISE EXCEPTION 'Permission planning.view requise' USING ERRCODE='42501'; END IF;
 RETURN QUERY
 SELECT DISTINCT a.id,a.nom,aa.service_id,a.est_polyvalent,aa.site_id,s.structure_id
 FROM public.agents a JOIN public.agent_affectations aa ON aa.agent_id=a.id AND aa.actif=true
 LEFT JOIN public.sites s ON s.id=aa.site_id
 WHERE a.statut='Actif' AND (aa.site_id IS NULL OR s.actif=true)
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',aa.site_id,'service_id',aa.service_id)) IS TRUE
 UNION
 SELECT DISTINCT a.id,a.nom,a.service_id,a.est_polyvalent,a.site_id,s.structure_id
 FROM public.agents a LEFT JOIN public.sites s ON s.id=a.site_id
 WHERE a.statut='Actif' AND (a.site_id IS NULL OR s.actif=true)
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id)) IS TRUE
 ORDER BY 2;
END; $body$;
CREATE OR REPLACE FUNCTION public.get_visible_agent_affectations()
RETURNS TABLE(id bigint,agent_id bigint,site_id bigint,service_id bigint,poste_id bigint,
 principal boolean,actif boolean,date_debut date,date_fin date)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE ctx jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF NOT ((ctx->'permissions') ? 'agents.view' OR (ctx->'permissions') ? '*'
 OR (ctx->>'custom_role_id' IS NULL AND ctx->>'role'='agent' AND ctx->'scope'->>'type'='self')) THEN
 RAISE EXCEPTION 'Permission de consultation des affectations requise' USING ERRCODE='42501'; END IF;
 RETURN QUERY WITH af AS (
 SELECT -a.id AS id,a.id AS agent_id,a.site_id,a.service_id,a.poste_id,true AS principal,
 true AS actif,NULL::date AS date_debut,NULL::date AS date_fin FROM public.agents a
 UNION ALL
 SELECT aa.id,aa.agent_id,aa.site_id,aa.service_id,aa.poste_id,aa.principal,aa.actif,aa.date_debut,aa.date_fin
 FROM public.agent_affectations aa WHERE aa.actif=true)
 SELECT af.id,af.agent_id,af.site_id,af.service_id,af.poste_id,af.principal,af.actif,af.date_debut,af.date_fin
 FROM af WHERE private.agentis_planning_row_scope_v2(ctx,to_jsonb(af)) IS TRUE;
END; $body$;
ALTER FUNCTION public.planning_candidate_agents() OWNER TO postgres;
ALTER FUNCTION public.get_visible_agent_affectations() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.planning_candidate_agents(),public.get_visible_agent_affectations() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.planning_candidate_agents(),public.get_visible_agent_affectations() TO authenticated;
-- Les autres helpers historiques restent des dépendances de politiques à revoir.
-- Ce correctif ne prétend pas sécuriser les RLS agents/planning/absences hors périmètre.

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(6,'6d09ee5ca1f4de57b02efb2ff8b7b8f5f96b0a35ffe065fa0254245c43ab3026');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 6,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('public.get_visible_agent_affectations','public.planning_candidate_agents');
COMMIT;
