-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 09/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/planning-business-security-v1.sql; SHA256 ed9ca5c06183e048b69e18df6c50c20ce91783db80dc68e12559973a4dbe4f55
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'ed9ca5c06183e048b69e18df6c50c20ce91783db80dc68e12559973a4dbe4f55'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 9<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>8
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=8 AND source_sha256='56ed17eab1772601b05e22b7476a6a3b83252f3a3f6afb12e38eba39df32114f') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $guard$ BEGIN
 IF current_database()<>current_setting('agentis.release_database',true) OR current_user<>'postgres' OR session_user<>'postgres'
 OR current_setting('server_version_num')::int<>170006
 OR current_setting('agentis.release_business_execution_requested',true) IS DISTINCT FROM 'approved'
 OR to_regprocedure('private.agentis_planning_agent_scope_v1(bigint)') IS NULL
 OR to_regprocedure('public.agentis_effective_permissions_v1()') IS NULL THEN
 RAISE EXCEPTION 'Reviewed isolated business prerequisites required';END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('anon','authenticated')AND(rolsuper OR rolbypassrls))
 OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname IN ('anon','authenticated')) THEN
 RAISE EXCEPTION 'Unexpected ordinary-role elevation';END IF;
 IF to_regprocedure('private.agentis_business_authorized_v1(text,text,bigint)') IS NOT NULL THEN
 RAISE EXCEPTION 'Existing business security must not be overwritten';END IF;
END; $guard$;


