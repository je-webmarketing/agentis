-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 10/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/replacement-finalization-v2.sql; SHA256 2fcd649368346ff562f38f0f36b20ccbf77c76780e7cc6c929f87b3849e48a8f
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '2fcd649368346ff562f38f0f36b20ccbf77c76780e7cc6c929f87b3849e48a8f'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 10<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>9
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=9 AND source_sha256='ed9ca5c06183e048b69e18df6c50c20ce91783db80dc68e12559973a4dbe4f55') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $$ BEGIN
 IF current_database()<>current_setting('agentis.release_database',true)OR current_user<>'postgres'OR session_user<>'postgres'
 OR current_setting('server_version_num')::int<>170006
 OR current_setting('agentis.release_business_execution_requested',true)IS DISTINCT FROM'approved'
 OR to_regprocedure('public.agentis_replacement_facts_v1(bigint)')IS NULL THEN
 RAISE EXCEPTION 'Reviewed local replacement prerequisites required';END IF;
END $$;
-- A confirmed additional assignment authorizes only this projection, never the
-- underlying personnel records. Dates are the vacancy date, NOT the server day.
CREATE FUNCTION private.agentis_candidate_on_date_v2(candidate bigint,on_date date,target_site bigint,target_service bigint)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF on_date IS NULL THEN RETURN false;END IF;
 RETURN EXISTS(SELECT 1 FROM public.agents a WHERE a.id=candidate AND a.statut='Actif'AND(
 ((a.site_id IS NULL OR EXISTS(SELECT 1 FROM public.sites s WHERE s.id=a.site_id AND s.actif))
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',a.site_id,'service_id',a.service_id))IS TRUE)
 OR EXISTS(SELECT 1 FROM public.agent_affectations aa WHERE aa.agent_id=a.id AND aa.actif
 AND(aa.date_debut IS NULL OR aa.date_debut<=on_date)AND(aa.date_fin IS NULL OR aa.date_fin>=on_date)
 AND(aa.date_debut IS NULL OR aa.date_fin IS NULL OR aa.date_debut<=aa.date_fin)
 AND(aa.site_id IS NULL OR(aa.site_id=target_site AND EXISTS(SELECT 1 FROM public.sites s WHERE s.id=aa.site_id AND s.actif)))
 AND(aa.service_id IS NULL OR aa.service_id=target_service)
 AND(aa.site_id IS NOT NULL OR aa.service_id IS NOT NULL)
 AND private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('agent_id',a.id,'site_id',aa.site_id,'service_id',aa.service_id))IS TRUE)));
END $$;
ALTER FUNCTION private.agentis_candidate_on_date_v2(bigint,date,bigint,bigint)OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_candidate_on_date_v2(bigint,date,bigint,bigint)FROM PUBLIC,anon,authenticated;

-- New audit metadata (an intentional schema addition, NOT claimed CSV metadata).
-- It permits checking BOTH historical scopes, even after deletion/reassignment.
ALTER TABLE public.planning_history ADD COLUMN scope_before jsonb,ADD COLUMN scope_after jsonb;
CREATE FUNCTION private.agentis_audit_scope_v2(row_value jsonb)RETURNS jsonb
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT CASE WHEN row_value IS NULL THEN NULL ELSE jsonb_build_object('site_id',row_value->'site_id',
 'service_id',row_value->'service_id','agent_id',row_value->'agent_id',
 'agent_initial_id',row_value->'agent_initial_id','est_poste_vacant',row_value->'est_poste_vacant')END;
$$;
REVOKE ALL ON FUNCTION private.agentis_audit_scope_v2(jsonb)FROM PUBLIC,anon,authenticated;
CREATE FUNCTION private.agentis_audit_scope_allowed_v2(action text,row_scope jsonb)RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT row_scope IS NOT NULL AND private.agentis_planning_authorized_v1(action,
 (row_scope->>'site_id')::bigint,(row_scope->>'service_id')::bigint,(row_scope->>'agent_id')::bigint,
 (row_scope->>'agent_initial_id')::bigint,(row_scope->>'est_poste_vacant')::boolean);
