-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 15/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/global-complement-security-v1.sql; SHA256 99c4dc548adb4f99d5cf8319550aeda25cda2ee4dd63b708cd7e46259bd73c63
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '99c4dc548adb4f99d5cf8319550aeda25cda2ee4dd63b708cd7e46259bd73c63'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 15<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>14
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=14 AND source_sha256='2ef4eaf648c6b07479bc332d01dc40951823526541d2fea2eca892182ac3bae4') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

DO $catalog_contract$
DECLARE expected jsonb := $managed_metadata${"planning_columns":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"bigint","not_null":true},{"name":"structure_id","type":"bigint","not_null":true},{"name":"column_key","type":"text","not_null":true},{"name":"label","type":"text","not_null":true},{"name":"short_label","type":"text","not_null":false},{"name":"column_type","type":"text","not_null":true},{"name":"service_id","type":"bigint","not_null":false},{"name":"start_time","type":"time without time zone","not_null":false},{"name":"end_time","type":"time without time zone","not_null":false},{"name":"display_order","type":"integer","not_null":true},{"name":"visible","type":"boolean","not_null":true},{"name":"active","type":"boolean","not_null":true},{"name":"created_at","type":"timestamp with time zone","not_null":true},{"name":"updated_at","type":"timestamp with time zone","not_null":true},{"name":"width_px","type":"integer","not_null":true}],"policies":[{"cmd":"SELECT","qual":"true","roles":["authenticated"],"tablename":"planning_columns","permissive":"PERMISSIVE","policyname":"Authenticated users can read planning columns","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"planning_columns","permissive":"PERMISSIVE","policyname":"Super admins can insert planning columns","schemaname":"public","with_check":"(EXISTS ( SELECT 1\n   FROM public.profiles\n  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'super_admin'::text) AND (profiles.actif = true))))"},{"cmd":"UPDATE","qual":"(EXISTS ( SELECT 1\n   FROM public.profiles\n  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'super_admin'::text) AND (profiles.actif = true))))","roles":["authenticated"],"tablename":"planning_columns","permissive":"PERMISSIVE","policyname":"Super admins can update planning columns","schemaname":"public","with_check":"(EXISTS ( SELECT 1\n   FROM public.profiles\n  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'super_admin'::text) AND (profiles.actif = true))))"}]},"planning_requirements":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"bigint","not_null":true},{"name":"site_id","type":"bigint","not_null":true},{"name":"slot_key","type":"text","not_null":true},{"name":"required_agents","type":"integer","not_null":true},{"name":"created_at","type":"timestamp with time zone","not_null":true},{"name":"updated_at","type":"timestamp with time zone","not_null":true},{"name":"role_key","type":"text","not_null":true}],"policies":[{"cmd":"DELETE","qual":"true","roles":["anon","authenticated"],"tablename":"planning_requirements","permissive":"PERMISSIVE","policyname":"planning_requirements_delete","schemaname":"public","with_check":null},{"cmd":"INSERT","qual":null,"roles":["anon","authenticated"],"tablename":"planning_requirements","permissive":"PERMISSIVE","policyname":"planning_requirements_insert","schemaname":"public","with_check":"true"},{"cmd":"SELECT","qual":"true","roles":["anon","authenticated"],"tablename":"planning_requirements","permissive":"PERMISSIVE","policyname":"planning_requirements_select","schemaname":"public","with_check":null},{"cmd":"UPDATE","qual":"true","roles":["anon","authenticated"],"tablename":"planning_requirements","permissive":"PERMISSIVE","policyname":"planning_requirements_update","schemaname":"public","with_check":"true"}]},"agent_historique":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"bigint","not_null":true},{"name":"agent_id","type":"bigint","not_null":false},{"name":"type","type":"text","not_null":false},{"name":"description","type":"text","not_null":false},{"name":"date_evenement","type":"date","not_null":false},{"name":"created_at","type":"timestamp with time zone","not_null":false},{"name":"utilisateur","type":"text","not_null":false}],"policies":[{"cmd":"INSERT","qual":null,"roles":["authenticated"],"tablename":"agent_historique","permissive":"PERMISSIVE","policyname":"Authorized users can insert agent history","schemaname":"public","with_check":"((agent_id IS NOT NULL) AND private.agent_history_visible(agent_id))"},{"cmd":"SELECT","qual":"((agent_id IS NOT NULL) AND private.agent_history_visible(agent_id))","roles":["authenticated"],"tablename":"agent_historique","permissive":"PERMISSIVE","policyname":"Authorized users can read agent history","schemaname":"public","with_check":null},{"cmd":"UPDATE","qual":"((agent_id IS NOT NULL) AND private.agent_history_visible(agent_id))","roles":["authenticated"],"tablename":"agent_historique","permissive":"PERMISSIVE","policyname":"Authorized users can update agent history","schemaname":"public","with_check":"((agent_id IS NOT NULL) AND private.agent_history_visible(agent_id))"}]},"legal_settings":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"uuid","not_null":true},{"name":"company_name","type":"text","not_null":false},{"name":"legal_form","type":"text","not_null":false},{"name":"share_capital","type":"text","not_null":false},{"name":"siren","type":"text","not_null":false},{"name":"siret","type":"text","not_null":false},{"name":"rcs","type":"text","not_null":false},{"name":"registered_address","type":"text","not_null":false},{"name":"postal_code","type":"text","not_null":false},{"name":"city","type":"text","not_null":false},{"name":"country","type":"text","not_null":false},{"name":"contact_email","type":"text","not_null":false},{"name":"contact_phone","type":"text","not_null":false},{"name":"publication_director","type":"text","not_null":false},{"name":"host_name","type":"text","not_null":false},{"name":"host_address","type":"text","not_null":false},{"name":"host_postal_code","type":"text","not_null":false},{"name":"host_city","type":"text","not_null":false},{"name":"host_country","type":"text","not_null":false},{"name":"host_phone","type":"text","not_null":false},{"name":"privacy_contact_email","type":"text","not_null":false},{"name":"dpo_name","type":"text","not_null":false},{"name":"dpo_email","type":"text","not_null":false},{"name":"website_url","type":"text","not_null":false},{"name":"updated_by","type":"uuid","not_null":false},{"name":"created_at","type":"timestamp with time zone","not_null":true},{"name":"updated_at","type":"timestamp with time zone","not_null":true}],"policies":[]},"licenses":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"uuid","not_null":true},{"name":"organization_name","type":"text","not_null":true},{"name":"license_key","type":"text","not_null":true},{"name":"plan","type":"text","not_null":true},{"name":"status","type":"text","not_null":true},{"name":"starts_at","type":"timestamp with time zone","not_null":true},{"name":"expires_at","type":"timestamp with time zone","not_null":false},{"name":"max_users","type":"integer","not_null":false},{"name":"max_sites","type":"integer","not_null":false},{"name":"notes","type":"text","not_null":false},{"name":"created_at","type":"timestamp with time zone","not_null":true},{"name":"updated_at","type":"timestamp with time zone","not_null":true},{"name":"structure_id","type":"bigint","not_null":false}],"policies":[]},"external_data_sources":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"uuid","not_null":true},{"name":"name","type":"text","not_null":true},{"name":"source_type","type":"text","not_null":true},{"name":"target_module","type":"text","not_null":false},{"name":"description","type":"text","not_null":false},{"name":"endpoint_url","type":"text","not_null":false},{"name":"active","type":"boolean","not_null":true},{"name":"config","type":"jsonb","not_null":true},{"name":"last_sync_at","type":"timestamp with time zone","not_null":false},{"name":"last_sync_status","type":"text","not_null":false},{"name":"created_by","type":"uuid","not_null":false},{"name":"created_at","type":"timestamp with time zone","not_null":true},{"name":"updated_at","type":"timestamp with time zone","not_null":true}],"policies":[]},"security_audit_logs":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"uuid","not_null":true},{"name":"actor_id","type":"uuid","not_null":false},{"name":"target_user_id","type":"uuid","not_null":false},{"name":"action","type":"text","not_null":true},{"name":"category","type":"text","not_null":true},{"name":"description","type":"text","not_null":true},{"name":"metadata","type":"jsonb","not_null":true},{"name":"ip_address","type":"text","not_null":false},{"name":"user_agent","type":"text","not_null":false},{"name":"created_at","type":"timestamp with time zone","not_null":true}],"policies":[]},"system_backups":{"owner":"postgres","rls":true,"force_rls":false,"columns":[{"name":"id","type":"uuid","not_null":true},{"name":"status","type":"text","not_null":true},{"name":"backup_type","type":"text","not_null":true},{"name":"created_by","type":"uuid","not_null":false},{"name":"started_at","type":"timestamp with time zone","not_null":false},{"name":"completed_at","type":"timestamp with time zone","not_null":false},{"name":"tables_count","type":"integer","not_null":true},{"name":"records_count","type":"bigint","not_null":true},{"name":"storage_path","type":"text","not_null":false},{"name":"file_size","type":"bigint","not_null":false},{"name":"checksum","type":"text","not_null":false},{"name":"error_message","type":"text","not_null":false},{"name":"metadata","type":"jsonb","not_null":true},{"name":"created_at","type":"timestamp with time zone","not_null":true}],"policies":[]}}$managed_metadata$::jsonb;
 t text; value jsonb; rel regclass; actual jsonb;