-- Exact imported policies/types are checked before replacing overlapping rules.
-- The two absence policies calling an unprovided helper are OMITTED only in the
-- local reproduction. They remain captured verbatim in the metadata artifact.
DO $metadata$
DECLARE tables jsonb:=$confirmed${"absences":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":true,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":true,"generated":""},{"acl":null,"name":"type","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_debut","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_fin","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"commentaire","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"statut_validation","type":"text","default":null,"identity":"","not_null":false,"generated":""}],"indexes":["CREATE UNIQUE INDEX absences_pkey ON public.absences USING btree (id)"],"policies":[{"cmd":"ALL","qual":"(private.current_user_role() = 'super_admin'::text)","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Super admin can manage all absences","schemaname":"public","with_check":"(private.current_user_role() = 'super_admin'::text)"},{"cmd":"SELECT","qual":"((private.current_user_role() = 'agent'::text) AND (agent_id = private.current_agent_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Agent can read own absences","schemaname":"public","with_check":null},{"cmd":"SELECT","qual":"(private.current_user_role() = 'admin_rh'::text)","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Admin RH can read all absences","schemaname":"public","with_check":null},{"cmd":"SELECT","qual":"((private.current_user_role() = 'responsable_site'::text) AND (private.agent_site_id(agent_id) = private.current_site_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable site can read site absences","schemaname":"public","with_check":null},{"cmd":"SELECT","qual":"((private.current_user_role() = 'chef_service'::text) AND (private.agent_service_id(agent_id) = private.current_service_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Chef service can read service absences","schemaname":"public","with_check":null},{"cmd":"SELECT","qual":"((private.current_user_role() = 'responsable_rh'::text) AND (private.agent_structure_id(agent_id) = private.current_structure_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable RH can read structure absences","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable site can create site absences","schemaname":"public","with_check":"((private.current_user_role() = 'responsable_site'::text) AND (private.agent_site_id(agent_id) = private.current_site_id()))"},{"cmd":"UPDATE","qual":"((private.current_user_role() = 'responsable_site'::text) AND (private.agent_site_id(agent_id) = private.current_site_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable site can update site absences","schemaname":"public","with_check":"((private.current_user_role() = 'responsable_site'::text) AND (private.agent_site_id(agent_id) = private.current_site_id()))"},{"cmd":"DELETE","qual":"((private.current_user_role() = 'responsable_site'::text) AND (private.agent_site_id(agent_id) = private.current_site_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable site can delete site absences","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Chef service can create service absences","schemaname":"public","with_check":"((private.current_user_role() = 'chef_service'::text) AND (private.agent_service_id(agent_id) = private.current_service_id()))"},{"cmd":"UPDATE","qual":"((private.current_user_role() = 'chef_service'::text) AND (private.agent_service_id(agent_id) = private.current_service_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Chef service can update service absences","schemaname":"public","with_check":"((private.current_user_role() = 'chef_service'::text) AND (private.agent_service_id(agent_id) = private.current_service_id()))"},{"cmd":"DELETE","qual":"((private.current_user_role() = 'chef_service'::text) AND (private.agent_service_id(agent_id) = private.current_service_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Chef service can delete service absences","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable RH can create structure absences","schemaname":"public","with_check":"((private.current_user_role() = 'responsable_rh'::text) AND (private.agent_structure_id(agent_id) = private.current_structure_id()))"},{"cmd":"UPDATE","qual":"((private.current_user_role() = 'responsable_rh'::text) AND (private.agent_structure_id(agent_id) = private.current_structure_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable RH can update structure absences","schemaname":"public","with_check":"((private.current_user_role() = 'responsable_rh'::text) AND (private.agent_structure_id(agent_id) = private.current_structure_id()))"},{"cmd":"DELETE","qual":"((private.current_user_role() = 'responsable_rh'::text) AND (private.agent_structure_id(agent_id) = private.current_structure_id()))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Responsable RH can delete structure absences","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Admin RH can create all absences","schemaname":"public","with_check":"(private.current_user_role() = 'admin_rh'::text)"},{"cmd":"UPDATE","qual":"(private.current_user_role() = 'admin_rh'::text)","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Admin RH can update all absences","schemaname":"public","with_check":"(private.current_user_role() = 'admin_rh'::text)"},{"cmd":"DELETE","qual":"(private.current_user_role() = 'admin_rh'::text)","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Admin RH can delete all absences","schemaname":"public","with_check":null},{"cmd":"ALL","qual":"(private.current_user_has_active_custom_role() AND private.absence_visible_to_custom_scope(agent_id))","roles":["authenticated"],"tablename":"absences","permissive":"PERMISSIVE","policyname":"Custom role can manage scoped absences","schemaname":"public","with_check":"(private.current_user_has_active_custom_role() AND private.absence_visible_to_custom_scope(agent_id))"},{"cmd":"ALL","qual":"((NOT private.current_user_has_active_custom_role()) OR private.absence_visible_to_custom_scope(agent_id))","roles":["authenticated"],"tablename":"absences","permissive":"RESTRICTIVE","policyname":"Custom role scope restriction on absences","schemaname":"public","with_check":"((NOT private.current_user_has_active_custom_role()) OR private.absence_visible_to_custom_scope(agent_id))"}],"triggers":null,"force_rls":false,"constraints":[{"name":"absences_pkey","source":"absences","target":"-","definition":"PRIMARY KEY (id)"},{"name":"absences_agent_id_fkey","source":"absences","target":"agents","definition":"FOREIGN KEY (agent_id) REFERENCES agents(id)"}]},"agent_competences":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":false,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":true,"generated":""},{"acl":null,"name":"competence","type":"text","default":null,"identity":"","not_null":true,"generated":""},{"acl":null,"name":"niveau","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_evaluation","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"commentaire","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"created_at","type":"timestamp with time zone","default":"now()","identity":"","not_null":true,"generated":""}],"indexes":["CREATE UNIQUE INDEX agent_competences_pkey ON public.agent_competences USING btree (id)"],"policies":null,"triggers":null,"force_rls":false,"constraints":[{"name":"agent_competences_pkey","source":"agent_competences","target":"-","definition":"PRIMARY KEY (id)"},{"name":"agent_competences_agent_id_fkey","source":"agent_competences","target":"agents","definition":"FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE"}]},"agent_contrats":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":true,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"type_contrat","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"grade","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"cadre_emploi","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_debut","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_fin","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"temps_travail","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"indice","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"echelon","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"statut","type":"text","default":"'Actif'::text","identity":"","not_null":false,"generated":""},{"acl":null,"name":"created_at","type":"timestamp with time zone","default":"now()","identity":"","not_null":false,"generated":""}],"indexes":["CREATE UNIQUE INDEX agent_contrats_pkey ON public.agent_contrats USING btree (id)"],"policies":[{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"agent_contrats","permissive":"PERMISSIVE","policyname":"agent_contrats_insert_authenticated","schemaname":"public","with_check":"true"},{"cmd":"UPDATE","qual":"true","roles":["authenticated"],"tablename":"agent_contrats","permissive":"PERMISSIVE","policyname":"agent_contrats_update_authenticated","schemaname":"public","with_check":"true"},{"cmd":"DELETE","qual":"true","roles":["authenticated"],"tablename":"agent_contrats","permissive":"PERMISSIVE","policyname":"agent_contrats_delete_authenticated","schemaname":"public","with_check":null},{"cmd":"SELECT","qual":"true","roles":["authenticated"],"tablename":"agent_contrats","permissive":"PERMISSIVE","policyname":"agent_contrats_select_authenticated","schemaname":"public","with_check":null}],"triggers":null,"force_rls":false,"constraints":[{"name":"agent_contrats_pkey","source":"agent_contrats","target":"-","definition":"PRIMARY KEY (id)"},{"name":"agent_contrats_agent_id_fkey","source":"agent_contrats","target":"agents","definition":"FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE"}]},"agent_formations":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":true,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"formation","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"organisme","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_formation","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_expiration","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"commentaire","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"created_at","type":"timestamp with time zone","default":"now()","identity":"","not_null":false,"generated":""}],"indexes":["CREATE UNIQUE INDEX agent_formations_pkey ON public.agent_formations USING btree (id)"],"policies":[{"cmd":"SELECT","qual":"(agent_id = private.current_agent_id())","roles":["authenticated"],"tablename":"agent_formations","permissive":"PERMISSIVE","policyname":"Agent can read own formations","schemaname":"public","with_check":null},{"cmd":"ALL","qual":"(private.current_user_role() = 'super_admin'::text)","roles":["authenticated"],"tablename":"agent_formations","permissive":"PERMISSIVE","policyname":"Super admin can manage all formations","schemaname":"public","with_check":"(private.current_user_role() = 'super_admin'::text)"}],"triggers":null,"force_rls":false,"constraints":[{"name":"agent_formations_pkey","source":"agent_formations","target":"-","definition":"PRIMARY KEY (id)"},{"name":"agent_formations_agent_id_fkey","source":"agent_formations","target":"agents","definition":"FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE"}]},"agent_habilitations":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":false,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"habilitation","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_obtention","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_expiration","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"commentaire","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"created_at","type":"timestamp with time zone","default":"now()","identity":"","not_null":false,"generated":""}],"indexes":["CREATE UNIQUE INDEX agent_habilitations_pkey ON public.agent_habilitations USING btree (id)"],"policies":null,"triggers":null,"force_rls":false,"constraints":[{"name":"agent_habilitations_pkey","source":"agent_habilitations","target":"-","definition":"PRIMARY KEY (id)"},{"name":"agent_habilitations_agent_id_fkey","source":"agent_habilitations","target":"agents","definition":"FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE"}]},"agent_visites_medicales":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":false,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"date_visite","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"aptitude","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"prochaine_visite","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"commentaire","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"created_at","type":"timestamp with time zone","default":"now()","identity":"","not_null":false,"generated":""}],"indexes":["CREATE UNIQUE INDEX agent_visites_medicales_pkey ON public.agent_visites_medicales USING btree (id)"],"policies":null,"triggers":null,"force_rls":false,"constraints":[{"name":"agent_visites_medicales_pkey","source":"agent_visites_medicales","target":"-","definition":"PRIMARY KEY (id)"},{"name":"agent_visites_medicales_agent_id_fkey","source":"agent_visites_medicales","target":"agents","definition":"FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE"}]},"planning_history":{"acl":["postgres=arwdDxtm/postgres","anon=arwdDxtm/postgres","authenticated=arwdDxtm/postgres","service_role=arwdDxtm/postgres"],"rls":true,"owner":"postgres","exists":true,"columns":[{"acl":null,"name":"id","type":"bigint","default":null,"identity":"d","not_null":true,"generated":""},{"acl":null,"name":"assignment_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"agent_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"action","type":"text","default":null,"identity":"","not_null":true,"generated":""},{"acl":null,"name":"date_planning","type":"date","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"ancien_site_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"nouveau_site_id","type":"bigint","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"ancien_service","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"nouveau_service","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"ancienne_heure_debut","type":"time without time zone","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"nouvelle_heure_debut","type":"time without time zone","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"ancienne_heure_fin","type":"time without time zone","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"nouvelle_heure_fin","type":"time without time zone","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"ancien_statut","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"nouveau_statut","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"commentaire","type":"text","default":null,"identity":"","not_null":false,"generated":""},{"acl":null,"name":"utilisateur_id","type":"uuid","default":"auth.uid()","identity":"","not_null":false,"generated":""},{"acl":null,"name":"created_at","type":"timestamp with time zone","default":"now()","identity":"","not_null":true,"generated":""}],"indexes":["CREATE UNIQUE INDEX planning_history_pkey ON public.planning_history USING btree (id)","CREATE INDEX planning_history_assignment_idx ON public.planning_history USING btree (assignment_id)","CREATE INDEX planning_history_agent_idx ON public.planning_history USING btree (agent_id)","CREATE INDEX planning_history_date_idx ON public.planning_history USING btree (date_planning)","CREATE INDEX planning_history_created_at_idx ON public.planning_history USING btree (created_at DESC)"],"policies":[{"cmd":"SELECT","qual":"true","roles":["authenticated"],"tablename":"planning_history","permissive":"PERMISSIVE","policyname":"planning_history_select_authenticated","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"planning_history","permissive":"PERMISSIVE","policyname":"planning_history_insert_authenticated","schemaname":"public","with_check":"true"},{"cmd":"SELECT","qual":"true","roles":["anon"],"tablename":"planning_history","permissive":"PERMISSIVE","policyname":"planning_history_select_anon_test","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["anon"],"tablename":"planning_history","permissive":"PERMISSIVE","policyname":"planning_history_insert_anon_test","schemaname":"public","with_check":"true"}],"triggers":null,"force_rls":false,"constraints":[{"name":"planning_history_action_check","source":"planning_history","target":"-","definition":"CHECK ((action = ANY (ARRAY['creation'::text, 'modification'::text, 'deplacement'::text, 'duplication'::text, 'remplacement'::text, 'suppression'::text])))"},{"name":"planning_history_pkey","source":"planning_history","target":"-","definition":"PRIMARY KEY (id)"}]}}$confirmed$::jsonb; t text; m jsonb; p jsonb; expected_count integer;
BEGIN
 FOR t,m IN SELECT * FROM jsonb_each(tables)LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=to_regclass('public.'||t)AND pg_get_userbyid(relowner)='postgres'AND relrowsecurity=(m->>'rls')::boolean)
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('public.'||t)AND attacl IS NOT NULL)
 OR EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner)))a WHERE c.oid=to_regclass('public.'||t)AND a.grantee=0)THEN
 RAISE EXCEPTION 'Unexpected business owner/RLS/ACL: %',t;END IF;
 IF(SELECT jsonb_agg(jsonb_build_object('name',a.attname,'type',format_type(a.atttypid,a.atttypmod),'not_null',a.attnotnull)ORDER BY a.attnum)
 FROM pg_attribute a WHERE a.attrelid=to_regclass('public.'||t)AND a.attnum>0 AND NOT a.attisdropped)
 IS DISTINCT FROM(SELECT jsonb_agg(jsonb_build_object('name',x->>'name','type',x->>'type','not_null',x->'not_null'))FROM jsonb_array_elements(m->'columns')x)THEN
 RAISE EXCEPTION 'Unexpected business columns: %',t;END IF;
 expected_count:=0;
 FOR p IN SELECT * FROM jsonb_array_elements(COALESCE(NULLIF(m->'policies','null'::jsonb),'[]'::jsonb))LOOP
 IF t='absences'AND p->>'policyname'IN('Custom role can manage scoped absences','Custom role scope restriction on absences')
 AND to_regprocedure('private.absence_visible_to_custom_scope(bigint)')IS NULL THEN CONTINUE;END IF;
 expected_count:=expected_count+1;
 IF NOT EXISTS(SELECT 1 FROM pg_policies actual WHERE actual.schemaname='public'AND actual.tablename=t
 AND to_jsonb(actual)=p)THEN RAISE EXCEPTION 'Unexpected business policy: % %',t,p->>'policyname';END IF;
 END LOOP;
 IF(SELECT count(*)FROM pg_policies WHERE schemaname='public'AND tablename=t)<>expected_count
 OR EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid=to_regclass('public.'||t)AND NOT tgisinternal)THEN
 RAISE EXCEPTION 'Unexpected business policies/triggers: %',t;END IF;
 END LOOP;
