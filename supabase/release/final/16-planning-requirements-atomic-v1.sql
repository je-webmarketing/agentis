-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 16/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/planning-requirements-atomic-v1.sql; SHA256 01785fbc63ac8da37aea2bac37ac313de0e8a3cae8e6e1c040fca0ca1134e287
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '01785fbc63ac8da37aea2bac37ac313de0e8a3cae8e6e1c040fca0ca1134e287'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 16<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>15
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=15 AND source_sha256='99c4dc548adb4f99d5cf8319550aeda25cda2ee4dd63b708cd7e46259bd73c63') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $$BEGIN IF current_database()<>current_setting('agentis.release_database',true) OR session_user<>'postgres' OR current_setting('agentis.release_business_execution_requested',true)IS DISTINCT FROM'approved' THEN RAISE EXCEPTION 'Isolated requirements review required';END IF;END $$;
CREATE FUNCTION public.agentis_replace_planning_requirements_v1(p_rows jsonb,p_expected jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1();actual jsonb;expected jsonb;desired jsonb;result jsonb;
BEGIN
 IF ctx->'active' IS DISTINCT FROM'true'::jsonb OR ctx->'complete' IS DISTINCT FROM'true'::jsonb OR ctx->>'user_id' IS DISTINCT FROM auth.uid()::text
 OR ctx->'scope'->>'type' NOT IN('global','structure','site')
 OR NOT((ctx->'permissions') ? 'planning.edit' OR(ctx->'permissions') ? '*')
 OR NOT((ctx->'permissions') ? 'planning.view' OR(ctx->'permissions') ? '*')THEN RAISE EXCEPTION 'Modification des besoins non autorisée' USING ERRCODE='42501';END IF;
 IF jsonb_typeof(p_rows)IS DISTINCT FROM'array' OR jsonb_typeof(p_expected)IS DISTINCT FROM'array' OR jsonb_array_length(p_rows)>5000 OR jsonb_array_length(p_expected)>5000 THEN RAISE EXCEPTION 'Lot de besoins invalide' USING ERRCODE='22023';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_to_recordset(p_rows)x(site_id bigint,slot_key text,role_key text,required_agents integer)
 WHERE site_id IS NULL OR slot_key IS NULL OR role_key IS NULL OR required_agents IS NULL OR required_agents<0
 OR role_key NOT IN('non_precise','surveillant','enseignant','atsem','cuisinier','agent_restauration','animateur','agent_technique')
 OR private.agentis_planning_reference_scope_v1(site_id,NULL,true)IS DISTINCT FROM true)THEN RAISE EXCEPTION 'Besoin invalide ou hors périmètre' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_to_recordset(p_rows)x(site_id bigint,slot_key text,role_key text,required_agents integer)GROUP BY site_id,slot_key,role_key HAVING count(*)>1)THEN RAISE EXCEPTION 'Besoins en doublon' USING ERRCODE='22023';END IF;
 -- This mode conflicts with ordinary INSERT/UPDATE/DELETE too, including legacy SDK writes.
 LOCK TABLE public.planning_requirements IN SHARE ROW EXCLUSIVE MODE;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('site_id',site_id::text,'slot_key',slot_key,'role_key',role_key,'required_agents',required_agents)ORDER BY site_id,slot_key,role_key),'[]')INTO actual FROM public.planning_requirements WHERE private.agentis_planning_reference_scope_v1(site_id,NULL,true);
 SELECT COALESCE(jsonb_agg(jsonb_build_object('site_id',site_id::text,'slot_key',slot_key,'role_key',role_key,'required_agents',required_agents)ORDER BY site_id,slot_key,role_key),'[]')INTO expected FROM jsonb_to_recordset(p_expected)x(site_id bigint,slot_key text,role_key text,required_agents integer);
 IF actual IS DISTINCT FROM expected THEN RAISE EXCEPTION 'Besoins modifiés par un autre utilisateur : rechargez avant d’enregistrer' USING ERRCODE='PT409';END IF;
 DELETE FROM public.planning_requirements old WHERE private.agentis_planning_reference_scope_v1(old.site_id,NULL,true)AND NOT EXISTS(SELECT 1 FROM jsonb_to_recordset(p_rows)x(site_id bigint,slot_key text,role_key text)WHERE x.site_id=old.site_id AND x.slot_key=old.slot_key AND x.role_key=old.role_key);
 INSERT INTO public.planning_requirements(site_id,slot_key,role_key,required_agents)
 SELECT site_id,slot_key,role_key,required_agents FROM jsonb_to_recordset(p_rows)x(site_id bigint,slot_key text,role_key text,required_agents integer)
 ON CONFLICT(site_id,slot_key,role_key)DO UPDATE SET required_agents=EXCLUDED.required_agents;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('site_id',site_id::text,'slot_key',slot_key,'role_key',role_key,'required_agents',required_agents)ORDER BY site_id,slot_key,role_key),'[]')INTO desired FROM jsonb_to_recordset(p_rows)x(site_id bigint,slot_key text,role_key text,required_agents integer);
 SELECT COALESCE(jsonb_agg(jsonb_build_object('site_id',site_id::text,'slot_key',slot_key,'role_key',role_key,'required_agents',required_agents)ORDER BY site_id,slot_key,role_key),'[]'),COALESCE(jsonb_agg(to_jsonb(r)ORDER BY site_id,slot_key,role_key),'[]')INTO actual,result FROM public.planning_requirements r WHERE private.agentis_planning_reference_scope_v1(site_id,NULL,true);
 IF actual IS DISTINCT FROM desired OR ctx IS DISTINCT FROM public.agentis_effective_permissions_v1()THEN RAISE EXCEPTION 'Enregistrement des besoins non confirmé' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('version',1,'complete',true,'user_id',auth.uid()::text,'rows',result);
END $$;
REVOKE ALL ON FUNCTION public.agentis_replace_planning_requirements_v1(jsonb,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agentis_replace_planning_requirements_v1(jsonb,jsonb)TO authenticated;

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(16,'01785fbc63ac8da37aea2bac37ac313de0e8a3cae8e6e1c040fca0ca1134e287');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 16,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('public.agentis_replace_planning_requirements_v1');
COMMIT;
