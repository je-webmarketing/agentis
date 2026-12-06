-- Included transactionally by 18a. Catalog metadata only; no native ACL writes.
DO $$BEGIN
 IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'
 OR current_setting('agentis.release_storage_review',true)IS DISTINCT FROM'approved'
 OR(SELECT count(*)FROM private.agentis_release_steps)<>17 THEN RAISE EXCEPTION 'Reviewed stage17 operator required';END IF;
END $$;
CREATE TABLE private.agentis_storage_rls_review(
 id int PRIMARY KEY CHECK(id=1),inventory_sha256 text NOT NULL,inventory jsonb NOT NULL,
 trusted_login_roles name[]NOT NULL,exposed_api_schemas name[]NOT NULL,reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 strategy text NOT NULL CHECK(strategy='platform_managed_rls'),
 native_acls_modified boolean NOT NULL DEFAULT false CHECK(NOT native_acls_modified),
 verified_at timestamptz,verified_inventory_sha256 text,verified_policies_sha256 text);
ALTER TABLE private.agentis_storage_rls_review ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.agentis_storage_rls_review FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION private.agentis_storage_security_inventory_v1()RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $inventory$
 WITH RECURSIVE storage_views(oid)AS(
  SELECT oid FROM pg_class WHERE oid IN('storage.objects'::regclass,'storage.buckets'::regclass)
  UNION
  SELECT r.ev_class FROM storage_views s JOIN pg_depend d ON d.refclassid='pg_class'::regclass AND d.refobjid=s.oid
  JOIN pg_rewrite r ON d.classid='pg_rewrite'::regclass AND r.oid=d.objid
 ),routines AS(
 SELECT p.oid,p.oid::regprocedure::text AS signature,n.nspname AS schema_name,
 pg_get_userbyid(p.proowner)AS owner_name,p.prosecdef,l.lanname AS language_name,
 p.proconfig,p.prosrc,
 EXISTS(SELECT 1 FROM unnest(p.proconfig)cfg WHERE cfg~*'^(request\.jwt\.|role=|session_authorization=|row_security=)')AS session_configuration,
 encode(sha256(convert_to(pg_get_functiondef(p.oid),'UTF8')),'hex')AS definition_sha256,
 (n.nspname='public'OR has_schema_privilege('anon',n.oid,'USAGE'))AND has_function_privilege('anon',p.oid,'EXECUTE')AS anon_callable,
 (n.nspname='public'OR has_schema_privilege('authenticated',n.oid,'USAGE'))AND has_function_privilege('authenticated',p.oid,'EXECUTE')AS auth_callable,
 EXISTS(SELECT 1 FROM private.agentis_deployment_safe_functions v WHERE v.signature=p.oid::regprocedure::text AND v.definition_md5=md5(pg_get_functiondef(p.oid)))
 OR(p.oid=to_regprocedure('private.agentis_document_file_authorized_v1(text,text)')AND md5(pg_get_functiondef(p.oid))=(SELECT helper_md5 FROM private.agentis_deployment_recovery WHERE id=1))AS sealed
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_language l ON l.oid=p.prolang
 WHERE n.nspname IN('public','private','graphql_public','storage')AND p.prokind IN('f','p')
 )
 SELECT jsonb_build_object(
 'ordinary_roles',(SELECT jsonb_agg(jsonb_build_object('name',rolname,'login',rolcanlogin,'super',rolsuper,'bypass',rolbypassrls,'create_role',rolcreaterole,'create_db',rolcreatedb,'replication',rolreplication,'memberships',(SELECT COALESCE(jsonb_agg(pg_get_userbyid(roleid)ORDER BY roleid),'[]')FROM pg_auth_members WHERE member=r.oid))ORDER BY rolname)FROM pg_roles r WHERE rolname IN('anon','authenticated')),
 'login_roles',(SELECT jsonb_agg(jsonb_build_object('name',rolname,'super',rolsuper,'bypass',rolbypassrls,'inherit',rolinherit,'connect',has_database_privilege(oid,current_database(),'CONNECT'),'memberships',(SELECT COALESCE(jsonb_agg(jsonb_build_object('role',pg_get_userbyid(roleid),'set',set_option,'inherit',inherit_option)ORDER BY roleid),'[]')FROM pg_auth_members WHERE member=r.oid))ORDER BY rolname)FROM pg_roles r WHERE rolcanlogin),
 'acl',(SELECT jsonb_agg(jsonb_build_object('table',c.relname,'grantee',CASE WHEN a.grantee=0 THEN'PUBLIC'ELSE pg_get_userbyid(a.grantee)END,'grantor',pg_get_userbyid(a.grantor),'privilege',a.privilege_type,'grantable',a.is_grantable)ORDER BY c.relname,a.grantee,a.grantor,a.privilege_type)FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner)))a WHERE c.oid IN('storage.objects'::regclass,'storage.buckets'::regclass)),
 'column_acl',(SELECT COALESCE(jsonb_agg(jsonb_build_object('table',c.relname,'column',a.attname,'acl',a.attacl::text)ORDER BY c.relname,a.attnum),'[]')FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid WHERE a.attrelid IN('storage.objects'::regclass,'storage.buckets'::regclass)AND a.attacl IS NOT NULL AND cardinality(a.attacl)>0),
 'views',(SELECT COALESCE(jsonb_agg(jsonb_build_object('name',c.oid::regclass::text,'owner',pg_get_userbyid(c.relowner),'options',c.reloptions,'anon_select',has_table_privilege('anon',c.oid,'SELECT'),'auth_select',has_table_privilege('authenticated',c.oid,'SELECT'),'definition_sha256',encode(sha256(convert_to(pg_get_viewdef(c.oid,true),'UTF8')),'hex'))ORDER BY c.oid::regclass::text),'[]')FROM storage_views v JOIN pg_class c ON c.oid=v.oid WHERE c.relkind IN('v','m')),
 'routines',(SELECT COALESCE(jsonb_agg(jsonb_build_object('signature',signature,'schema',schema_name,'owner',owner_name,'security_definer',prosecdef,'language',language_name,'configuration',ARRAY(SELECT cfg FROM unnest(proconfig)cfg WHERE cfg LIKE 'search_path=%'),'configuration_sha256',encode(sha256(convert_to(COALESCE(to_jsonb(proconfig)::text,'null'),'UTF8')),'hex'),'session_configuration',session_configuration,'definition_sha256',definition_sha256,'anon_callable',anon_callable,'authenticated_callable',auth_callable,'sealed',sealed,
 'storage_reference',(prosrc~*'"?storage"?[[:space:]]*\.' OR(EXISTS(SELECT 1 FROM unnest(proconfig)cfg WHERE cfg LIKE 'search_path=%'AND cfg~*'\mstorage\M')AND prosrc~*'\m(objects|buckets)\M')),
 'dynamic_sql',prosrc~*'\mEXECUTE\M',
 'session_config',prosrc~*'(set_config|\mSET[[:space:]]+(ROLE|SESSION))',
 'external_sql',prosrc~*'(dblink|postgres_fdw|lo_export|pg_read_file|pg_write_file|COPY[[:space:]].*PROGRAM)')ORDER BY signature),'[]')FROM routines),
 'api_schema_settings',(SELECT COALESCE(jsonb_agg(jsonb_build_object('role',CASE WHEN setrole=0 THEN'ALL'ELSE pg_get_userbyid(setrole)END,'setting',cfg)ORDER BY setrole,cfg),'[]')FROM pg_db_role_setting d CROSS JOIN LATERAL unnest(d.setconfig)cfg WHERE(d.setdatabase=0 OR d.setdatabase=(SELECT oid FROM pg_database WHERE datname=current_database()))AND cfg LIKE 'pgrst.db_schemas=%'),
 'function_dependencies',(SELECT COALESCE(jsonb_agg(jsonb_build_object('caller',p.oid::regprocedure::text,'callee',q.oid::regprocedure::text)ORDER BY p.oid::regprocedure::text,q.oid::regprocedure::text),'[]')FROM pg_depend d JOIN pg_proc p ON d.classid='pg_proc'::regclass AND p.oid=d.objid JOIN pg_proc q ON d.refclassid='pg_proc'::regclass AND q.oid=d.refobjid JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN('public','private','graphql_public','storage'))
 )