END; $metadata$;

-- No actor argument, no standard-role shortcut. Missing/inactive context raises.
-- Principal agent scope only: additional assignments do not silently widen access
-- to medical/personnel files. Cross-scope candidate data will fail explicitly.
CREATE FUNCTION private.agentis_business_authorized_v1(module text,action text,candidate_agent bigint)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE ctx jsonb; permission text; a public.agents;
BEGIN
 IF module NOT IN ('absences','agents','visites_medicales','formations','habilitations')
 OR action NOT IN ('view','create','edit','delete')THEN RETURN false;END IF;
 ctx:=public.agentis_effective_permissions_v1();
 IF ctx->'complete' IS DISTINCT FROM 'true'::jsonb OR ctx->'active' IS DISTINCT FROM 'true'::jsonb
 OR ctx->>'user_id' IS DISTINCT FROM auth.uid()::text OR ctx->'version' IS DISTINCT FROM '1'::jsonb THEN
 RAISE EXCEPTION 'Unverified effective context' USING ERRCODE='42501';END IF;
 permission:=module||'.'||action;
 IF NOT((ctx->'permissions') ? permission OR(ctx->'permissions') ? '*')THEN RETURN false;END IF;
 SELECT * INTO a FROM public.agents WHERE id=candidate_agent;
 IF NOT FOUND THEN RETURN false;END IF;
 RETURN COALESCE(private.agentis_planning_row_scope_v2(ctx,jsonb_build_object(
 'agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id)),false);
END; $body$;
ALTER FUNCTION private.agentis_business_authorized_v1(text,text,bigint)OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_business_authorized_v1(text,text,bigint)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_business_authorized_v1(text,text,bigint)TO authenticated;

DO $secure$
DECLARE t text; module text; action text; command text; exp text; r record; seq regclass;
BEGIN
 FOR t,module IN SELECT * FROM(VALUES('absences','absences'),('agent_contrats','agents'),
 ('agent_visites_medicales','visites_medicales'),('agent_formations','formations'),
 ('agent_habilitations','habilitations'),('agent_competences','agents'))v(t,m)LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=to_regclass('public.'||t)AND pg_get_userbyid(relowner)='postgres')
 OR EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner)))a WHERE c.oid=to_regclass('public.'||t)AND a.grantee=0)
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('public.'||t)AND attacl IS NOT NULL) THEN
 RAISE EXCEPTION 'Unexpected table owner/PUBLIC/column privileges: %',t;END IF;
 EXECUTE format('REVOKE ALL ON TABLE public.%I FROM anon,authenticated',t);
 EXECUTE format('GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE public.%I TO authenticated',t);
 EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
 seq:=pg_get_serial_sequence('public.'||t,'id')::regclass;
 IF seq IS NULL THEN RAISE EXCEPTION 'Missing business identity sequence: %',t;END IF;
 IF EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('s',c.relowner)))a WHERE c.oid=seq AND a.grantee=0) THEN
 RAISE EXCEPTION 'Unexpected PUBLIC sequence privileges';END IF;
 EXECUTE format('REVOKE ALL ON SEQUENCE %s FROM anon,authenticated',seq);
 EXECUTE format('GRANT USAGE ON SEQUENCE %s TO authenticated',seq);
 FOR r IN SELECT policyname FROM pg_policies WHERE schemaname='public'AND tablename=t LOOP
 EXECUTE format('DROP POLICY %I ON public.%I',r.policyname,t);END LOOP;
 FOREACH command IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE']LOOP
 action:=CASE command WHEN 'SELECT'THEN'view'WHEN'INSERT'THEN'create'WHEN'UPDATE'THEN'edit'ELSE'delete'END;
 exp:=format('private.agentis_business_authorized_v1(%L,%L,agent_id)',module,action);
 FOR r IN SELECT unnest(ARRAY['PERMISSIVE','RESTRICTIVE'])AS mode LOOP
 EXECUTE format('CREATE POLICY %I ON public.%I AS %s FOR %s TO authenticated %s',
 'business_'||lower(command)||'_'||lower(r.mode),t,r.mode,command,
 CASE command WHEN'INSERT'THEN'WITH CHECK ('||exp||')'WHEN'UPDATE'THEN'USING ('||exp||') WITH CHECK ('||exp||')'ELSE'USING ('||exp||')'END);
 END LOOP;END LOOP;
 END LOOP;
