-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 13/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/periscolaire-security-v1.sql; SHA256 c170cd0a37701baeb3a249c8859438ce3d03550e676b73e3430664e2462874ae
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'c170cd0a37701baeb3a249c8859438ce3d03550e676b73e3430664e2462874ae'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 13<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>12
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=12 AND source_sha256='f9c2b3a5c83d40ef313c9a46f6c3fa70fee2205902e7f5cb391a860d7691b83e') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $$ BEGIN IF current_database()<>current_setting('agentis.release_database',true) OR current_user<>'postgres' OR session_user<>'postgres'
 OR current_setting('server_version_num')::int<>170006
 OR current_setting('agentis.release_business_execution_requested',true) IS DISTINCT FROM 'approved'
 OR to_regprocedure('private.agentis_absence_overlap_v1(public.absences,date,time,time)') IS NULL
 THEN RAISE EXCEPTION 'Reviewed isolated periscolaire prerequisites required'; END IF; END $$;
-- Intentional concurrency/audit extensions, not asserted historical metadata.
ALTER TABLE public.periscolaire_activites ADD COLUMN version bigint NOT NULL DEFAULT 1,
 ADD COLUMN created_by uuid, ADD COLUMN client_request_id uuid, ADD COLUMN request_payload jsonb;
CREATE UNIQUE INDEX periscolaire_creation_retry ON public.periscolaire_activites(created_by,client_request_id);
CREATE TABLE private.agentis_periscolaire_audit(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, actor uuid NOT NULL, at timestamptz NOT NULL DEFAULT clock_timestamp(),
 source text NOT NULL, operation text NOT NULL, before_row jsonb, after_row jsonb);
CREATE TABLE private.agentis_periscolaire_receipts(
 actor uuid NOT NULL, request_id uuid NOT NULL, payload jsonb NOT NULL, activity_id bigint NOT NULL,
 PRIMARY KEY(actor,request_id));
REVOKE ALL ON private.agentis_periscolaire_audit,private.agentis_periscolaire_receipts FROM PUBLIC,anon,authenticated;
REVOKE ALL ON SEQUENCE private.agentis_periscolaire_audit_id_seq FROM PUBLIC,anon,authenticated;
-- Read-only bypass of masked membership data, never a business write bypass.
CREATE FUNCTION private.agentis_periscolaire_agent_scope_v1(ctx jsonb,aid bigint,d date) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.agents a WHERE a.id=aid AND(
 private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id))
 OR EXISTS(SELECT 1 FROM public.agent_affectations aa WHERE aa.agent_id=a.id AND aa.actif
 AND(aa.date_debut IS NULL OR aa.date_debut<=d)AND(aa.date_fin IS NULL OR aa.date_fin>=d)
 AND(aa.date_debut IS NULL OR aa.date_fin IS NULL OR aa.date_debut<=aa.date_fin)
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',aa.site_id,'service_id',aa.service_id)))));
$$;
CREATE FUNCTION private.agentis_periscolaire_allowed_v1(action text,row_value jsonb) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1(); st text:=ctx->'scope'->>'type';
BEGIN
 IF NOT((ctx->'permissions') ? ('periscolaire.'||action) OR(ctx->'permissions') ? '*') THEN RETURN false; END IF;
 IF st='global' THEN RETURN true; END IF;
 IF row_value->>'site_id' IS NULL THEN RETURN false; END IF;
 IF st='structure' THEN RETURN EXISTS(SELECT 1 FROM public.sites s WHERE s.id=(row_value->>'site_id')::bigint
 AND(ctx->'scope'->'structureIds') ? s.structure_id::text); END IF;
 IF st='site' THEN RETURN(ctx->'scope'->'siteIds') ? (row_value->>'site_id'); END IF;
 IF st IN('self','service') THEN
 RETURN (row_value->>'responsable_agent_id' IS NOT NULL AND private.agentis_periscolaire_agent_scope_v1(ctx,(row_value->>'responsable_agent_id')::bigint,(row_value->>'date')::date))
 OR EXISTS(SELECT 1 FROM public.periscolaire_accompagnants c WHERE c.activite_id=(row_value->>'id')::bigint
 AND private.agentis_periscolaire_agent_scope_v1(ctx,c.agent_id,(row_value->>'date')::date));
 END IF; RETURN false;
END $$;
CREATE FUNCTION private.agentis_periscolaire_parent_allowed_v1(action text,aid bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT COALESCE((SELECT private.agentis_periscolaire_allowed_v1(action,to_jsonb(a)) FROM public.periscolaire_activites a WHERE a.id=aid),false);
$$;
-- Complete minimal eligibility; no HR details returned. Additional assignments
-- authorize candidate evaluation only, never reads of the personnel file.
CREATE FUNCTION private.agentis_periscolaire_candidate_v1(aid bigint,a public.periscolaire_activites) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1();
BEGIN
 -- Freeze the facts used for this decision until transaction completion; no HR details escape.
 PERFORM 1 FROM public.agents WHERE id=aid FOR SHARE;
 PERFORM 1 FROM public.agent_affectations WHERE agent_id=aid ORDER BY id FOR SHARE;
 IF NOT private.agentis_periscolaire_agent_scope_v1(ctx,aid,a.date) OR NOT EXISTS(SELECT 1 FROM public.agents x WHERE x.id=aid AND x.statut='Actif') THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=aid AND private.agentis_absence_overlap_v1(x,a.date,a.heure_depart,a.heure_retour)) THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.periscolaire_activites x WHERE x.id<>a.id AND x.date=a.date AND x.statut<>'Annulée'
 AND(x.responsable_agent_id=aid OR EXISTS(SELECT 1 FROM public.periscolaire_accompagnants c WHERE c.activite_id=x.id AND c.agent_id=aid))
 AND(a.heure_depart IS NULL OR a.heure_retour IS NULL OR x.heure_depart IS NULL OR x.heure_retour IS NULL OR(a.heure_depart<x.heure_retour AND x.heure_depart<a.heure_retour))) THEN RETURN false; END IF;
 RETURN true;