BEGIN
 FOR t,value IN SELECT * FROM jsonb_each(expected)LOOP
  rel:=to_regclass('public.'||quote_ident(t));
  IF rel IS NULL OR NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.oid=rel
   AND pg_get_userbyid(c.relowner)=value->>'owner'
   AND c.relrowsecurity=(value->>'rls')::boolean
   AND c.relforcerowsecurity=(value->>'force_rls')::boolean)THEN
   RAISE EXCEPTION 'Managed table contract changed: %',t;END IF;
  SELECT jsonb_agg(jsonb_build_object('name',a.attname,'type',format_type(a.atttypid,a.atttypmod),'not_null',a.attnotnull)ORDER BY a.attnum)
  INTO actual FROM pg_attribute a WHERE a.attrelid=rel AND a.attnum>0 AND NOT a.attisdropped;
  IF actual IS DISTINCT FROM value->'columns' THEN RAISE EXCEPTION 'Managed columns changed: %',t;END IF;
  SELECT COALESCE(jsonb_agg(to_jsonb(p)ORDER BY p.policyname),'[]'::jsonb)INTO actual
  FROM pg_policies p WHERE p.schemaname='public'AND p.tablename=t;
  IF actual IS DISTINCT FROM value->'policies' THEN RAISE EXCEPTION 'Unknown overlapping policies: %',t;END IF;
 END LOOP;