END; $secure$;

-- History cannot be authored, updated, deleted or truncated by ordinary clients.
-- It is generated inside the planning transaction, with server actor/time and
-- OLD/NEW values. No supplied utilisateur_id or free-form action is trusted.
REVOKE ALL ON public.planning_history FROM anon,authenticated;
GRANT SELECT ON public.planning_history TO authenticated;
REVOKE ALL ON SEQUENCE public.planning_history_id_seq FROM anon,authenticated;
ALTER TABLE public.planning_history ENABLE ROW LEVEL SECURITY;
DO $$ DECLARE r record; BEGIN
 FOR r IN SELECT policyname FROM pg_policies WHERE schemaname='public'AND tablename='planning_history' LOOP
 EXECUTE format('DROP POLICY %I ON public.planning_history',r.policyname);END LOOP;
END $$;
CREATE FUNCTION private.agentis_history_visible_v1(h public.planning_history)RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE p public.planning_journalier; ctx jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF NOT((ctx->'permissions') ? 'planning.view'OR(ctx->'permissions') ? '*')THEN RETURN false;END IF;
 IF ctx->'scope'->>'type'='global'THEN RETURN true;END IF;
 -- Scope must cover both states, never just the URL/current state. Service IDs
 -- are absent in historical rows: deny scoped service history rather than guess.
 IF ctx->'scope'->>'type'='service'THEN RETURN false;END IF;
 IF ctx->'scope'->>'type'='self'THEN RETURN COALESCE(ctx->'scope'->>'agentId'=h.agent_id::text,false);END IF;
 IF h.ancien_site_id IS NULL AND h.nouveau_site_id IS NULL THEN RETURN false;END IF;
 RETURN (h.ancien_site_id IS NULL OR private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('site_id',h.ancien_site_id))IS TRUE)
 AND(h.nouveau_site_id IS NULL OR private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('site_id',h.nouveau_site_id))IS TRUE);
