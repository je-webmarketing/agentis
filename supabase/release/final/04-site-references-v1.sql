-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 04/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/site-references-v1.sql; SHA256 f4c7b336b1ced225f82bc201e63d7fd21a578e35695699cbc3f39ea019f5d6ea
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'f4c7b336b1ced225f82bc201e63d7fd21a578e35695699cbc3f39ea019f5d6ea'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 4<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>3
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=3 AND source_sha256='79ca122eaab606f076ab064f992a30daad3577052e9d9dc02018405d7784a1bf') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $guard$
DECLARE t text; col text;
BEGIN
 IF current_setting('agentis.release_sites_business_metadata_reviewed',true) IS DISTINCT FROM 'approved'
    OR current_setting('agentis.release_sites_isolated_review',true) IS DISTINCT FROM 'approved'
    OR current_user<>'postgres' THEN RAISE EXCEPTION 'Schéma métier Sites non revu'; END IF;
 IF to_regprocedure('public.agentis_site_references_v1()') IS NOT NULL THEN
   RAISE EXCEPTION 'RPC références existante : remplacement inconnu refusé'; END IF;
 FOR t,col IN SELECT * FROM (VALUES ('agents','id'),('agents','site_id'),('agents','service_id'),
   ('agent_affectations','agent_id'),('agent_affectations','site_id'),('agent_affectations','service_id'),
   ('planning_journalier','agent_id'),('planning_journalier','site_id'),('planning_journalier','service_id')) v(t,c) LOOP
   IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name=t AND column_name=col) THEN
     RAISE EXCEPTION 'Colonne métier non confirmée/absente : %.%',t,col; END IF;
   IF NOT has_table_privilege('postgres',to_regclass('public.'||t),'SELECT') THEN RAISE EXCEPTION 'Lecture complète non démontrée : %',t; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='postgres' AND rolbypassrls AND NOT rolsuper) THEN
   RAISE EXCEPTION 'Propriétaire lecteur non conforme'; END IF;
END; $guard$;
CREATE FUNCTION public.agentis_site_references_v1() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $references$
DECLARE ctx jsonb; projected jsonb; scope_type text;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF ctx->'version' IS DISTINCT FROM '1'::jsonb OR ctx->'complete' IS DISTINCT FROM 'true'::jsonb
    OR ctx->'active' IS DISTINCT FROM 'true'::jsonb OR ctx->>'user_id' IS DISTINCT FROM auth.uid()::text THEN
   RAISE EXCEPTION 'Contexte de références invalide' USING ERRCODE='42501'; END IF;
 IF NOT ((ctx->'permissions') ? 'sites.view' OR (ctx->'permissions') ? '*'
     OR (ctx->>'custom_role_id' IS NULL AND ctx->>'role' IN ('chef_service','agent'))) THEN
   RAISE EXCEPTION 'Permission de références refusée' USING ERRCODE='42501'; END IF;
 scope_type:=ctx->'scope'->>'type';
 IF scope_type NOT IN ('global','structure','site','service','self') THEN
   RAISE EXCEPTION 'Périmètre non vérifiable' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',s.id::text,'nom',s.nom,'actif',s.actif,
   'structure_id',s.structure_id::text) ORDER BY s.id),'[]'::jsonb) INTO projected
 FROM public.sites s WHERE
  scope_type='global'
  OR (scope_type='structure' AND (ctx->'scope'->'structureIds') ? s.structure_id::text)
  OR (scope_type='site' AND (ctx->'scope'->'siteIds') ? s.id::text)
  OR (scope_type='service' AND (
    EXISTS(SELECT 1 FROM public.agents a WHERE a.site_id=s.id AND (ctx->'scope'->'serviceIds') ? a.service_id::text)
    OR EXISTS(SELECT 1 FROM public.agent_affectations a WHERE a.site_id=s.id AND (ctx->'scope'->'serviceIds') ? a.service_id::text)
    OR EXISTS(SELECT 1 FROM public.planning_journalier p WHERE p.site_id=s.id AND (ctx->'scope'->'serviceIds') ? p.service_id::text)))
  OR (scope_type='self' AND (
    EXISTS(SELECT 1 FROM public.agents a WHERE a.site_id=s.id AND a.id::text=ctx->'scope'->>'agentId')
    OR EXISTS(SELECT 1 FROM public.agent_affectations a WHERE a.site_id=s.id AND a.agent_id::text=ctx->'scope'->>'agentId')
    OR EXISTS(SELECT 1 FROM public.planning_journalier p WHERE p.site_id=s.id AND p.agent_id::text=ctx->'scope'->>'agentId')));
 -- Pas de filtre actif ou date : conserver les références d'historique.
 RETURN jsonb_build_object('version',1,'complete',true,'user_id',auth.uid()::text,'sites',projected);
END; $references$;
ALTER FUNCTION public.agentis_site_references_v1() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agentis_site_references_v1() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agentis_site_references_v1() TO authenticated;
-- Projection minimale même si le propriétaire contourne RLS. Aucun droit de catalogue
-- complet ou d'écriture n'est accordé à agent/chef_service par cette RPC zéro argument.

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(4,'f4c7b336b1ced225f82bc201e63d7fd21a578e35695699cbc3f39ea019f5d6ea');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 4,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('public.agentis_site_references_v1');
COMMIT;