END $catalog_contract$;

SET LOCAL search_path=pg_catalog;
DO $$ BEGIN IF current_database()<>current_setting('agentis.release_database',true) OR current_user<>'postgres' OR session_user<>'postgres' OR current_setting('server_version_num')::int<>170006 OR current_setting('agentis.release_business_execution_requested',true)IS DISTINCT FROM'approved' THEN RAISE EXCEPTION 'Isolated complement prerequisites required';END IF;END $$;
-- Replace the original access, rather than adding permissive policies to it.
DO $$DECLARE t text;p record;c record;BEGIN
 FOREACH t IN ARRAY ARRAY['planning_columns','planning_requirements','agent_historique','legal_settings','licenses','external_data_sources','security_audit_logs','system_backups']LOOP
  EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
  FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public'AND tablename=t LOOP EXECUTE format('DROP POLICY %I ON public.%I',p.policyname,t);END LOOP;
  EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC,anon,authenticated',t);
  FOR c IN SELECT attname FROM pg_attribute WHERE attrelid=('public.'||t)::regclass AND attnum>0 AND NOT attisdropped LOOP EXECUTE format('REVOKE ALL (%I) ON public.%I FROM PUBLIC,anon,authenticated',c.attname,t);END LOOP;
 END LOOP;
END $$;
CREATE FUNCTION private.agentis_planning_reference_scope_v1(sid bigint,stid bigint DEFAULT NULL,write_access boolean DEFAULT false)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1(); sc jsonb:=ctx->'scope';
BEGIN
 IF ctx->'complete' IS DISTINCT FROM'true'::jsonb OR ctx->'active' IS DISTINCT FROM'true'::jsonb OR ctx->>'user_id' IS DISTINCT FROM auth.uid()::text THEN RAISE EXCEPTION 'Reference authorization unverifiable' USING ERRCODE='42501';END IF;
 IF NOT((ctx->'permissions') ? 'planning.view' OR(ctx->'permissions') ? '*')THEN RETURN false;END IF;
 IF write_access AND NOT((ctx->'permissions') ? 'planning.edit' OR(ctx->'permissions') ? '*')THEN RETURN false;END IF;
 IF stid IS NULL THEN SELECT structure_id INTO stid FROM public.sites WHERE id=sid;END IF;
 RETURN CASE sc->>'type'
 WHEN'global'THEN true
 WHEN'structure'THEN COALESCE((sc->'structureIds') ? stid::text,false)
 WHEN'site'THEN EXISTS(SELECT 1 FROM public.sites s WHERE s.structure_id=stid AND(sid IS NULL OR s.id=sid)AND(sc->'siteIds') ? s.id::text)
 WHEN'service'THEN NOT write_access AND EXISTS(SELECT 1 FROM public.agents a JOIN public.sites s ON s.id=a.site_id WHERE s.structure_id=stid AND(sid IS NULL OR s.id=sid)AND(sc->'serviceIds') ? a.service_id::text)
 WHEN'self'THEN NOT write_access AND EXISTS(SELECT 1 FROM public.agents a JOIN public.sites s ON s.id=a.site_id WHERE s.structure_id=stid AND(sid IS NULL OR s.id=sid)AND a.id::text=sc->>'agentId')
 ELSE false END;
