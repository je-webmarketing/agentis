-- OPTIONAL SQL equivalent of the Dashboard operations. Existing authorized Storage owner only.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$BEGIN
 IF current_setting('agentis.release_storage_policy_reviewed',true) IS DISTINCT FROM 'approved'
 OR current_database()<>'postgres' OR NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='storage'AND c.relname='objects'AND c.relowner=current_user::regrole)
 THEN RAISE EXCEPTION 'Existing authorized Storage owner required; no role escalation';END IF;
 IF EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage'AND tablename='objects')THEN RAISE EXCEPTION 'Policies not empty: no overwrite';END IF;
 IF (SELECT count(*) FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3 THEN RAISE EXCEPTION 'Private buckets required';END IF;
END $$;
CREATE POLICY agentis_files_select ON storage.objects FOR SELECT TO authenticated USING(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('view',name));
CREATE POLICY agentis_files_insert ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('create',name));
CREATE POLICY agentis_files_update ON storage.objects FOR UPDATE TO authenticated USING(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('edit',name))WITH CHECK(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('edit',name));
CREATE POLICY agentis_files_delete ON storage.objects FOR DELETE TO authenticated USING(bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('delete',name));
COMMIT;