END $$;
-- Same planning-first order as absence/import: serialize constraint checks and
-- prevent reverse-lock deadlocks. Raw requests must also take this lock.
CREATE FUNCTION private.agentis_periscolaire_lock_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$ BEGIN
 LOCK TABLE public.planning_journalier IN SHARE ROW EXCLUSIVE MODE NOWAIT; RETURN NULL;
END $$;
CREATE FUNCTION private.agentis_periscolaire_guard_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE act text:=CASE TG_OP WHEN 'INSERT' THEN 'create' WHEN 'UPDATE' THEN 'edit' ELSE 'delete' END;
 a public.periscolaire_activites; c record; ctx jsonb:=public.agentis_effective_permissions_v1();
BEGIN
 IF TG_RELID='public.periscolaire_activites'::regclass THEN
  IF TG_OP<>'INSERT' AND NOT private.agentis_periscolaire_allowed_v1(act,to_jsonb(OLD)) THEN RAISE EXCEPTION 'Activité hors permission ou périmètre' USING ERRCODE='42501'; END IF;
  IF TG_OP<>'DELETE' THEN
   PERFORM 1 FROM public.sites WHERE id=NEW.site_id FOR SHARE;
   IF NEW.date IS NULL OR NOT isfinite(NEW.date) THEN RAISE EXCEPTION 'Date finie obligatoire' USING ERRCODE='22023'; END IF;
   IF NOT private.agentis_periscolaire_allowed_v1(act,to_jsonb(NEW)) THEN RAISE EXCEPTION 'Nouveau périmètre refusé' USING ERRCODE='42501'; END IF;
   IF TG_OP='INSERT' THEN NEW.created_by:=auth.uid(); NEW.version:=1;
    IF NEW.site_id IS NULL OR NEW.client_request_id IS NULL THEN RAISE EXCEPTION 'Site et identifiant de tentative obligatoires' USING ERRCODE='22023'; END IF;
   ELSE
    IF NEW.id<>OLD.id OR NEW.created_by IS DISTINCT FROM OLD.created_by OR NEW.client_request_id IS DISTINCT FROM OLD.client_request_id OR NEW.request_payload IS DISTINCT FROM OLD.request_payload
     OR NEW.version<>OLD.version+1 THEN RAISE EXCEPTION 'Version obsolète ou identité modifiée : rechargez' USING ERRCODE='PT409'; END IF;
   END IF;
   IF NEW.site_id IS NOT NULL AND(TG_OP='INSERT' OR NEW.site_id IS DISTINCT FROM OLD.site_id OR NEW.date IS DISTINCT FROM OLD.date OR NEW.responsable_agent_id IS DISTINCT FROM OLD.responsable_agent_id OR NEW.heure_depart IS DISTINCT FROM OLD.heure_depart OR NEW.heure_retour IS DISTINCT FROM OLD.heure_retour OR(OLD.statut='Annulée' AND NEW.statut<>'Annulée'))
    AND NOT EXISTS(SELECT 1 FROM public.sites s WHERE s.id=NEW.site_id AND s.actif) THEN RAISE EXCEPTION 'Site inactif : nouvelle affectation interdite' USING ERRCODE='22023'; END IF;
   IF NEW.statut<>'Annulée' AND(TG_OP='INSERT' OR NEW.site_id IS DISTINCT FROM OLD.site_id OR NEW.date IS DISTINCT FROM OLD.date OR NEW.heure_depart IS DISTINCT FROM OLD.heure_depart OR NEW.heure_retour IS DISTINCT FROM OLD.heure_retour OR NEW.responsable_agent_id IS DISTINCT FROM OLD.responsable_agent_id OR OLD.statut='Annulée') THEN
    IF NEW.responsable_agent_id IS NOT NULL AND NOT private.agentis_periscolaire_candidate_v1(NEW.responsable_agent_id,NEW) THEN RAISE EXCEPTION 'Responsable indisponible ou hors périmètre' USING ERRCODE='42501'; END IF;
    FOR c IN SELECT agent_id FROM public.periscolaire_accompagnants WHERE activite_id=NEW.id LOOP
     IF NOT private.agentis_periscolaire_candidate_v1(c.agent_id,NEW) THEN RAISE EXCEPTION 'Accompagnant indisponible ou hors du nouveau périmètre' USING ERRCODE='42501'; END IF;
    END LOOP;
   END IF;
  END IF;
 ELSIF TG_RELID='public.periscolaire_accompagnants'::regclass THEN
  IF TG_OP<>'INSERT' AND NOT private.agentis_periscolaire_parent_allowed_v1('edit',OLD.activite_id) THEN
   -- Native FK cascade only, after an authorized parent deletion.
   IF NOT(TG_OP='DELETE' AND pg_trigger_depth()>1 AND NOT EXISTS(SELECT 1 FROM public.periscolaire_activites WHERE id=OLD.activite_id)) THEN RAISE EXCEPTION 'Retrait hors permission ou périmètre' USING ERRCODE='42501'; END IF;
  END IF;
  IF TG_OP<>'DELETE' THEN
   SELECT * INTO STRICT a FROM public.periscolaire_activites WHERE id=NEW.activite_id;
   PERFORM 1 FROM public.sites WHERE id=a.site_id FOR SHARE;
   IF NOT private.agentis_periscolaire_parent_allowed_v1('edit',NEW.activite_id)
    OR NOT EXISTS(SELECT 1 FROM public.sites WHERE id=a.site_id AND actif)
    OR NOT private.agentis_periscolaire_candidate_v1(NEW.agent_id,a) THEN RAISE EXCEPTION 'Affectation refusée : permission, périmètre, site ou disponibilité' USING ERRCODE='42501'; END IF;
  END IF;
 ELSE RAISE EXCEPTION 'Source inconnue'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