END $$;
REVOKE ALL ON FUNCTION private.agentis_planning_reference_scope_v1(bigint,bigint,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_planning_reference_scope_v1(bigint,bigint,boolean) TO authenticated;
GRANT SELECT,INSERT,UPDATE ON public.planning_requirements,public.planning_columns TO authenticated;
GRANT DELETE ON public.planning_requirements TO authenticated;
CREATE POLICY complement_requirements_delete ON public.planning_requirements FOR DELETE TO authenticated USING(private.agentis_planning_reference_scope_v1(site_id,NULL,true));
CREATE POLICY complement_requirements_read ON public.planning_requirements FOR SELECT TO authenticated USING(private.agentis_planning_reference_scope_v1(site_id));
CREATE POLICY complement_requirements_insert ON public.planning_requirements FOR INSERT TO authenticated WITH CHECK(private.agentis_planning_reference_scope_v1(site_id,NULL,true));
CREATE POLICY complement_requirements_update ON public.planning_requirements FOR UPDATE TO authenticated USING(private.agentis_planning_reference_scope_v1(site_id,NULL,true))WITH CHECK(private.agentis_planning_reference_scope_v1(site_id,NULL,true));
CREATE POLICY complement_columns_read ON public.planning_columns FOR SELECT TO authenticated USING(private.agentis_planning_reference_scope_v1(NULL,structure_id));
-- Existing column configuration writes are reserved to active standard super_admin.
CREATE POLICY complement_columns_insert ON public.planning_columns FOR INSERT TO authenticated WITH CHECK((public.agentis_effective_permissions_v1()->>'role')='super_admin' AND(public.agentis_effective_permissions_v1()->>'custom_role_id')IS NULL);
CREATE POLICY complement_columns_update ON public.planning_columns FOR UPDATE TO authenticated USING((public.agentis_effective_permissions_v1()->>'role')='super_admin' AND(public.agentis_effective_permissions_v1()->>'custom_role_id')IS NULL)WITH CHECK((public.agentis_effective_permissions_v1()->>'role')='super_admin' AND(public.agentis_effective_permissions_v1()->>'custom_role_id')IS NULL);
DO $$ DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['planning_columns','planning_requirements','agent_historique']LOOP
 EXECUTE format('REVOKE ALL ON SEQUENCE %s FROM PUBLIC,anon,authenticated',pg_get_serial_sequence('public.'||t,'id'));
 IF t<>'agent_historique' THEN EXECUTE format('GRANT USAGE ON SEQUENCE %s TO authenticated',pg_get_serial_sequence('public.'||t,'id'));END IF;
END LOOP;END $$;
-- History is append-only and server-authored, never supplied by a browser.
GRANT SELECT ON public.agent_historique TO authenticated;
CREATE FUNCTION private.agentis_rh_history_visible_v1(aid bigint,event_type text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1();a public.agents; m text;t text:=upper(COALESCE(event_type,''));
BEGIN
 SELECT * INTO a FROM public.agents WHERE id=aid;
 IF NOT FOUND OR private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id))IS DISTINCT FROM true THEN RETURN false;END IF;
 m:=CASE WHEN t LIKE'%FORMATION%'THEN'formations' WHEN t LIKE'%HABILITATION%'THEN'habilitations'
 WHEN t LIKE'%COMPETENCE%'OR t LIKE'%CONTRAT%'THEN'agents' WHEN t LIKE'%DOCUMENT%'THEN'documents'
 WHEN t LIKE'%MEDICAL%'THEN'visites_medicales' WHEN t LIKE'%ABSENCE%'THEN'absences' WHEN t LIKE'%PLANNING%'THEN'planning'
 WHEN t LIKE'%AGENT%'OR t LIKE'%FICHE%'THEN'agents' ELSE NULL END;
 IF m IS NULL THEN RETURN(ctx->'permissions') ? '*';END IF;
 RETURN(ctx->'permissions') ? '*' OR(ctx->'permissions') ? (m||'.view')
 OR(m='agents' AND t IN('AGENTS','AGENT_COORDONNEES')AND ctx->>'custom_role_id' IS NULL AND ctx->>'role'='agent'AND a.id::text=ctx->'scope'->>'agentId');