$$;
REVOKE ALL ON FUNCTION private.agentis_audit_scope_allowed_v2(text,jsonb)FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION private.agentis_record_planning_history_v1()RETURNS trigger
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
 ancien_statut,nouveau_statut,commentaire,utilisateur_id,created_at,scope_before,scope_after)
 VALUES(COALESCE((after_row->>'id')::bigint,(before_row->>'id')::bigint),
 COALESCE((after_row->>'agent_id')::bigint,(before_row->>'agent_id')::bigint),action_name,
 COALESCE((after_row->>'date')::date,(before_row->>'date')::date),
 (before_row->>'site_id')::bigint,(after_row->>'site_id')::bigint,before_row->>'service',after_row->>'service',
 (before_row->>'heure_debut')::time,(after_row->>'heure_debut')::time,(before_row->>'heure_fin')::time,(after_row->>'heure_fin')::time,
 before_row->>'statut',after_row->>'statut',COALESCE(after_row->>'commentaire',before_row->>'commentaire'),auth.uid(),clock_timestamp(),private.agentis_audit_scope_v2(before_row),private.agentis_audit_scope_v2(after_row));
 RETURN NULL;
END; $audit$;

CREATE OR REPLACE FUNCTION private.agentis_history_visible_v1(h public.planning_history)RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF NOT((ctx->'permissions') ? 'planning.view'OR(ctx->'permissions') ? '*')THEN RETURN false;END IF;
 IF h.scope_before IS NOT NULL OR h.scope_after IS NOT NULL THEN
 RETURN(h.scope_before IS NULL OR private.agentis_audit_scope_allowed_v2('select',h.scope_before))
 AND(h.scope_after IS NULL OR private.agentis_audit_scope_allowed_v2('select',h.scope_after));END IF;
 -- Existing history was not retroactively certified or enriched from current data.
 IF ctx->'scope'->>'type'='global'THEN RETURN true;END IF;
 IF ctx->'scope'->>'type'='service'THEN RETURN false;END IF;
 IF ctx->'scope'->>'type'='self'THEN RETURN COALESCE(ctx->'scope'->>'agentId'=h.agent_id::text,false);END IF;
 RETURN(h.ancien_site_id IS NOT NULL OR h.nouveau_site_id IS NOT NULL)
 AND(h.ancien_site_id IS NULL OR private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('site_id',h.ancien_site_id))IS TRUE)
 AND(h.nouveau_site_id IS NULL OR private.agentis_planning_row_scope_v2(ctx,jsonb_build_object('site_id',h.nouveau_site_id))IS TRUE);
END $$;
CREATE OR REPLACE FUNCTION public.agentis_confirm_planning_audit_v1(assignment_id bigint)RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p public.planning_journalier;h public.planning_history;present boolean;
BEGIN
 -- Identity/active/custom-role failures remain explicit even with no audit rows.
 PERFORM public.agentis_effective_permissions_v1();
 SELECT * INTO h FROM public.planning_history x WHERE x.assignment_id=$1 ORDER BY x.id DESC LIMIT 1;
 IF NOT FOUND OR h.utilisateur_id IS DISTINCT FROM auth.uid()THEN RETURN false;END IF;
 SELECT * INTO p FROM public.planning_journalier WHERE id=$1;present:=FOUND;
 IF NOT present THEN
 RETURN h.action='suppression'AND h.scope_after IS NULL AND h.scope_before IS NOT NULL
 AND private.agentis_audit_scope_allowed_v2('delete',h.scope_before)
 AND private.agentis_audit_scope_allowed_v2('select',h.scope_before);
 END IF;
 IF NOT private.agentis_planning_authorized_v1('select',p.site_id,p.service_id,p.agent_id,p.agent_initial_id,p.est_poste_vacant)THEN
 RAISE EXCEPTION 'Audit confirmation outside scope' USING ERRCODE='42501';END IF;
 RETURN h.scope_after=private.agentis_audit_scope_v2(to_jsonb(p))
 AND(h.scope_before IS NULL OR private.agentis_audit_scope_allowed_v2('select',h.scope_before))
 AND h.nouveau_site_id IS NOT DISTINCT FROM p.site_id AND h.date_planning=p.date
 AND h.nouveau_statut IS NOT DISTINCT FROM p.statut AND h.commentaire IS NOT DISTINCT FROM p.commentaire
 AND h.nouvelle_heure_debut IS NOT DISTINCT FROM p.heure_debut AND h.nouvelle_heure_fin IS NOT DISTINCT FROM p.heure_fin;