END $$;
CREATE FUNCTION private.agentis_periscolaire_bump_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE aid bigint; n integer; BEGIN
 FOR aid IN SELECT DISTINCT v FROM unnest(ARRAY[CASE WHEN TG_OP<>'INSERT' THEN OLD.activite_id END,CASE WHEN TG_OP<>'DELETE' THEN NEW.activite_id END])v WHERE v IS NOT NULL ORDER BY v LOOP
  IF EXISTS(SELECT 1 FROM public.periscolaire_activites WHERE id=aid) THEN
   UPDATE public.periscolaire_activites SET version=version+1 WHERE id=aid;
   GET DIAGNOSTICS n=ROW_COUNT; IF n<>1 THEN RAISE EXCEPTION 'Activité non modifiée' USING ERRCODE='42501'; END IF;
  END IF;
 END LOOP; RETURN NULL; END $$;
CREATE TRIGGER agentis_periscolaire_bump AFTER INSERT OR UPDATE OR DELETE ON public.periscolaire_accompagnants
FOR EACH ROW EXECUTE FUNCTION private.agentis_periscolaire_bump_v1();
CREATE FUNCTION private.agentis_periscolaire_audit_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$ BEGIN
 IF TG_RELID NOT IN('public.periscolaire_activites'::regclass,'public.periscolaire_accompagnants'::regclass) THEN RAISE EXCEPTION 'Source inconnue'; END IF;
 INSERT INTO private.agentis_periscolaire_audit(actor,source,operation,before_row,after_row)
 VALUES(auth.uid(),TG_TABLE_NAME,TG_OP,CASE WHEN TG_OP<>'INSERT' THEN to_jsonb(OLD) END,CASE WHEN TG_OP<>'DELETE' THEN to_jsonb(NEW) END);
 IF TG_OP='DELETE' AND TG_RELID='public.periscolaire_activites'::regclass THEN
  INSERT INTO private.agentis_periscolaire_receipts SELECT OLD.created_by,OLD.client_request_id,OLD.request_payload,OLD.id
  WHERE OLD.created_by IS NOT NULL AND OLD.client_request_id IS NOT NULL ON CONFLICT DO NOTHING;
 END IF;
 RETURN NULL;
