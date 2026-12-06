BEGIN;
SET LOCAL search_path=pg_catalog;
DO $managed_preflight$
DECLARE expected_database text := current_setting('agentis.release_database',true);
BEGIN
 IF current_setting('agentis.release_authorized',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_project_reviewed',true) IS DISTINCT FROM 'approved'
 OR private.agentis_release_recovery_ready_v1() IS DISTINCT FROM true
 OR current_setting('agentis.release_writers_frozen',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '7866bc12b27b39204552ad28d474c42686c424aebd7c21378a13ded41d96c57e'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 18<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>17
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=17 AND source_sha256='b096b4a251e3ff6e892425e7b793961ac6526e5e09a1e82951cde8f54482da02') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

DO $storage_functions$ DECLARE value jsonb; BEGIN
 FOR value IN SELECT * FROM jsonb_array_elements($native_functions$[{"name":"enforce_bucket_lifecycle_service_role","owner":"supabase_storage_admin","schema":"storage","definition_md5":"b4b21fec5ffef02e74e2477049138937","identity_arguments":""},{"name":"enforce_bucket_name_length","owner":"supabase_storage_admin","schema":"storage","definition_md5":"11b3bd509f6b254ec1cd859e712e8c78","identity_arguments":""},{"name":"enforce_versioning_status_transition","owner":"supabase_storage_admin","schema":"storage","definition_md5":"47dc86fbd138d125125250b28b31d7ff","identity_arguments":""},{"name":"foldername","owner":"supabase_storage_admin","schema":"storage","definition_md5":"93671af66e1fe108a56068ad4137d001","identity_arguments":"name text"},{"name":"protect_active_lifecycle_states","owner":"supabase_storage_admin","schema":"storage","definition_md5":"fce9d03398ec222c77feec887c25c384","identity_arguments":""},{"name":"protect_bucket_control_columns","owner":"supabase_storage_admin","schema":"storage","definition_md5":"7c31ae406e2f6281ead4009fff69fc68","identity_arguments":""},{"name":"protect_delete","owner":"supabase_storage_admin","schema":"storage","definition_md5":"4371ae544fb1ef704f9c5d42265ac324","identity_arguments":""},{"name":"update_updated_at_column","owner":"supabase_storage_admin","schema":"storage","definition_md5":"bfecc08a6034296258f0c3e10193076c","identity_arguments":""},{"name":"wake_lifecycle_state","owner":"supabase_storage_admin","schema":"storage","definition_md5":"326028b9d567ca2de47e9ecf67a4553b","identity_arguments":""}]$native_functions$::jsonb)LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='storage'AND p.proname=value->>'name'
 AND pg_get_function_identity_arguments(p.oid)=value->>'identity_arguments'
 AND pg_get_userbyid(p.proowner)=value->>'owner'
 AND md5(pg_get_functiondef(p.oid))=value->>'definition_md5')THEN
 RAISE EXCEPTION 'Native Storage protection changed: %',value->>'name';END IF;
 END LOOP;
END $storage_functions$;

DO $$DECLARE f record;BEGIN
 SELECT p.*,pg_get_userbyid(p.proowner) AS owner_name INTO STRICT f FROM pg_proc p WHERE p.oid=to_regprocedure('private.agentis_document_file_authorized_v1(text,text)');
 IF f.owner_name<>'postgres' OR NOT f.prosecdef OR f.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[]
 OR has_function_privilege('anon',f.oid,'EXECUTE') OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')THEN RAISE EXCEPTION 'Document helper security differs';END IF;
 IF md5(pg_get_functiondef(f.oid)) IS DISTINCT FROM (SELECT helper_md5 FROM private.agentis_deployment_recovery WHERE id=1)THEN RAISE EXCEPTION 'Helper body changed after review';END IF;
 IF EXISTS(SELECT 1 FROM aclexplode(COALESCE(f.proacl,acldefault('f',f.proowner)))WHERE grantee=0 AND privilege_type='EXECUTE')THEN RAISE EXCEPTION 'PUBLIC helper execute forbidden';END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='storage.objects'::regclass AND relrowsecurity)THEN RAISE EXCEPTION 'Storage RLS disabled';END IF;
 IF (SELECT count(*) FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3 THEN RAISE EXCEPTION 'Buckets must stay private';END IF;
 IF EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid IN('storage.objects'::regclass,'storage.buckets'::regclass)AND attacl IS NOT NULL AND cardinality(attacl)>0)THEN RAISE EXCEPTION 'Unreviewed Storage column grants';END IF;
END $$;
DO $$DECLARE v jsonb;digest text;r private.agentis_storage_rls_review;BEGIN
 PERFORM private.agentis_assert_storage_rls_boundary_v1();
 SELECT * INTO STRICT r FROM private.agentis_storage_rls_review WHERE id=1 AND strategy='platform_managed_rls'AND NOT native_acls_modified;
 v:=private.agentis_storage_security_inventory_v1();digest:=encode(sha256(convert_to(v::text,'UTF8')),'hex');
 IF r.inventory_sha256<>digest THEN RAISE EXCEPTION 'Storage SQL paths, roles or ACL inventory changed after review';END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolcanlogin AND rolname<>ALL(r.trusted_login_roles))THEN RAISE EXCEPTION 'Unreviewed login role';END IF;
END $$;
CREATE TEMP TABLE agentis_policy_reference(LIKE storage.objects) ON COMMIT DROP;
CREATE POLICY agentis_files_select ON pg_temp.agentis_policy_reference FOR SELECT TO authenticated USING(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('view',name));
CREATE POLICY agentis_files_insert ON pg_temp.agentis_policy_reference FOR INSERT TO authenticated WITH CHECK(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('create',name));
CREATE POLICY agentis_files_update ON pg_temp.agentis_policy_reference FOR UPDATE TO authenticated USING(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('edit',name))WITH CHECK(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('edit',name));
CREATE POLICY agentis_files_delete ON pg_temp.agentis_policy_reference FOR DELETE TO authenticated USING(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('delete',name));
DO $$DECLARE wanted jsonb;actual jsonb;BEGIN
 SELECT jsonb_agg(jsonb_build_object('policyname',policyname,'permissive',permissive,'roles',roles,'cmd',cmd,'qual',qual,'with_check',with_check)ORDER BY policyname) INTO wanted FROM pg_policies WHERE schemaname=pg_my_temp_schema()::regnamespace::text AND tablename='agentis_policy_reference';
 SELECT jsonb_agg(jsonb_build_object('policyname',policyname,'permissive',permissive,'roles',roles,'cmd',cmd,'qual',qual,'with_check',with_check)ORDER BY policyname) INTO actual FROM pg_policies WHERE schemaname='storage'AND tablename='objects';
 IF actual IS DISTINCT FROM wanted THEN RAISE EXCEPTION 'Exact four Storage policies not present (including UPDATE old/new checks)';END IF;
END $$;
UPDATE private.agentis_storage_rls_review SET verified_at=clock_timestamp(),verified_inventory_sha256=inventory_sha256,verified_policies_sha256=(SELECT encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(p)ORDER BY policyname),'[]')::text,'UTF8')),'hex')FROM pg_policies p WHERE schemaname='storage'AND tablename='objects') WHERE id=1 AND strategy='platform_managed_rls'AND NOT native_acls_modified;
INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(18,'7866bc12b27b39204552ad28d474c42686c424aebd7c21378a13ded41d96c57e');
COMMIT;
