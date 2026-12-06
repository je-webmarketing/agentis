BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$BEGIN
 IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'
 OR current_setting('agentis.release_application_checks_passed',true)IS DISTINCT FROM'approved'
 OR current_setting('agentis.release_privileged_producers_reviewed',true)IS DISTINCT FROM'approved'
 OR NOT EXISTS(SELECT 1 FROM private.agentis_deployment_recovery WHERE id=1 AND frozen AND NOT contained)
 OR(SELECT count(*)FROM private.agentis_release_steps)<>18
 OR NOT EXISTS(SELECT 1 FROM private.agentis_deployment_recovery WHERE id=1 AND snapshot->'schema_acl'->>'authenticated_usage'='true')
 THEN RAISE EXCEPTION 'All receipts, original authenticated usage and compatible application checks required';END IF;
 IF has_schema_privilege('anon','public','USAGE')THEN RAISE EXCEPTION 'Anonymous schema access must stay closed';END IF;
 IF(SELECT count(*)FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3 THEN RAISE EXCEPTION 'Private buckets required';END IF;
END $$;
DO $$DECLARE v jsonb;BEGIN
 PERFORM private.agentis_assert_storage_rls_boundary_v1();
 v:=private.agentis_storage_security_inventory_v1();
 IF NOT EXISTS(SELECT 1 FROM private.agentis_storage_rls_review WHERE id=1 AND strategy='platform_managed_rls'AND NOT native_acls_modified AND verified_at IS NOT NULL AND verified_inventory_sha256=inventory_sha256 AND verified_policies_sha256=(SELECT encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(p)ORDER BY policyname),'[]')::text,'UTF8')),'hex')FROM pg_policies p WHERE schemaname='storage'AND tablename='objects') AND inventory_sha256=encode(sha256(convert_to(v::text,'UTF8')),'hex'))THEN RAISE EXCEPTION 'Storage RLS strategy receipt absent or SQL/login inventory changed';END IF;
END $$;
GRANT USAGE ON SCHEMA public TO authenticated;
DO $$BEGIN IF EXISTS(SELECT 1 FROM private.agentis_deployment_recovery WHERE id=1 AND snapshot->'schema_acl'->>'service_role_usage'='true')THEN GRANT USAGE ON SCHEMA public TO service_role;END IF;END $$;
UPDATE private.agentis_deployment_recovery SET frozen=false,application_ready=true WHERE id=1;
COMMIT;
-- Re-enable the application edge ONLY after this transaction succeeds.