END $$;
-- No public direct access to confidential comments or idempotency payloads.
DO $$ DECLARE t text; pol record; col record; BEGIN
 FOREACH t IN ARRAY ARRAY['periscolaire_activites','periscolaire_accompagnants'] LOOP
  FOR pol IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename=t LOOP
   EXECUTE format('DROP POLICY %I ON public.%I',pol.policyname,t); END LOOP;
  EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC,anon,authenticated',t);
  FOR col IN SELECT attname FROM pg_attribute WHERE attrelid=('public.'||t)::regclass AND attnum>0 AND NOT attisdropped LOOP
   EXECUTE format('REVOKE ALL (%I) ON public.%I FROM PUBLIC,anon,authenticated',col.attname,t); END LOOP;
  EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('GRANT INSERT, UPDATE, DELETE ON public.%I TO authenticated',t);
  EXECUTE format('CREATE TRIGGER agentis_periscolaire_lock BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH STATEMENT EXECUTE FUNCTION private.agentis_periscolaire_lock_v1()',t);
  EXECUTE format('CREATE TRIGGER agentis_periscolaire_guard BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.agentis_periscolaire_guard_v1()',t);
  EXECUTE format('CREATE TRIGGER agentis_periscolaire_audit AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.agentis_periscolaire_audit_v1()',t);
 END LOOP;