END; $body$;
ALTER FUNCTION private.agentis_history_visible_v1(public.planning_history)OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_history_visible_v1(public.planning_history)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_history_visible_v1(public.planning_history)TO authenticated;
CREATE POLICY history_read ON public.planning_history FOR SELECT TO authenticated USING(private.agentis_history_visible_v1(planning_history));
CREATE POLICY history_fence ON public.planning_history AS RESTRICTIVE FOR SELECT TO authenticated USING(private.agentis_history_visible_v1(planning_history));

CREATE FUNCTION private.agentis_record_planning_history_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $audit$
DECLARE before_row jsonb; after_row jsonb; action_name text;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Audit actor required' USING ERRCODE='42501';END IF;
 IF TG_OP<>'INSERT'THEN before_row:=to_jsonb(OLD);END IF;
 IF TG_OP<>'DELETE'THEN after_row:=to_jsonb(NEW);END IF;
 action_name:=CASE TG_OP WHEN'INSERT'THEN'creation'WHEN'DELETE'THEN'suppression'ELSE
 CASE WHEN OLD.est_poste_vacant AND NEW.agent_id IS NOT NULL THEN'remplacement'
 WHEN OLD.site_id IS DISTINCT FROM NEW.site_id OR OLD.date IS DISTINCT FROM NEW.date THEN'deplacement'ELSE'modification'END END;
 INSERT INTO public.planning_history(assignment_id,agent_id,action,date_planning,ancien_site_id,nouveau_site_id,
 ancien_service,nouveau_service,ancienne_heure_debut,nouvelle_heure_debut,ancienne_heure_fin,nouvelle_heure_fin,
 ancien_statut,nouveau_statut,commentaire,utilisateur_id,created_at)
 VALUES(COALESCE((after_row->>'id')::bigint,(before_row->>'id')::bigint),
 COALESCE((after_row->>'agent_id')::bigint,(before_row->>'agent_id')::bigint),action_name,
 COALESCE((after_row->>'date')::date,(before_row->>'date')::date),
 (before_row->>'site_id')::bigint,(after_row->>'site_id')::bigint,before_row->>'service',after_row->>'service',
 (before_row->>'heure_debut')::time,(after_row->>'heure_debut')::time,(before_row->>'heure_fin')::time,(after_row->>'heure_fin')::time,
 before_row->>'statut',after_row->>'statut',COALESCE(after_row->>'commentaire',before_row->>'commentaire'),auth.uid(),clock_timestamp());
 RETURN NULL;
