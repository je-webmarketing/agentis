-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 17/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/professional-affectations-access-v1.sql; SHA256 b096b4a251e3ff6e892425e7b793961ac6526e5e09a1e82951cde8f54482da02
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'b096b4a251e3ff6e892425e7b793961ac6526e5e09a1e82951cde8f54482da02'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 17<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>16
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=16 AND source_sha256='01785fbc63ac8da37aea2bac37ac313de0e8a3cae8e6e1c040fca0ca1134e287') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $$BEGIN IF current_database()<>current_setting('agentis.release_database',true) OR current_user<>'postgres' OR session_user<>'postgres' OR current_setting('agentis.release_business_execution_requested',true)IS DISTINCT FROM'approved' THEN RAISE EXCEPTION 'Isolated professional-access review required';END IF;END $$;
CREATE FUNCTION private.agentis_professional_access_v1(action text,aid bigint,sid bigint,service bigint)RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1();a public.agents;allowed boolean;
BEGIN
 IF action NOT IN('view','edit')THEN RETURN false;END IF;
 SELECT * INTO a FROM public.agents WHERE id=aid;
 IF NOT FOUND THEN RETURN false;END IF;
 allowed:=(ctx->'permissions') ? '*' OR(ctx->'permissions') ? 'agents.edit'
 OR(action='view' AND(ctx->'permissions') ? 'agents.view')
 OR(action='view' AND ctx->>'custom_role_id' IS NULL AND ctx->>'role'='agent'AND aid::text=ctx->'scope'->>'agentId');
 RETURN allowed AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id))
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',aid,'site_id',sid,'service_id',service));
END $$;
REVOKE ALL ON FUNCTION private.agentis_professional_access_v1(text,bigint,bigint,bigint)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_professional_access_v1(text,bigint,bigint,bigint)TO authenticated;
DO $$DECLARE p record;BEGIN
 FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public'AND tablename='agent_affectations'LOOP EXECUTE format('DROP POLICY %I ON public.agent_affectations',p.policyname);END LOOP;
END $$;
ALTER TABLE public.agent_affectations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.agent_affectations FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON public.agent_affectations TO authenticated;
CREATE POLICY professional_access_read ON public.agent_affectations FOR SELECT TO authenticated USING(private.agentis_professional_access_v1('view',agent_id,site_id,service_id));
CREATE POLICY professional_access_create ON public.agent_affectations FOR INSERT TO authenticated WITH CHECK(private.agentis_professional_access_v1('edit',agent_id,site_id,service_id));
CREATE POLICY professional_access_edit ON public.agent_affectations FOR UPDATE TO authenticated USING(private.agentis_professional_access_v1('edit',agent_id,site_id,service_id))WITH CHECK(private.agentis_professional_access_v1('edit',agent_id,site_id,service_id));
DO $$DECLARE seq text:=pg_get_serial_sequence('public.agent_affectations','id');BEGIN
 IF seq IS NOT NULL THEN EXECUTE format('REVOKE ALL ON SEQUENCE %s FROM PUBLIC,anon,authenticated',seq);EXECUTE format('GRANT USAGE ON SEQUENCE %s TO authenticated',seq);END IF;
END $$;

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(17,'b096b4a251e3ff6e892425e7b793961ac6526e5e09a1e82951cde8f54482da02');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 17,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_professional_access_v1');
COMMIT;