END $$;
GRANT SELECT(id,nom,date,heure_depart,heure_retour,site_id,responsable_agent_id,lieu,transport,nombre_enfants,ratio_enfants_par_accompagnant,accompagnants_requis,statut,created_at,updated_at,version,created_by,client_request_id) ON public.periscolaire_activites TO authenticated;
GRANT SELECT(id,activite_id,agent_id,role,created_at) ON public.periscolaire_accompagnants TO authenticated;
REVOKE ALL ON SEQUENCE public.periscolaire_activites_id_seq,public.periscolaire_accompagnants_id_seq FROM PUBLIC,anon,authenticated;
GRANT USAGE ON SEQUENCE public.periscolaire_activites_id_seq,public.periscolaire_accompagnants_id_seq TO authenticated;
CREATE POLICY periscolaire_read ON public.periscolaire_activites FOR SELECT TO authenticated USING(private.agentis_periscolaire_allowed_v1('view',to_jsonb(periscolaire_activites)));
CREATE POLICY periscolaire_create ON public.periscolaire_activites FOR INSERT TO authenticated WITH CHECK(private.agentis_periscolaire_allowed_v1('create',to_jsonb(periscolaire_activites)));
CREATE POLICY periscolaire_edit ON public.periscolaire_activites FOR UPDATE TO authenticated USING(private.agentis_periscolaire_allowed_v1('edit',to_jsonb(periscolaire_activites))) WITH CHECK(private.agentis_periscolaire_allowed_v1('edit',to_jsonb(periscolaire_activites)));
CREATE POLICY periscolaire_delete ON public.periscolaire_activites FOR DELETE TO authenticated USING(private.agentis_periscolaire_allowed_v1('delete',to_jsonb(periscolaire_activites)));
CREATE POLICY periscolaire_chaperone_read ON public.periscolaire_accompagnants FOR SELECT TO authenticated USING(private.agentis_periscolaire_parent_allowed_v1('view',activite_id));
CREATE POLICY periscolaire_chaperone_create ON public.periscolaire_accompagnants FOR INSERT TO authenticated WITH CHECK(private.agentis_periscolaire_parent_allowed_v1('edit',activite_id));
CREATE POLICY periscolaire_chaperone_edit ON public.periscolaire_accompagnants FOR UPDATE TO authenticated USING(private.agentis_periscolaire_parent_allowed_v1('edit',activite_id)) WITH CHECK(private.agentis_periscolaire_parent_allowed_v1('edit',activite_id));
CREATE POLICY periscolaire_chaperone_delete ON public.periscolaire_accompagnants FOR DELETE TO authenticated USING(private.agentis_periscolaire_parent_allowed_v1('edit',activite_id));
CREATE FUNCTION private.agentis_periscolaire_projection_v1(a public.periscolaire_activites) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT (to_jsonb(a)-'request_payload'-'created_by'-'client_request_id')||jsonb_build_object('id',a.id::text,'site_id',a.site_id::text,'responsable_agent_id',a.responsable_agent_id::text,
 'commentaire',CASE WHEN private.agentis_periscolaire_allowed_v1('edit',to_jsonb(a)) THEN a.commentaire ELSE NULL END,
 'can_edit',private.agentis_periscolaire_allowed_v1('edit',to_jsonb(a)), 'can_delete',private.agentis_periscolaire_allowed_v1('delete',to_jsonb(a)),
 'site',(SELECT jsonb_build_object('id',s.id::text,'nom',s.nom) FROM public.sites s WHERE s.id=a.site_id),
 'responsable',(SELECT jsonb_build_object('id',x.id::text,'nom',x.nom) FROM public.agents x WHERE x.id=a.responsable_agent_id),
 'accompagnants',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',c.id::text,'agent_id',c.agent_id::text,'role',c.role,'commentaire',NULL,'created_at',c.created_at,
 'agent',jsonb_build_object('id',x.id::text,'nom',x.nom)) ORDER BY c.id) FROM public.periscolaire_accompagnants c JOIN public.agents x ON x.id=c.agent_id WHERE c.activite_id=a.id),'[]'::jsonb));
