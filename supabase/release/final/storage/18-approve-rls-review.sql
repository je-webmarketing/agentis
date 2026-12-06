BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$DECLARE v jsonb;digest text;trusted name[];api name[];BEGIN
 IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'
 OR current_setting('agentis.release_storage_rls_reviewed',true)IS DISTINCT FROM'approved'
 OR current_setting('agentis.release_storage_indirect_paths_reviewed',true)IS DISTINCT FROM'approved'
 OR current_setting('agentis.release_storage_login_roles_reviewed',true)IS DISTINCT FROM'approved'
 OR current_setting('agentis.release_storage_api_schemas_reviewed',true)IS DISTINCT FROM'approved'
 THEN RAISE EXCEPTION 'Explicit RLS strategy, indirect-path and login-role review required';END IF;
 PERFORM private.agentis_assert_storage_rls_boundary_v1();
 v:=private.agentis_storage_security_inventory_v1();digest:=encode(sha256(convert_to(v::text,'UTF8')),'hex');
 IF digest IS DISTINCT FROM current_setting('agentis.release_storage_inventory_sha256',true)THEN RAISE EXCEPTION 'Review digest differs';END IF;
 trusted:=string_to_array(current_setting('agentis.release_storage_trusted_login_roles',true),',')::name[];
 IF trusted IS NULL OR cardinality(trusted)=0 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolcanlogin AND rolname<>ALL(trusted))
 OR EXISTS(SELECT 1 FROM unnest(trusted)r WHERE r IN('anon','authenticated')OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=r AND rolcanlogin))
 THEN RAISE EXCEPTION 'Every login role must be explicitly identified as trusted, never ordinary/end-user';END IF;
 api:=string_to_array(current_setting('agentis.release_storage_exposed_api_schemas',true),',')::name[];
 IF api IS NULL OR cardinality(api)=0 OR EXISTS(SELECT 1 FROM unnest(api)n WHERE n NOT IN('public','graphql_public'))THEN RAISE EXCEPTION 'Only explicitly reviewed public/stock GraphQL API schemas supported; never expose native Storage/private/Auth schemas';END IF;
 INSERT INTO private.agentis_storage_rls_review(id,inventory_sha256,inventory,trusted_login_roles,exposed_api_schemas,strategy)
 VALUES(1,digest,v,trusted,api,'platform_managed_rls');
END $$;
COMMIT;
-- No ACL revoked, no role membership changed; reapproval requires a separate reviewed repair.