$inventory$;
REVOKE ALL ON FUNCTION private.agentis_storage_security_inventory_v1()FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION private.agentis_assert_storage_rls_boundary_v1()RETURNS void
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $boundary$
DECLARE r record;t regclass;p text;v jsonb;x jsonb;
BEGIN
 FOR r IN SELECT * FROM pg_roles WHERE rolname IN('anon','authenticated')LOOP
  IF r.rolcanlogin OR r.rolsuper OR r.rolbypassrls OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication
  OR EXISTS(SELECT 1 FROM pg_auth_members WHERE member=r.oid)
  THEN RAISE EXCEPTION 'Ordinary role can login, elevate or inherit: %',r.rolname;END IF;
  IF has_database_privilege(r.oid,current_database(),'CREATE')OR has_schema_privilege(r.oid,'storage','CREATE')OR has_schema_privilege(r.oid,'private','CREATE')OR has_schema_privilege(r.oid,'public','CREATE')THEN RAISE EXCEPTION 'Ordinary schema CREATE forbidden';END IF;
  FOREACH t IN ARRAY ARRAY['storage.objects'::regclass,'storage.buckets'::regclass]LOOP
   IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=t AND relrowsecurity AND relowner<>r.oid AND pg_get_userbyid(relowner)='supabase_storage_admin')THEN RAISE EXCEPTION 'Storage RLS disabled or ordinary owner';END IF;
   FOREACH p IN ARRAY ARRAY['TRUNCATE','TRIGGER','REFERENCES','MAINTAIN']LOOP
    IF has_table_privilege(r.oid,t,p)THEN RAISE EXCEPTION 'Residual non-RLS privilege % on % for %',p,t,r.rolname;END IF;
   END LOOP;
   FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE']LOOP
    IF has_table_privilege(r.oid,t,p||' WITH GRANT OPTION')THEN RAISE EXCEPTION 'Ordinary Storage GRANT OPTION forbidden';END IF;
   END LOOP;
  END LOOP;
 END LOOP;
 IF (SELECT count(*)FROM pg_roles WHERE rolname IN('anon','authenticated'))<>2 THEN RAISE EXCEPTION 'Ordinary roles missing';END IF;
 IF EXISTS(SELECT 1 FROM pg_policies p CROSS JOIN LATERAL unnest(p.roles)role_name WHERE p.schemaname='storage'AND p.tablename='buckets'
 AND(CASE WHEN role_name='public'THEN true ELSE pg_has_role('anon',role_name,'MEMBER')OR pg_has_role('authenticated',role_name,'MEMBER')END))
 THEN RAISE EXCEPTION 'Ordinary bucket policy could disclose or change bucket settings';END IF;
 IF EXISTS(SELECT 1 FROM pg_db_role_setting d CROSS JOIN LATERAL unnest(d.setconfig)cfg CROSS JOIN LATERAL unnest(string_to_array(split_part(cfg,'=',2),','))ns
 WHERE(d.setdatabase=0 OR d.setdatabase=(SELECT oid FROM pg_database WHERE datname=current_database()))AND cfg LIKE 'pgrst.db_schemas=%'AND btrim(ns,' "')NOT IN('public','graphql_public'))
 THEN RAISE EXCEPTION 'Unsupported native/private Data API schema override';END IF;
 v:=private.agentis_storage_security_inventory_v1();
 FOR x IN SELECT * FROM jsonb_array_elements(v->'views')LOOP
  IF(x->>'anon_select')::boolean OR(x->>'auth_select')::boolean THEN RAISE EXCEPTION 'Indirect Storage view exposed: %',x->>'name';END IF;
 END LOOP;
 FOR x IN SELECT * FROM jsonb_array_elements(v->'routines')LOOP
  IF(x->>'schema')IN('public','private','graphql_public')AND((x->>'anon_callable')::boolean OR(x->>'authenticated_callable')::boolean)
  AND NOT(x->>'sealed')::boolean
  AND((x->>'dynamic_sql')::boolean OR(x->>'session_config')::boolean OR(x->>'session_configuration')::boolean OR(x->>'external_sql')::boolean
   OR((x->>'security_definer')::boolean AND(x->>'storage_reference')::boolean)
   OR(x->>'language')NOT IN('sql','plpgsql','internal','c'))
  THEN RAISE EXCEPTION 'Unreviewed indirect SQL/elevation routine: %',x->>'signature';END IF;
 END LOOP;
END $boundary$;
REVOKE ALL ON FUNCTION private.agentis_assert_storage_rls_boundary_v1()FROM PUBLIC,anon,authenticated,service_role;
