-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 08/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/planning-security-v1.sql; SHA256 56ed17eab1772601b05e22b7476a6a3b83252f3a3f6afb12e38eba39df32114f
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '56ed17eab1772601b05e22b7476a6a3b83252f3a3f6afb12e38eba39df32114f'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 8<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>7
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=7 AND source_sha256='f4b17567a904e7bd0f6283bdb46926cb55c56739a493a6ad0bbba9454d7bd33f') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $guard$
DECLARE expected text[]:=ARRAY[
 'planning_journalier1','Authenticated users can update planning','Authenticated users can insert planning',
 'Authenticated users can delete planning','planning_insert_authenticated','planning_update_authenticated',
 'planning_delete_authenticated','planning_update_anon_test','planning_delete_anon_test',
 'Agent can read own planning','Super admin can read all planning','Responsable site can read site planning',
 'Responsable site can create site planning','Custom role can read scoped planning','Custom role scope restriction on planning'];
BEGIN
 IF current_database()<>current_setting('agentis.release_database',true) OR current_user<>'postgres' OR session_user<>'postgres' OR current_setting('agentis.release_planning_isolated_review',true) IS DISTINCT FROM 'approved'
 OR current_setting('server_version_num')::int/10000<>17 THEN
 RAISE EXCEPTION 'Reviewed PostgreSQL17 planning correction required'; END IF;
 IF to_regprocedure('public.agentis_effective_permissions_v1()') IS NULL
 OR to_regprocedure('private.agentis_require_active_planning_site_v1()') IS NULL THEN
 RAISE EXCEPTION 'Effective permissions and existing active-site protection required'; END IF;
 -- Permission-source protection is a dependency, not an assumption: a custom
 -- super_admin base must never rewrite its own effective permissions/scope.
 IF to_regprocedure('private.agentis_is_standard_super_admin_v1()') IS NULL
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public'AND tablename='security_roles'
 AND policyname='agentis_standard_admin_roles_fence_v1'AND permissive='RESTRICTIVE'
 AND qual='private.agentis_is_standard_super_admin_v1()'AND with_check='private.agentis_is_standard_super_admin_v1()')
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public'AND tablename='security_role_permissions'
 AND policyname='agentis_standard_admin_permissions_fence_v1'AND permissive='RESTRICTIVE'
 AND qual='private.agentis_is_standard_super_admin_v1()'AND with_check='private.agentis_is_standard_super_admin_v1()')THEN
 RAISE EXCEPTION 'Reviewed permission-source fences required before planning';END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.planning_journalier'::regclass AND relrowsecurity AND pg_get_userbyid(relowner)='postgres') THEN
 RAISE EXCEPTION 'Unexpected planning owner/RLS'; END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('anon','authenticated')AND(rolsuper OR rolbypassrls))
 OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname IN ('anon','authenticated')) THEN
 RAISE EXCEPTION 'Unexpected ordinary-role elevation/inheritance'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner))) a
 WHERE c.oid='public.planning_journalier'::regclass AND a.grantee=0)
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='public.planning_journalier'::regclass AND attacl IS NOT NULL AND cardinality(attacl)>0) THEN
 RAISE EXCEPTION 'PUBLIC/column ACL requires separate dependency review'; END IF;
 IF (SELECT count(*)FROM pg_policies WHERE schemaname='public'AND tablename='planning_journalier')<>15
 OR EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public'AND tablename='planning_journalier'AND NOT(policyname=ANY(expected))) THEN
 RAISE EXCEPTION 'Unknown planning policies: nothing replaced'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements($expected_policies$[{"policyname":"planning_journalier1","cmd":"INSERT","roles":["public"],"permissive":"PERMISSIVE","qual":null,"with_check":"true"},{"policyname":"Authenticated users can update planning","cmd":"UPDATE","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"true","with_check":"true"},{"policyname":"Authenticated users can insert planning","cmd":"INSERT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":null,"with_check":"true"},{"policyname":"Authenticated users can delete planning","cmd":"DELETE","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"true","with_check":null},{"policyname":"planning_insert_authenticated","cmd":"INSERT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":null,"with_check":"true"},{"policyname":"planning_update_authenticated","cmd":"UPDATE","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"true","with_check":"true"},{"policyname":"planning_delete_authenticated","cmd":"DELETE","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"true","with_check":null},{"policyname":"planning_update_anon_test","cmd":"UPDATE","roles":["anon"],"permissive":"PERMISSIVE","qual":"true","with_check":"true"},{"policyname":"planning_delete_anon_test","cmd":"DELETE","roles":["anon"],"permissive":"PERMISSIVE","qual":"true","with_check":null},{"policyname":"Agent can read own planning","cmd":"SELECT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"((private.current_user_role() = 'agent'::text) AND (agent_id = private.current_agent_id()))","with_check":null},{"policyname":"Super admin can read all planning","cmd":"SELECT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"(private.current_user_role() = 'super_admin'::text)","with_check":null},{"policyname":"Responsable site can read site planning","cmd":"SELECT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"((private.current_user_role() = 'responsable_site'::text) AND (site_id = private.current_site_id()))","with_check":null},{"policyname":"Responsable site can create site planning","cmd":"INSERT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":null,"with_check":"((private.current_user_role() = 'responsable_site'::text) AND (site_id = private.current_site_id()))"},{"policyname":"Custom role can read scoped planning","cmd":"SELECT","roles":["authenticated"],"permissive":"PERMISSIVE","qual":"(private.current_user_has_active_custom_role() AND (((agent_id IS NOT NULL) AND private.planning_visible_to_custom_scope(agent_id, site_id, service_id)) OR ((agent_id IS NULL) AND (est_poste_vacant = true) AND (agent_initial_id IS NOT NULL) AND private.planning_visible_to_custom_scope(agent_initial_id, site_id, service_id))))","with_check":null},{"policyname":"Custom role scope restriction on planning","cmd":"SELECT","roles":["authenticated"],"permissive":"RESTRICTIVE","qual":"((NOT private.current_user_has_active_custom_role()) OR (((agent_id IS NOT NULL) AND private.planning_visible_to_custom_scope(agent_id, site_id, service_id)) OR ((agent_id IS NULL) AND (est_poste_vacant = true) AND (agent_initial_id IS NOT NULL) AND private.planning_visible_to_custom_scope(agent_initial_id, site_id, service_id))))","with_check":null}]$expected_policies$::jsonb)e
 LEFT JOIN pg_policies p ON p.schemaname='public'AND p.tablename='planning_journalier'AND p.policyname=e->>'policyname'
 WHERE jsonb_build_object('policyname',p.policyname,'cmd',p.cmd,'roles',p.roles,'permissive',p.permissive,'qual',p.qual,'with_check',p.with_check)IS DISTINCT FROM e)THEN
 RAISE EXCEPTION 'Planning policy definitions differ from confirmed metadata';END IF;
 IF to_regprocedure('private.agentis_planning_authorized_v1(text,bigint,bigint,bigint,bigint,boolean)') IS NOT NULL
 OR to_regprocedure('private.agentis_guard_planning_write_v1()') IS NOT NULL
 OR to_regprocedure('private.agentis_planning_agent_scope_v1(bigint)') IS NOT NULL
 OR to_regprocedure('private.agentis_guard_candidate_membership_v1()') IS NOT NULL THEN
 RAISE EXCEPTION 'Existing authorization function: replacement not reviewed'; END IF;
END; $guard$;

-- SECURITY DEFINER reads Sites/Agents without trusting their caller-visible RLS.
-- It never accepts an actor/context argument and never changes data.
DO $candidate_source_acl$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.agent_affectations'::regclass AND relrowsecurity AND pg_get_userbyid(relowner)='postgres')
 OR EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner)))a
 WHERE c.oid='public.agent_affectations'::regclass AND a.grantee=0)
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='public.agent_affectations'::regclass AND attacl IS NOT NULL AND cardinality(attacl)>0)THEN
 RAISE EXCEPTION 'Candidate source ACL/RLS not reviewed';END IF;