END; $audit$;
ALTER FUNCTION private.agentis_record_planning_history_v1()OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_record_planning_history_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_record_planning_history AFTER INSERT OR UPDATE OR DELETE ON public.planning_journalier
FOR EACH ROW EXECUTE FUNCTION private.agentis_record_planning_history_v1();
-- Guard the audit store against owner-bypass functions too. Ordinary roles cannot
-- install triggers on either table. Only nested inserts from controlled triggers.
CREATE FUNCTION private.agentis_guard_history_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$ BEGIN
 IF TG_OP<>'INSERT'OR current_user<>'postgres'OR pg_trigger_depth()<>2 OR NEW.utilisateur_id IS DISTINCT FROM auth.uid()THEN
 RAISE EXCEPTION 'History is database-authored and append-only' USING ERRCODE='42501';END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.agentis_guard_history_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_guard_history BEFORE INSERT OR UPDATE OR DELETE ON public.planning_history
FOR EACH ROW EXECUTE FUNCTION private.agentis_guard_history_v1();

-- Complete, minimal facts for a single visible vacancy; no raw medical notes,
-- contractual salary/grade or outside-scope planning times are returned.
CREATE FUNCTION public.agentis_replacement_facts_v1(vacancy_id bigint)RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $facts$
DECLARE ctx jsonb; v public.planning_journalier; a public.agents; ids bigint[]; facts jsonb:='[]'; busy boolean; required_module text;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF NOT((ctx->'permissions') ? 'planning.view'OR(ctx->'permissions') ? '*')THEN RAISE EXCEPTION 'Planning permission required' USING ERRCODE='42501';END IF;
 SELECT * INTO v FROM public.planning_journalier WHERE id=vacancy_id;
 IF NOT FOUND OR NOT private.agentis_planning_authorized_v1('select',v.site_id,v.service_id,v.agent_id,v.agent_initial_id,v.est_poste_vacant)
 THEN RAISE EXCEPTION 'Vacancy outside authorized scope' USING ERRCODE='42501';END IF;
 IF v.site_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.sites WHERE id=v.site_id AND actif)
 OR(NOT COALESCE(v.est_poste_vacant,false)AND v.agent_id IS NOT NULL)THEN
 RAISE EXCEPTION 'Active vacant site required' USING ERRCODE='42501';END IF;
 -- Check permissions even when candidate set is empty. Empty never means verified.
 FOREACH required_module IN ARRAY ARRAY['agents','absences','visites_medicales','formations','habilitations']LOOP
 IF NOT((ctx->'permissions') ? (required_module||'.view')OR(ctx->'permissions') ? '*')THEN
 RAISE EXCEPTION 'Incomplete replacement visibility: %.view required',required_module USING ERRCODE='42501';END IF;END LOOP;
 SELECT array_agg(DISTINCT c.id)INTO ids FROM public.planning_candidate_agents()c;
 FOR a IN SELECT * FROM public.agents WHERE id=ANY(ids)ORDER BY id LOOP
 FOREACH required_module IN ARRAY ARRAY['agents','absences','visites_medicales','formations','habilitations']LOOP
 IF NOT private.agentis_business_authorized_v1(required_module,'view',a.id)THEN
 RAISE EXCEPTION 'Incomplete replacement visibility: candidate personnel scope' USING ERRCODE='42501';END IF;END LOOP;
 IF EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=a.id AND x.statut_validation='Validée'
 AND(x.date_debut IS NULL OR x.date_fin IS NULL OR x.date_fin<x.date_debut))THEN
 RAISE EXCEPTION 'Invalid validated absence dates: availability indeterminate' USING ERRCODE='22023';END IF;
 SELECT EXISTS(SELECT 1 FROM public.planning_journalier p WHERE p.agent_id=a.id AND p.date=v.date
 AND lower(btrim(COALESCE(p.statut,'')))NOT IN('absent','absence')
 AND(v.heure_debut IS NULL OR v.heure_fin IS NULL OR p.heure_debut IS NULL OR p.heure_fin IS NULL
 OR((extract(hour FROM v.heure_debut)*60+extract(minute FROM v.heure_debut))<(extract(hour FROM p.heure_fin)*60+extract(minute FROM p.heure_fin)) AND(extract(hour FROM p.heure_debut)*60+extract(minute FROM p.heure_debut))<(extract(hour FROM v.heure_fin)*60+extract(minute FROM v.heure_fin)))))INTO busy;
 facts:=facts||jsonb_build_array(jsonb_build_object('agentId',a.id,'planningConflict',busy,
 'absenceConflict',EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=a.id AND x.statut_validation='Validée'AND x.date_debut<=v.date AND x.date_fin>=v.date),
 'hasValidMedicalVisit',EXISTS(SELECT 1 FROM public.agent_visites_medicales x WHERE x.agent_id=a.id AND position('inapte'IN lower(COALESCE(x.aptitude,'')))=0 AND(x.prochaine_visite IS NULL OR x.prochaine_visite>=v.date)),
 'activeContract',EXISTS(SELECT 1 FROM public.agent_contrats x WHERE x.agent_id=a.id AND(x.date_debut IS NULL OR x.date_debut<=v.date)AND(x.date_fin IS NULL OR x.date_fin>=v.date)),
 'hasFormation',EXISTS(SELECT 1 FROM public.agent_formations x WHERE x.agent_id=a.id),
 'hasHabilitation',EXISTS(SELECT 1 FROM public.agent_habilitations x WHERE x.agent_id=a.id),
 'hasCompetence',EXISTS(SELECT 1 FROM public.agent_competences x WHERE x.agent_id=a.id)));
 END LOOP;
 RETURN jsonb_build_object('version',1,'complete',true,'user_id',auth.uid()::text,'vacancy_id',v.id,'date',v.date,'facts',facts);