$$;
CREATE FUNCTION private.agentis_periscolaire_site_reference_v1(ctx jsonb,sid bigint,d date) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('site_id',sid))
 OR ((ctx->'scope'->>'type') IN('service','self') AND EXISTS(SELECT 1 FROM public.agents a WHERE
 (a.site_id=sid AND private.agentis_periscolaire_agent_scope_v1(ctx,a.id,d))
 OR EXISTS(SELECT 1 FROM public.agent_affectations aa WHERE aa.agent_id=a.id AND aa.site_id=sid AND aa.actif
 AND(aa.date_debut IS NULL OR aa.date_debut<=d)AND(aa.date_fin IS NULL OR aa.date_fin>=d)
 AND(aa.date_debut IS NULL OR aa.date_fin IS NULL OR aa.date_debut<=aa.date_fin)
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',aa.site_id,'service_id',aa.service_id)))));
$$;
CREATE FUNCTION public.agentis_periscolaire_list_v1(on_date date DEFAULT current_date) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb:=public.agentis_effective_permissions_v1(); result jsonb;
BEGIN
 IF NOT((ctx->'permissions') ? 'periscolaire.view' OR(ctx->'permissions') ? '*') THEN RAISE EXCEPTION 'Consultation périscolaire non autorisée' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(private.agentis_periscolaire_projection_v1(a) ORDER BY a.date,a.heure_depart,a.id),'[]'::jsonb) INTO result
 FROM public.periscolaire_activites a WHERE private.agentis_periscolaire_allowed_v1('view',to_jsonb(a));
 RETURN jsonb_build_object('version',1,'complete',true,'user_id',auth.uid()::text,'activities',result,
 'can_create',(ctx->'permissions') ? 'periscolaire.create' OR(ctx->'permissions') ? '*',
 'sites',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',s.id::text,'nom',s.nom)) FROM public.sites s WHERE s.actif AND
 ((ctx->'permissions') ? 'periscolaire.create' OR(ctx->'permissions') ? '*') AND private.agentis_periscolaire_site_reference_v1(ctx,s.id,on_date)),'[]'::jsonb),
 'agents',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',a.id::text,'nom',a.nom)) FROM public.agents a WHERE a.statut='Actif' AND
 ((ctx->'permissions') ? 'periscolaire.edit' OR(ctx->'permissions') ? '*') AND private.agentis_periscolaire_agent_scope_v1(ctx,a.id,on_date)),'[]'::jsonb));
END $$;
CREATE FUNCTION private.agentis_periscolaire_replay_v1(k uuid,p jsonb) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r record; BEGIN
 SELECT activity_id,payload INTO r FROM private.agentis_periscolaire_receipts WHERE actor=auth.uid() AND request_id=k;
 IF FOUND THEN RAISE EXCEPTION 'Cette tentative concerne une activité supprimée ; rechargez avant toute nouvelle création' USING ERRCODE='PT409'; END IF;
 SELECT id,request_payload AS payload INTO r FROM public.periscolaire_activites WHERE created_by=auth.uid() AND client_request_id=k;
 IF FOUND THEN
  IF r.payload IS DISTINCT FROM p OR NOT private.agentis_periscolaire_parent_allowed_v1('view',r.id) THEN RAISE EXCEPTION 'Tentative déjà utilisée ou accès refusé' USING ERRCODE='PT409'; END IF;
  RETURN r.id; END IF; RETURN NULL;