END $$;
CREATE OR REPLACE FUNCTION public.agentis_replacement_facts_v1(vacancy_id bigint)RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $facts$
DECLARE ctx jsonb; v public.planning_journalier; a public.agents; ids bigint[]; facts jsonb:='[]'; agents jsonb:='[]'; busy boolean; required_module text;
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
 SELECT array_agg(x.id)INTO ids FROM public.agents x WHERE private.agentis_candidate_on_date_v2(x.id,v.date,v.site_id,v.service_id);
 FOR a IN SELECT * FROM public.agents WHERE id=ANY(ids)ORDER BY id LOOP
 -- Permissions were checked above; confirmed membership authorizes minimal facts,
 -- not direct reads of the out-of-scope personnel file.
 agents:=agents||jsonb_build_array(jsonb_build_object('id',a.id,'nom',a.nom,
 'poste',(SELECT jsonb_build_object('id',p.id,'nom',p.nom)FROM public.postes p WHERE p.id=a.poste_id)));
 IF EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=a.id AND x.statut_validation='Validée'
 AND(x.date_debut IS NULL OR x.date_fin IS NULL OR x.date_fin<x.date_debut))THEN
 RAISE EXCEPTION 'Invalid validated absence dates: availability indeterminate' USING ERRCODE='22023';END IF;
 SELECT EXISTS(SELECT 1 FROM public.planning_journalier p WHERE p.agent_id=a.id AND p.date=v.date
 AND lower(btrim(COALESCE(p.statut,'')))NOT IN('absent','absence')
 AND(v.heure_debut IS NULL OR v.heure_fin IS NULL OR p.heure_debut IS NULL OR p.heure_fin IS NULL
 OR((extract(hour FROM v.heure_debut)*60+extract(minute FROM v.heure_debut))<(extract(hour FROM p.heure_fin)*60+extract(minute FROM p.heure_fin)) AND(extract(hour FROM p.heure_debut)*60+extract(minute FROM p.heure_debut))<(extract(hour FROM v.heure_fin)*60+extract(minute FROM v.heure_fin)))))INTO busy;
 facts:=facts||jsonb_build_array(jsonb_build_object('agentId',a.id,'sameSite',COALESCE(a.site_id=v.site_id,false),'sameService',COALESCE(a.service_id=v.service_id,false),'isPolyvalent',a.site_id IS NULL,'planningConflict',busy,
 'absenceConflict',EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=a.id AND x.statut_validation='Validée'AND x.date_debut<=v.date AND x.date_fin>=v.date),
 'hasValidMedicalVisit',EXISTS(SELECT 1 FROM public.agent_visites_medicales x WHERE x.agent_id=a.id AND position('inapte'IN lower(COALESCE(x.aptitude,'')))=0 AND(x.prochaine_visite IS NULL OR x.prochaine_visite>=v.date)),
 'activeContract',EXISTS(SELECT 1 FROM public.agent_contrats x WHERE x.agent_id=a.id AND(x.date_debut IS NULL OR x.date_debut<=v.date)AND(x.date_fin IS NULL OR x.date_fin>=v.date)),
 'hasFormation',EXISTS(SELECT 1 FROM public.agent_formations x WHERE x.agent_id=a.id),
 'hasHabilitation',EXISTS(SELECT 1 FROM public.agent_habilitations x WHERE x.agent_id=a.id),
 'hasCompetence',EXISTS(SELECT 1 FROM public.agent_competences x WHERE x.agent_id=a.id)));
 END LOOP;
 RETURN jsonb_build_object('version',1,'complete',true,'user_id',auth.uid()::text,'vacancy_id',v.id,'date',v.date,'agents',agents,'facts',facts);