END; $facts$;
ALTER FUNCTION public.agentis_replacement_facts_v1(bigint)OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agentis_replacement_facts_v1(bigint)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agentis_replacement_facts_v1(bigint)TO authenticated;

CREATE FUNCTION public.agentis_confirm_planning_audit_v1(assignment_id bigint)RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p public.planning_journalier;
BEGIN
 SELECT * INTO p FROM public.planning_journalier WHERE id=assignment_id;
 IF NOT FOUND OR NOT private.agentis_planning_authorized_v1('select',p.site_id,p.service_id,p.agent_id,p.agent_initial_id,p.est_poste_vacant)
 THEN RAISE EXCEPTION 'Audit confirmation outside scope' USING ERRCODE='42501';END IF;
 RETURN EXISTS(SELECT 1 FROM public.planning_history h WHERE h.id=(SELECT max(h2.id) FROM public.planning_history h2 WHERE h2.assignment_id=p.id)
 AND h.utilisateur_id=auth.uid()AND h.agent_id IS NOT DISTINCT FROM p.agent_id
 AND h.nouveau_site_id IS NOT DISTINCT FROM p.site_id AND h.date_planning=p.date
 AND h.nouveau_statut IS NOT DISTINCT FROM p.statut AND h.commentaire IS NOT DISTINCT FROM p.commentaire
 AND h.nouvelle_heure_debut IS NOT DISTINCT FROM p.heure_debut AND h.nouvelle_heure_fin IS NOT DISTINCT FROM p.heure_fin);