END $$;
CREATE FUNCTION public.agentis_periscolaire_mutate_v1(action text,activity_id bigint DEFAULT NULL,payload jsonb DEFAULT '{}'::jsonb,expected_version bigint DEFAULT NULL,request_id uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='5s' AS $$
DECLARE a public.periscolaire_activites; replay_id bigint; changed integer; r jsonb; aid bigint; participant jsonb;
BEGIN
 LOCK TABLE public.planning_journalier IN SHARE ROW EXCLUSIVE MODE;
 IF action IS NULL OR payload IS NULL OR action NOT IN('create','update','delete','assign','remove') OR jsonb_typeof(payload)<>'object' THEN RAISE EXCEPTION 'Opération invalide' USING ERRCODE='22023'; END IF;
 IF action='create' THEN
  IF request_id IS NULL THEN RAISE EXCEPTION 'Identifiant de tentative obligatoire' USING ERRCODE='22023'; END IF;
  replay_id:=private.agentis_periscolaire_replay_v1(request_id,payload);
  IF replay_id IS NOT NULL THEN
   RETURN jsonb_build_object('version',1,'complete',true,'activity',private.agentis_periscolaire_read_one_v1(replay_id),'deleted',false); END IF;
 ELSE
  SELECT id,version INTO a.id,a.version FROM public.periscolaire_activites WHERE id=activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Activité introuvable ou accès refusé' USING ERRCODE='42501'; END IF;
  IF NOT private.agentis_periscolaire_parent_allowed_v1(CASE WHEN action='delete' THEN 'delete' ELSE 'edit' END,activity_id) THEN RAISE EXCEPTION 'Opération non autorisée dans ce périmètre' USING ERRCODE='42501'; END IF;
  IF expected_version IS NULL OR a.version<>expected_version THEN RAISE EXCEPTION 'Activité modifiée entre-temps : rechargez' USING ERRCODE='PT409'; END IF;
 END IF;
 IF action IN('create','update') THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(payload) k WHERE k NOT IN('nom','date','heure_depart','heure_retour','site_id','responsable_agent_id','lieu','transport','nombre_enfants','ratio_enfants_par_accompagnant','statut','commentaire','accompagnants')) THEN RAISE EXCEPTION 'Champ non autorisé' USING ERRCODE='22023'; END IF;
  IF action='update' AND payload ? 'accompagnants' THEN RAISE EXCEPTION 'Utilisez la gestion des accompagnants' USING ERRCODE='22023'; END IF;
  IF action='create' THEN
   INSERT INTO public.periscolaire_activites(nom,date,heure_depart,heure_retour,site_id,responsable_agent_id,lieu,transport,nombre_enfants,ratio_enfants_par_accompagnant,statut,commentaire,client_request_id,request_payload)
   SELECT x.nom,x.date,x.heure_depart,x.heure_retour,x.site_id,x.responsable_agent_id,x.lieu,x.transport,COALESCE(x.nombre_enfants,0),COALESCE(x.ratio_enfants_par_accompagnant,12),COALESCE(x.statut,'Brouillon'),x.commentaire,request_id,payload
   FROM jsonb_populate_record(NULL::public.periscolaire_activites,payload)x RETURNING id INTO aid;
   IF payload ? 'accompagnants' THEN
    IF jsonb_typeof(payload->'accompagnants')<>'array' THEN RAISE EXCEPTION 'Accompagnants invalides' USING ERRCODE='22023'; END IF;
    FOR participant IN SELECT value FROM jsonb_array_elements(payload->'accompagnants') LOOP
     IF jsonb_typeof(participant)<>'object' OR participant->>'agent_id' IS NULL OR EXISTS(SELECT 1 FROM jsonb_object_keys(participant) k WHERE k NOT IN('agent_id','role','commentaire')) THEN RAISE EXCEPTION 'Accompagnant invalide' USING ERRCODE='22023'; END IF;
     INSERT INTO public.periscolaire_accompagnants(activite_id,agent_id,role,commentaire)VALUES(aid,(participant->>'agent_id')::bigint,COALESCE(participant->>'role','Accompagnant'),participant->>'commentaire');
    END LOOP;
   END IF;
  ELSE
   -- Merge under the caller's RLS; private read only after explicit edit scope.
   r:=private.agentis_periscolaire_edit_snapshot_v1(activity_id)||payload;
   UPDATE public.periscolaire_activites t SET nom=x.nom,date=x.date,heure_depart=x.heure_depart,heure_retour=x.heure_retour,site_id=x.site_id,responsable_agent_id=x.responsable_agent_id,lieu=x.lieu,transport=x.transport,nombre_enfants=x.nombre_enfants,ratio_enfants_par_accompagnant=x.ratio_enfants_par_accompagnant,statut=x.statut,commentaire=x.commentaire,version=t.version+1
   FROM jsonb_populate_record(NULL::public.periscolaire_activites,r)x WHERE t.id=activity_id RETURNING t.id INTO aid;
  END IF;
 ELSIF action='delete' THEN
  IF payload<>'{}'::jsonb THEN RAISE EXCEPTION 'Charge inutile' USING ERRCODE='22023'; END IF;
  DELETE FROM public.periscolaire_activites WHERE id=activity_id RETURNING id INTO aid;
 ELSE
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(payload) k WHERE k<>'agent_id') OR payload->>'agent_id' IS NULL THEN RAISE EXCEPTION 'Agent obligatoire' USING ERRCODE='22023'; END IF;
  IF action='assign' THEN
   INSERT INTO public.periscolaire_accompagnants(activite_id,agent_id) VALUES(activity_id,(payload->>'agent_id')::bigint) RETURNING activite_id INTO aid;
  ELSE
   DELETE FROM public.periscolaire_accompagnants WHERE activite_id=activity_id AND agent_id=(payload->>'agent_id')::bigint RETURNING activite_id INTO aid;
  END IF;
  IF aid IS NULL THEN RAISE EXCEPTION 'Aucune affectation modifiée' USING ERRCODE='PT409'; END IF;

 END IF;
 IF aid IS NULL THEN RAISE EXCEPTION 'Aucune ligne modifiée' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('version',1,'complete',true,'activity',CASE WHEN action='delete' THEN NULL ELSE private.agentis_periscolaire_read_one_v1(aid) END,'deleted',action='delete');