END; $facts$;
CREATE OR REPLACE FUNCTION private.agentis_guard_planning_write_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $write$
BEGIN
 IF TG_OP IN ('UPDATE','DELETE') THEN
  IF NOT private.agentis_planning_authorized_v1(lower(TG_OP),OLD.site_id,OLD.service_id,OLD.agent_id,OLD.agent_initial_id,OLD.est_poste_vacant) THEN
   RAISE EXCEPTION 'Planning source permission/scope refused' USING ERRCODE='42501'; END IF;
 END IF;
 IF TG_OP IN ('INSERT','UPDATE') THEN
  IF NOT private.agentis_planning_authorized_v1(lower(TG_OP),NEW.site_id,NEW.service_id,NEW.agent_id,NEW.agent_initial_id,NEW.est_poste_vacant) THEN
   RAISE EXCEPTION 'Planning destination permission/scope refused' USING ERRCODE='42501'; END IF;
 END IF;
 -- Stabilize eligibility sources while confirming a new allocation. This does
 -- not grant the caller SELECT on the underlying professional/personnel tables.
 IF TG_OP IN('INSERT','UPDATE')AND NEW.agent_id IS NOT NULL THEN
 PERFORM 1 FROM public.agents a WHERE a.id=NEW.agent_id FOR SHARE;
 PERFORM 1 FROM public.agent_affectations aa WHERE aa.agent_id=NEW.agent_id ORDER BY aa.id FOR SHARE;
 END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.agent_id IS NOT NULL AND NOT private.agentis_candidate_on_date_v2(NEW.agent_id,NEW.date,NEW.site_id,NEW.service_id)THEN
   RAISE EXCEPTION 'Agent outside authorized candidates' USING ERRCODE='42501';END IF;
 ELSIF TG_OP='UPDATE'THEN
  IF NEW.agent_id IS NOT NULL AND (NEW.agent_id IS DISTINCT FROM OLD.agent_id OR ROW(NEW.date,NEW.site_id,NEW.service_id,NEW.est_poste_vacant)IS DISTINCT FROM ROW(OLD.date,OLD.site_id,OLD.service_id,OLD.est_poste_vacant))
   AND NOT private.agentis_candidate_on_date_v2(NEW.agent_id,NEW.date,NEW.site_id,NEW.service_id)THEN
   RAISE EXCEPTION 'Replacement agent outside authorized candidates' USING ERRCODE='42501';END IF;
 END IF;
 IF TG_OP='UPDATE' THEN
  IF NEW.id IS DISTINCT FROM OLD.id THEN RAISE EXCEPTION 'Planning identifier is immutable' USING ERRCODE='42501'; END IF;
 END IF;
 IF TG_OP='DELETE'THEN RETURN OLD;END IF;RETURN NEW;
END; $write$;


INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(10,'2fcd649368346ff562f38f0f36b20ccbf77c76780e7cc6c929f87b3849e48a8f');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 10,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_audit_scope_allowed_v2','private.agentis_audit_scope_v2','private.agentis_candidate_on_date_v2','private.agentis_guard_planning_write_v1','private.agentis_history_visible_v1','private.agentis_record_planning_history_v1','public.agentis_confirm_planning_audit_v1','public.agentis_replacement_facts_v1');
COMMIT;