END; $candidate_source_acl$;
-- Non-row privileges can bypass all row checks; no administrative ACL is changed.
REVOKE TRUNCATE,TRIGGER,REFERENCES,MAINTAIN ON public.agent_affectations FROM anon,authenticated;

CREATE FUNCTION private.agentis_planning_authorized_v1(
 action text,row_site_id bigint,row_service_id bigint,row_agent_id bigint,
 row_initial_agent_id bigint,row_vacant boolean)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE ctx jsonb; permission text; scope_type text; effective_agent bigint; effective_site bigint:=row_site_id;
 effective_service bigint:=row_service_id; structure bigint;
BEGIN
 permission:=CASE action WHEN 'select' THEN 'planning.view' WHEN 'insert' THEN 'planning.create'
 WHEN 'update' THEN 'planning.edit' WHEN 'delete' THEN 'planning.delete' ELSE NULL END;
 IF permission IS NULL THEN RETURN false; END IF;
 ctx:=public.agentis_effective_permissions_v1();
 IF ctx->'version' IS DISTINCT FROM '1'::jsonb OR ctx->'complete' IS DISTINCT FROM 'true'::jsonb
 OR jsonb_typeof(ctx->'permissions')IS DISTINCT FROM'array'OR jsonb_typeof(ctx->'scope')IS DISTINCT FROM'object'
 OR ctx->'active' IS DISTINCT FROM 'true'::jsonb OR ctx->>'user_id' IS DISTINCT FROM auth.uid()::text THEN
 RAISE EXCEPTION 'Invalid effective planning context' USING ERRCODE='42501'; END IF;
 IF NOT((ctx->'permissions') ? permission OR(ctx->'permissions') ? '*')THEN
  IF action<>'select'THEN RAISE EXCEPTION 'Planning write permission required' USING ERRCODE='42501';END IF;
  RETURN false;
 END IF;
 scope_type:=ctx->'scope'->>'type';
 effective_agent:=row_agent_id;
 -- Preserve existing custom self visibility for vacancies linked to the initial agent.
 IF effective_agent IS NULL AND row_vacant IS TRUE AND ctx->>'custom_role_id' IS NOT NULL THEN
 effective_agent:=row_initial_agent_id; END IF;
 -- Business decision confirmed: custom roles retain their primary-assignment fallback.
 IF ctx->>'custom_role_id' IS NOT NULL AND effective_agent IS NOT NULL
 AND ((scope_type IN ('structure','site')AND effective_site IS NULL)
 OR(scope_type='service'AND effective_service IS NULL))THEN
 SELECT COALESCE(effective_site,a.site_id),COALESCE(effective_service,a.service_id)
 INTO effective_site,effective_service FROM public.agents a WHERE a.id=effective_agent;
 END IF;
 CASE scope_type
 WHEN 'global' THEN RETURN true;
 WHEN 'structure' THEN
 SELECT s.structure_id INTO structure FROM public.sites s WHERE s.id=effective_site;
 RETURN COALESCE((ctx->'scope'->'structureIds') ? structure::text,false);
 WHEN 'site' THEN RETURN COALESCE((ctx->'scope'->'siteIds') ? effective_site::text,false);
 WHEN 'service' THEN RETURN COALESCE((ctx->'scope'->'serviceIds') ? effective_service::text,false);
 WHEN 'self' THEN RETURN COALESCE(ctx->'scope'->>'agentId'=effective_agent::text,false);
 ELSE RETURN false;
 END CASE;
 -- Scoped vacancies without an initial agent are authorized by explicit site/service/
 -- structure scope, as confirmed. Self still requires an actual own-agent link.