END $$;
CREATE FUNCTION private.agentis_periscolaire_read_one_v1(aid bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ DECLARE a public.periscolaire_activites; BEGIN
 SELECT * INTO STRICT a FROM public.periscolaire_activites WHERE id=aid;
 IF NOT private.agentis_periscolaire_allowed_v1('view',to_jsonb(a)) THEN RAISE EXCEPTION 'Consultation refusée' USING ERRCODE='42501'; END IF;
 RETURN private.agentis_periscolaire_projection_v1(a); END $$;
CREATE FUNCTION private.agentis_periscolaire_edit_snapshot_v1(aid bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ DECLARE a public.periscolaire_activites; BEGIN
 SELECT * INTO STRICT a FROM public.periscolaire_activites WHERE id=aid;
 IF NOT private.agentis_periscolaire_allowed_v1('edit',to_jsonb(a)) THEN RAISE EXCEPTION 'Modification refusée' USING ERRCODE='42501'; END IF;
 RETURN to_jsonb(a); END $$;
-- Exhaustive ACLs for the new functions; private helpers with EXECUTE must
-- authorize from auth.uid(), never an arbitrary caller-selected identity.
DO $$ DECLARE f record; BEGIN
 FOR f IN SELECT p.oid::regprocedure AS name FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname IN('public','private') AND p.proname LIKE 'agentis_periscolaire_%' LOOP
 EXECUTE format('ALTER FUNCTION %s OWNER TO postgres',f.name);
 EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,anon,authenticated',f.name); END LOOP;
END $$;
GRANT EXECUTE ON FUNCTION private.agentis_periscolaire_allowed_v1(text,jsonb),private.agentis_periscolaire_parent_allowed_v1(text,bigint),
 private.agentis_periscolaire_replay_v1(uuid,jsonb),private.agentis_periscolaire_read_one_v1(bigint),private.agentis_periscolaire_edit_snapshot_v1(bigint),
 public.agentis_periscolaire_list_v1(date),public.agentis_periscolaire_mutate_v1(text,bigint,jsonb,bigint,uuid) TO authenticated;
ALTER FUNCTION public.calculate_periscolaire_required_chaperones(integer,integer) SET search_path=pg_catalog;
ALTER FUNCTION public.set_periscolaire_activity_values() SET search_path=pg_catalog;
REVOKE ALL ON FUNCTION public.calculate_periscolaire_required_chaperones(integer,integer),public.set_periscolaire_activity_values() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.calculate_periscolaire_required_chaperones(integer,integer) TO authenticated;

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(13,'c170cd0a37701baeb3a249c8859438ce3d03550e676b73e3430664e2462874ae');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 13,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_periscolaire_agent_scope_v1','private.agentis_periscolaire_allowed_v1','private.agentis_periscolaire_audit_v1','private.agentis_periscolaire_bump_v1','private.agentis_periscolaire_candidate_v1','private.agentis_periscolaire_edit_snapshot_v1','private.agentis_periscolaire_guard_v1','private.agentis_periscolaire_lock_v1','private.agentis_periscolaire_parent_allowed_v1','private.agentis_periscolaire_projection_v1','private.agentis_periscolaire_read_one_v1','private.agentis_periscolaire_replay_v1','private.agentis_periscolaire_site_reference_v1','public.agentis_periscolaire_list_v1','public.agentis_periscolaire_mutate_v1');
COMMIT;