END $$;
ALTER FUNCTION public.agentis_confirm_planning_audit_v1(bigint)OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agentis_confirm_planning_audit_v1(bigint)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agentis_confirm_planning_audit_v1(bigint)TO authenticated;

-- Confirmation is not limited to previously calculated suggestions. All direct
-- allocations are checked against complete base tables inside their transaction.
CREATE FUNCTION private.agentis_guard_replacement_availability_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$ BEGIN
 IF NEW.agent_id IS NULL THEN RETURN NEW;END IF;
 IF TG_OP='UPDATE'AND ROW(NEW.agent_id,NEW.date,NEW.site_id,NEW.service_id,NEW.heure_debut,NEW.heure_fin,NEW.est_poste_vacant,NEW.statut)
 IS NOT DISTINCT FROM ROW(OLD.agent_id,OLD.date,OLD.site_id,OLD.service_id,OLD.heure_debut,OLD.heure_fin,OLD.est_poste_vacant,OLD.statut)THEN RETURN NEW;END IF;
 PERFORM pg_advisory_xact_lock(170006,hashtext(NEW.agent_id::text));
 IF EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=NEW.agent_id AND x.statut_validation='Validée'
 AND(x.date_debut IS NULL OR x.date_fin IS NULL OR x.date_fin<x.date_debut OR(x.date_debut<=NEW.date AND x.date_fin>=NEW.date))) THEN
 RAISE EXCEPTION 'Agent indisponible : absence validée couvrant la date, ou dates non vérifiables' USING ERRCODE='23514';END IF;
 -- Keep absence-marker planning rows outside the collision rule, as in the engine.
 IF TG_OP='UPDATE'AND OLD.est_poste_vacant IS TRUE AND NEW.est_poste_vacant IS FALSE
 AND lower(btrim(COALESCE(NEW.statut,'')))NOT IN('absent','absence')AND EXISTS(
 SELECT 1 FROM public.planning_journalier p WHERE p.agent_id=NEW.agent_id AND p.date=NEW.date AND p.id IS DISTINCT FROM NEW.id
 AND lower(btrim(COALESCE(p.statut,'')))NOT IN('absent','absence')
 AND(NEW.heure_debut IS NULL OR NEW.heure_fin IS NULL OR p.heure_debut IS NULL OR p.heure_fin IS NULL
 OR((extract(hour FROM NEW.heure_debut)*60+extract(minute FROM NEW.heure_debut))<(extract(hour FROM p.heure_fin)*60+extract(minute FROM p.heure_fin)) AND(extract(hour FROM p.heure_debut)*60+extract(minute FROM p.heure_debut))<(extract(hour FROM NEW.heure_fin)*60+extract(minute FROM NEW.heure_fin))))) THEN
 RAISE EXCEPTION 'Agent indisponible : conflit de planning' USING ERRCODE='23514';END IF;
 RETURN NEW;
END $$;
ALTER FUNCTION private.agentis_guard_replacement_availability_v1()OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_guard_replacement_availability_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_verify_replacement_availability BEFORE INSERT OR UPDATE ON public.planning_journalier
FOR EACH ROW EXECUTE FUNCTION private.agentis_guard_replacement_availability_v1();
CREATE FUNCTION private.agentis_lock_absence_agent_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$ BEGIN
 -- Deterministic lock order prevents changing the agent from reversing lock order.
 IF TG_OP='UPDATE'AND OLD.agent_id IS DISTINCT FROM NEW.agent_id THEN
 PERFORM pg_advisory_xact_lock(170006,hashtext(LEAST(OLD.agent_id,NEW.agent_id)::text));
 PERFORM pg_advisory_xact_lock(170006,hashtext(GREATEST(OLD.agent_id,NEW.agent_id)::text));
 ELSE PERFORM pg_advisory_xact_lock(170006,hashtext(NEW.agent_id::text));END IF;
 RETURN NEW;
END $$;
ALTER FUNCTION private.agentis_lock_absence_agent_v1()OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_lock_absence_agent_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_lock_absence_agent BEFORE INSERT OR UPDATE ON public.absences
FOR EACH ROW EXECUTE FUNCTION private.agentis_lock_absence_agent_v1();

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(9,'ed9ca5c06183e048b69e18df6c50c20ce91783db80dc68e12559973a4dbe4f55');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 9,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_business_authorized_v1','private.agentis_guard_history_v1','private.agentis_guard_replacement_availability_v1','private.agentis_history_visible_v1','private.agentis_lock_absence_agent_v1','private.agentis_record_planning_history_v1','public.agentis_confirm_planning_audit_v1','public.agentis_replacement_facts_v1');
COMMIT;