END; $body$;
ALTER FUNCTION private.agentis_planning_authorized_v1(text,bigint,bigint,bigint,bigint,boolean) OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_planning_authorized_v1(text,bigint,bigint,bigint,bigint,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_planning_authorized_v1(text,bigint,bigint,bigint,bigint,boolean) TO authenticated;

REVOKE ALL ON TABLE public.planning_journalier FROM anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE public.planning_journalier TO authenticated;
DO $sequence$
DECLARE target regclass;
BEGIN
 target:=pg_get_serial_sequence('public.planning_journalier','id')::regclass;
 IF target IS NULL THEN RAISE EXCEPTION 'Planning identity sequence missing'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('s',c.relowner))) a
 WHERE c.oid=target AND a.grantee=0)THEN RAISE EXCEPTION 'PUBLIC sequence ACL not reviewed'; END IF;
 EXECUTE format('REVOKE ALL ON SEQUENCE %s FROM anon,authenticated',target);
 EXECUTE format('GRANT USAGE ON SEQUENCE %s TO authenticated',target);
END; $sequence$;
DO $policies$
DECLARE r record; action text; command text; expression text;
BEGIN
 -- Exact inventory was checked above. Drop all overlapping permissive/restrictive
 -- policies together; removing only anon names would leave PUBLIC INSERT true.
 FOR r IN SELECT policyname FROM pg_policies WHERE schemaname='public'AND tablename='planning_journalier' LOOP
 EXECUTE format('DROP POLICY %I ON public.planning_journalier',r.policyname); END LOOP;
 FOREACH action IN ARRAY ARRAY['select','insert','update','delete']LOOP
 command:=upper(action);
 expression:=format('private.agentis_planning_authorized_v1(%L,site_id,service_id,agent_id,agent_initial_id,est_poste_vacant)',action);
 EXECUTE format('CREATE POLICY %I ON public.planning_journalier AS PERMISSIVE FOR %s TO authenticated %s',
 'planning_'||action||'_authorized',command,
 CASE action WHEN 'insert'THEN'WITH CHECK ('||expression||')'
 WHEN'update'THEN'USING ('||expression||') WITH CHECK ('||expression||')'
 ELSE'USING ('||expression||')'END);
 EXECUTE format('CREATE POLICY %I ON public.planning_journalier AS RESTRICTIVE FOR %s TO authenticated %s',
 'planning_'||action||'_fence',command,
 CASE action WHEN 'insert'THEN'WITH CHECK ('||expression||')'
 WHEN'update'THEN'USING ('||expression||') WITH CHECK ('||expression||')'
 ELSE'USING ('||expression||')'END);
 END LOOP;
