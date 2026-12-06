-- One read-only metadata query; no accounts, business rows or password values.
SELECT jsonb_build_object(
 'database',current_database(),'version',current_setting('server_version_num'),
 'operator',current_user,'session_operator',session_user,
 'storage_owner',(SELECT pg_get_userbyid(relowner)FROM pg_class WHERE oid=to_regclass('storage.objects')),
 'operator_is_storage_owner',(SELECT relowner=current_user::regrole FROM pg_class WHERE oid=to_regclass('storage.objects')),
 'operator_private_create',has_schema_privilege(current_user,'private','CREATE'),
 'ordinary_roles',(SELECT jsonb_agg(jsonb_build_object('role',rolname,'super',rolsuper,'bypass',rolbypassrls,'login',rolcanlogin,'create_role',rolcreaterole))FROM pg_roles WHERE rolname IN('anon','authenticated','postgres')),
 'login_roles',(SELECT jsonb_agg(jsonb_build_object('name',rolname,'super',rolsuper,'bypass',rolbypassrls,'connect',has_database_privilege(oid,current_database(),'CONNECT'))ORDER BY rolname)FROM pg_roles WHERE rolcanlogin),
 'storage_policies',(SELECT COALESCE(jsonb_agg(to_jsonb(p)ORDER BY policyname),'[]')FROM pg_policies p WHERE schemaname='storage'AND tablename='objects'),
 'buckets',(SELECT jsonb_agg(jsonb_build_object('id',id,'public',public)ORDER BY id)FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')),
 'acl',(SELECT COALESCE(jsonb_agg(jsonb_build_object('grantee',CASE WHEN a.grantee=0 THEN 'PUBLIC'ELSE pg_get_userbyid(a.grantee)END,'privilege',a.privilege_type,'grantable',a.is_grantable)),'[]')FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner)))a WHERE c.oid=to_regclass('storage.objects'))
);
