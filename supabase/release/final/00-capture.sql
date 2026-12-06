-- Manual operator only. Captures DEFINITIONS, not business rows or password verifiers.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$BEGIN
 IF current_database()<>'postgres' OR current_user<>'postgres' OR session_user<>'postgres'
 OR current_setting('server_version_num')::int<>170006
 OR current_setting('agentis.release_capture_authorized',true) IS DISTINCT FROM 'approved'
 OR current_setting('agentis.release_project_reviewed',true) IS DISTINCT FROM 'approved'
 THEN RAISE EXCEPTION 'Explicit capture approval, correct project and reviewed operator required';END IF;
 IF to_regclass('private.agentis_deployment_recovery')IS NOT NULL THEN RAISE EXCEPTION 'Existing recovery record: no overwrite';END IF;
END $$;
CREATE TABLE private.agentis_deployment_recovery(
 id int PRIMARY KEY CHECK(id=1),snapshot jsonb NOT NULL,snapshot_sha256 text NOT NULL,
 captured_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 snapshot_exported boolean NOT NULL DEFAULT false,mode text,
 test_data_loss_accepted boolean NOT NULL DEFAULT false,
 frozen boolean NOT NULL DEFAULT false,contained boolean NOT NULL DEFAULT false,
 application_ready boolean NOT NULL DEFAULT false,helper_md5 text);
CREATE TABLE private.agentis_deployment_safe_functions(
 stage int NOT NULL,signature text NOT NULL,definition text NOT NULL,definition_md5 text NOT NULL,
 owner_name name NOT NULL,acl text NOT NULL,PRIMARY KEY(stage,signature));
REVOKE ALL ON private.agentis_deployment_recovery,private.agentis_deployment_safe_functions FROM PUBLIC,anon,authenticated,service_role;
ALTER TABLE private.agentis_deployment_recovery ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.agentis_deployment_safe_functions ENABLE ROW LEVEL SECURITY;
INSERT INTO private.agentis_deployment_recovery(id,snapshot,snapshot_sha256)
SELECT 1,s,encode(sha256(convert_to(s::text,'UTF8')),'hex')FROM(SELECT jsonb_build_object(
 'database',current_database(),'version',current_setting('server_version_num'),
 'functions',(SELECT COALESCE(jsonb_agg(jsonb_build_object('signature',p.oid::regprocedure::text,'owner',pg_get_userbyid(p.proowner),'acl',p.proacl::text,'definition',pg_get_functiondef(p.oid))ORDER BY p.oid::regprocedure::text),'[]')FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN('public','private')AND p.prokind='f'AND p.proname NOT LIKE 'agentis_deployment_%'),
 'relations',(SELECT COALESCE(jsonb_agg(jsonb_build_object('schema',n.nspname,'name',c.relname,'owner',pg_get_userbyid(c.relowner),'acl',c.relacl::text,'rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity)ORDER BY n.nspname,c.relname),'[]')FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN('public','private','storage')AND c.relkind IN('r','p','S')AND c.relname NOT LIKE 'agentis_deployment_%'),
 'columns',(SELECT COALESCE(jsonb_agg(jsonb_build_object('relation',a.attrelid::regclass::text,'name',a.attname,'type',format_type(a.atttypid,a.atttypmod),'not_null',a.attnotnull,'acl',a.attacl::text,'default',pg_get_expr(d.adbin,d.adrelid))ORDER BY a.attrelid::regclass::text,a.attnum),'[]')FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE n.nspname IN('public','private','storage')AND a.attnum>0 AND NOT a.attisdropped AND c.relname NOT LIKE 'agentis_deployment_%'),
 'constraints',(SELECT COALESCE(jsonb_agg(jsonb_build_object('relation',c.conrelid::regclass::text,'name',c.conname,'definition',pg_get_constraintdef(c.oid))ORDER BY c.conrelid::regclass::text,c.conname),'[]')FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace WHERE n.nspname IN('public','private','storage')AND c.conrelid<>0),
 'triggers',(SELECT COALESCE(jsonb_agg(jsonb_build_object('relation',t.tgrelid::regclass::text,'name',t.tgname,'definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled)ORDER BY t.tgrelid::regclass::text,t.tgname),'[]')FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN('public','private','storage')AND NOT t.tgisinternal),
 'policies',(SELECT COALESCE(jsonb_agg(to_jsonb(p)ORDER BY schemaname,tablename,policyname),'[]')FROM pg_policies p WHERE schemaname IN('public','storage')),
 'storage_policies',(SELECT COALESCE(jsonb_agg(to_jsonb(p)ORDER BY policyname),'[]')FROM pg_policies p WHERE schemaname='storage'AND tablename='objects'),
 'schema_acl',(SELECT jsonb_build_object('owner',pg_get_userbyid(nspowner),'acl',nspacl::text,'authenticated_usage',has_schema_privilege('authenticated',oid,'USAGE'),'service_role_usage',has_schema_privilege('service_role',oid,'USAGE'))FROM pg_namespace WHERE nspname='public')
)AS s)x;
CREATE FUNCTION private.agentis_release_recovery_ready_v1()RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT COALESCE((SELECT frozen AND NOT contained AND snapshot_exported
 AND snapshot_sha256=current_setting('agentis.release_snapshot_sha256',true)
 AND ((mode='restored' AND current_setting('agentis.release_backup_restored',true)='approved')
 OR(mode='targeted_test_data' AND test_data_loss_accepted
 AND current_setting('agentis.release_targeted_recovery_approved',true)='approved'))
 FROM private.agentis_deployment_recovery WHERE id=1),false)
$$;
REVOKE ALL ON FUNCTION private.agentis_release_recovery_ready_v1()FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
-- Export this result to the encrypted backup location before approving a strategy.
SELECT snapshot_sha256,snapshot FROM private.agentis_deployment_recovery WHERE id=1;
