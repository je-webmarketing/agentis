-- External producer shutdown and Storage default-deny must already be effective.
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='5s';
DO $$DECLARE r record;BEGIN
 IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'
 OR current_setting('agentis.release_external_producers_stopped',true)IS DISTINCT FROM'approved'
 OR current_setting('agentis.release_project_reviewed',true)IS DISTINCT FROM'approved'
 THEN RAISE EXCEPTION 'Stop application/admin writers, schedules and integrations first';END IF;
 IF NOT EXISTS(SELECT 1 FROM private.agentis_deployment_recovery WHERE id=1 AND snapshot_exported AND mode IN('restored','targeted_test_data'))THEN RAISE EXCEPTION 'Approved recovery record missing';END IF;
 IF EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage'AND tablename='objects')
 OR NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='storage.objects'::regclass AND relrowsecurity)
 OR(SELECT count(*)FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3
 THEN RAISE EXCEPTION 'Dashboard must first make buckets private and remove the reviewed old policies';END IF;
 -- Preserve ONLY already-effective schema access for nonordinary system/operator roles.
 FOR r IN SELECT rolname FROM pg_roles WHERE rolname NOT IN('anon','authenticated','service_role','postgres')AND has_schema_privilege(oid,'public','USAGE')LOOP
  EXECUTE format('GRANT USAGE ON SCHEMA public TO %I',r.rolname);
 END LOOP;
 FOR r IN SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public'AND c.relkind IN('r','p')ORDER BY c.oid LOOP
  EXECUTE format('LOCK TABLE public.%I IN ACCESS EXCLUSIVE MODE NOWAIT',r.relname);
 END LOOP;
END $$;
REVOKE USAGE ON SCHEMA public FROM PUBLIC,anon,authenticated,service_role;
DO $$BEGIN
 IF has_schema_privilege('anon','public','USAGE')OR has_schema_privilege('authenticated','public','USAGE')OR has_schema_privilege('service_role','public','USAGE')THEN RAISE EXCEPTION 'Ordinary API access not frozen';END IF;
END $$;
UPDATE private.agentis_deployment_recovery SET frozen=true,contained=false,application_ready=false WHERE id=1;
COMMIT;
-- This denies ordinary Data API access; it does NOT stop privileged external producers.