END; $policies$;

-- Internal candidate membership: primary OR active additional allocation.
-- No est_polyvalent exception. Permission remains checked by the row authorizer.
CREATE FUNCTION private.agentis_planning_agent_scope_v1(candidate_agent bigint)RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $candidate$
DECLARE ctx jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 RETURN EXISTS(SELECT 1 FROM public.agents a WHERE a.id=candidate_agent AND a.statut='Actif'AND(
 ((a.site_id IS NULL OR EXISTS(SELECT 1 FROM public.sites s WHERE s.id=a.site_id AND s.actif))
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id))IS TRUE)
 OR EXISTS(SELECT 1 FROM public.agent_affectations aa WHERE aa.agent_id=a.id AND aa.actif
 AND(aa.site_id IS NULL OR EXISTS(SELECT 1 FROM public.sites s WHERE s.id=aa.site_id AND s.actif))
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',aa.site_id,'service_id',aa.service_id))IS TRUE)));
END; $candidate$;
ALTER FUNCTION private.agentis_planning_agent_scope_v1(bigint)OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_planning_agent_scope_v1(bigint)FROM PUBLIC,anon,authenticated;

-- Defense for writes issued inside a privileged function: RLS alone can be bypassed
-- by its owner. Always check the current user and both row states, including metadata edits.
CREATE FUNCTION private.agentis_guard_planning_write_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $write$
BEGIN
 IF TG_OP IN ('UPDATE','DELETE') THEN
  IF NOT private.agentis_planning_authorized_v1(lower(TG_OP),OLD.site_id,OLD.service_id,OLD.agent_id,OLD.agent_initial_id,OLD.est_poste_vacant) THEN
   RAISE EXCEPTION 'Planning source permission/scope refused' USING ERRCODE='42501'; END IF;
 END IF;
 IF TG_OP IN ('INSERT','UPDATE') THEN
  IF NOT private.agentis_planning_authorized_v1(lower(TG_OP),NEW.site_id,NEW.service_id,NEW.agent_id,NEW.agent_initial_id,NEW.est_poste_vacant) THEN
   RAISE EXCEPTION 'Planning destination permission/scope refused' USING ERRCODE='42501'; END IF;
 END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.agent_id IS NOT NULL AND NOT private.agentis_planning_agent_scope_v1(NEW.agent_id)THEN
   RAISE EXCEPTION 'Agent outside authorized candidates' USING ERRCODE='42501';END IF;
 ELSIF TG_OP='UPDATE'THEN
  IF NEW.agent_id IS NOT NULL AND NEW.agent_id IS DISTINCT FROM OLD.agent_id
   AND NOT private.agentis_planning_agent_scope_v1(NEW.agent_id)THEN
   RAISE EXCEPTION 'Replacement agent outside authorized candidates' USING ERRCODE='42501';END IF;
 END IF;
 IF TG_OP='UPDATE' THEN
  IF NEW.id IS DISTINCT FROM OLD.id THEN RAISE EXCEPTION 'Planning identifier is immutable' USING ERRCODE='42501'; END IF;
 END IF;
 IF TG_OP='DELETE'THEN RETURN OLD;END IF;RETURN NEW;
END; $write$;
ALTER FUNCTION private.agentis_guard_planning_write_v1() OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_guard_planning_write_v1() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_planning_authorization_v1 BEFORE INSERT OR UPDATE OR DELETE ON public.planning_journalier
FOR EACH ROW EXECUTE FUNCTION private.agentis_guard_planning_write_v1();
-- Match the existing professional service: the current primary attachment must
-- already be within scope before creating/reactivating a candidate membership.
-- Otherwise an extra Agents.edit right could manufacture a planning candidate.
CREATE FUNCTION private.agentis_guard_candidate_membership_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $membership$
DECLARE ctx jsonb; principal jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF NOT((ctx->'permissions') ? 'agents.edit'OR(ctx->'permissions') ? '*')THEN
 RAISE EXCEPTION 'Professional edit permission required' USING ERRCODE='42501';END IF;
 IF TG_OP='UPDATE'THEN
  IF private.agentis_planning_row_scope_v2(ctx,to_jsonb(OLD))IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Candidate membership source outside scope' USING ERRCODE='42501';END IF;
 END IF;
 IF private.agentis_planning_row_scope_v2(ctx,to_jsonb(NEW))IS DISTINCT FROM true THEN
 RAISE EXCEPTION 'Candidate membership destination outside scope' USING ERRCODE='42501';END IF;
 IF TG_OP='INSERT'THEN
  SELECT jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id)INTO principal FROM public.agents a WHERE a.id=NEW.agent_id;
 ELSIF NEW.agent_id IS DISTINCT FROM OLD.agent_id OR(NEW.actif AND NOT OLD.actif)THEN
  SELECT jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id)INTO principal FROM public.agents a WHERE a.id=NEW.agent_id;
 ELSE RETURN NEW;
 END IF;
 IF private.agentis_planning_row_scope_v2(ctx,principal)IS DISTINCT FROM true THEN
 RAISE EXCEPTION 'Cannot manufacture an out-of-scope candidate membership' USING ERRCODE='42501';END IF;
 RETURN NEW;
END; $membership$;
ALTER FUNCTION private.agentis_guard_candidate_membership_v1()OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_guard_candidate_membership_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_planning_candidate_membership_v1 BEFORE INSERT OR UPDATE ON public.agent_affectations
FOR EACH ROW EXECUTE FUNCTION private.agentis_guard_candidate_membership_v1();

DO $verify$
DECLARE p text;
BEGIN
 FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER','REFERENCES','MAINTAIN']LOOP
 IF has_table_privilege('anon','public.planning_journalier',p)THEN RAISE EXCEPTION 'Residual anonymous planning privilege: %',p;END IF;END LOOP;
 FOREACH p IN ARRAY ARRAY['TRUNCATE','TRIGGER','REFERENCES','MAINTAIN']LOOP
 IF has_table_privilege('authenticated','public.planning_journalier',p)THEN RAISE EXCEPTION 'Residual non-RLS planning privilege: %',p;END IF;END LOOP;
END; $verify$;

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(8,'56ed17eab1772601b05e22b7476a6a3b83252f3a3f6afb12e38eba39df32114f');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 8,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_guard_candidate_membership_v1','private.agentis_guard_planning_write_v1','private.agentis_planning_agent_scope_v1','private.agentis_planning_authorized_v1');
COMMIT;