END $$;
REVOKE ALL ON FUNCTION private.agentis_rh_history_visible_v1(bigint,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_rh_history_visible_v1(bigint,text) TO authenticated;
CREATE POLICY complement_history_read ON public.agent_historique FOR SELECT TO authenticated USING(private.agentis_rh_history_visible_v1(agent_id,type));
CREATE FUNCTION private.agentis_record_rh_history_v1()RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE aid bigint;rowdata jsonb;
BEGIN
 IF TG_OP='UPDATE'AND NEW IS NOT DISTINCT FROM OLD THEN RETURN NEW;END IF;
 rowdata:=CASE WHEN TG_OP='DELETE'THEN to_jsonb(OLD)ELSE to_jsonb(NEW)END;
 aid:=(rowdata->>CASE WHEN TG_TABLE_NAME='agents'THEN'id'ELSE'agent_id'END)::bigint;
 IF auth.uid()IS NOT NULL AND aid IS NOT NULL AND EXISTS(SELECT 1 FROM public.agents WHERE id=aid)THEN
 INSERT INTO public.agent_historique(agent_id,type,description,utilisateur,date_evenement)
 VALUES(aid,TG_TABLE_NAME,TG_TABLE_NAME||' : '||TG_OP,auth.uid()::text,current_date);
 END IF;
 RETURN CASE WHEN TG_OP='DELETE'THEN OLD ELSE NEW END;
END $$;
REVOKE ALL ON FUNCTION private.agentis_record_rh_history_v1() FROM PUBLIC,anon,authenticated;
DO $$ DECLARE t text;BEGIN FOREACH t IN ARRAY ARRAY['agents','agent_coordonnees','agent_documents','agent_formations','agent_habilitations','agent_visites_medicales','agent_competences','agent_contrats','absences']LOOP
 EXECUTE format('CREATE TRIGGER complement_rh_history AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.agentis_record_rh_history_v1()',t);
END LOOP;END $$;
-- The five administrative tables have no ordinary-role policies in the CSV.
-- Keep this denial. Their existing server APIs retain their existing checks.

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(15,'99c4dc548adb4f99d5cf8319550aeda25cda2ee4dd63b708cd7e46259bd73c63');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 15,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_planning_reference_scope_v1','private.agentis_record_rh_history_v1','private.agentis_rh_history_visible_v1');
COMMIT;
