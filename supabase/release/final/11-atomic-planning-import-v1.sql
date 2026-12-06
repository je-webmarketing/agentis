-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 11/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/atomic-planning-import-v1.sql; SHA256 7f26633090e85e3cc054b065aa0a7d30e6c9375fd7f8711e02435c29fca02a87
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM '7f26633090e85e3cc054b065aa0a7d30e6c9375fd7f8711e02435c29fca02a87'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 11<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>10
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=10 AND source_sha256='2fcd649368346ff562f38f0f36b20ccbf77c76780e7cc6c929f87b3849e48a8f') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $$ BEGIN
 IF current_database()<>current_setting('agentis.release_database',true)OR current_user<>'postgres'OR session_user<>'postgres'
 OR current_setting('server_version_num')::int<>170006
 OR current_setting('agentis.release_business_execution_requested',true)IS DISTINCT FROM'approved'
 OR to_regprocedure('private.agentis_candidate_on_date_v2(bigint,date,bigint,bigint)')IS NULL
 OR to_regprocedure('private.agentis_record_planning_history_v1()')IS NULL THEN
 RAISE EXCEPTION 'Reviewed isolated import prerequisites required';END IF;
END $$;
-- Intentional new control tables, not claimed to come from imported metadata.
CREATE TABLE private.agentis_import_day_versions(day date PRIMARY KEY,version bigint NOT NULL);
CREATE TABLE private.agentis_import_receipts(
 actor uuid NOT NULL,request_id uuid NOT NULL,day date NOT NULL,payload_hash text NOT NULL,
 revision_before text NOT NULL,transaction_id xid8 NOT NULL,result jsonb,
 PRIMARY KEY(actor,request_id));
REVOKE ALL ON private.agentis_import_day_versions,private.agentis_import_receipts FROM PUBLIC,anon,authenticated;

-- Bind audit entries to the real pending receipt, never to a client-supplied GUC.
ALTER TABLE public.planning_history ADD COLUMN import_request_id uuid;
CREATE FUNCTION private.agentis_bind_import_audit_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$ BEGIN
 SELECT r.request_id INTO NEW.import_request_id FROM private.agentis_import_receipts r
 WHERE r.actor=auth.uid()AND r.day=NEW.date_planning AND r.transaction_id=pg_current_xact_id()AND r.result IS NULL;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.agentis_bind_import_audit_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_bind_import_audit BEFORE INSERT ON public.planning_history
FOR EACH ROW EXECUTE FUNCTION private.agentis_bind_import_audit_v1();

CREATE FUNCTION private.agentis_import_context_v1()RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ctx jsonb;permission text;
BEGIN
 ctx:=public.agentis_effective_permissions_v1();
 IF ctx->>'custom_role_id'IS NOT NULL OR ctx->>'role'NOT IN('super_admin','admin_rh')
 OR ctx->'scope'->>'type'<>'global'OR ctx->'complete'IS DISTINCT FROM'true'::jsonb
 OR ctx->>'user_id'IS DISTINCT FROM auth.uid()::text THEN
 RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501';END IF;
 FOREACH permission IN ARRAY ARRAY['planning.view','planning.create','planning.delete','agents.view','sites.view','services.view','absences.view']LOOP
 IF NOT((ctx->'permissions') ? permission OR(ctx->'permissions') ? '*')THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501';END IF;END LOOP;
 RETURN ctx;
END $$;
REVOKE ALL ON FUNCTION private.agentis_import_context_v1()FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_import_context_v1()TO authenticated;

CREATE FUNCTION private.agentis_import_date_v1(value text)RETURNS date
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE parsed date;
BEGIN
 IF value IS NULL OR value!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'THEN RAISE EXCEPTION 'INVALID_IMPORT: Date attendue YYYY-MM-DD.' USING ERRCODE='22023';END IF;
 BEGIN parsed:=value::date;EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN
 RAISE EXCEPTION 'INVALID_IMPORT: Date calendaire invalide.' USING ERRCODE='22023';END;
 IF to_char(parsed,'YYYY-MM-DD')<>value THEN RAISE EXCEPTION 'INVALID_IMPORT: Date invalide.' USING ERRCODE='22023';END IF;
 RETURN parsed;
END $$;
REVOKE ALL ON FUNCTION private.agentis_import_date_v1(text)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_import_date_v1(text)TO authenticated;

CREATE FUNCTION private.agentis_track_import_day_v1()RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE d date;old_day date;new_day date;
BEGIN
 IF TG_OP<>'INSERT'THEN old_day:=OLD.date;END IF;
 IF TG_OP<>'DELETE'THEN new_day:=NEW.date;END IF;
 FOR d IN SELECT DISTINCT x FROM unnest(ARRAY[old_day,new_day])x WHERE x IS NOT NULL ORDER BY x LOOP
 INSERT INTO private.agentis_import_day_versions(day,version)VALUES(d,1)
 ON CONFLICT(day)DO UPDATE SET version=agentis_import_day_versions.version+1;
 END LOOP;RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.agentis_track_import_day_v1()FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_track_import_day AFTER INSERT OR UPDATE OR DELETE ON public.planning_journalier
FOR EACH ROW EXECUTE FUNCTION private.agentis_track_import_day_v1();
CREATE FUNCTION private.agentis_import_revision_v1(target_day date)RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT COALESCE((SELECT version FROM private.agentis_import_day_versions WHERE day=target_day),0)::text||':'||
 encode(sha256(convert_to(COALESCE((SELECT jsonb_agg(to_jsonb(p)ORDER BY p.id)FROM public.planning_journalier p WHERE p.date=target_day),'[]'::jsonb)::text,'UTF8')),'hex');
$$;
REVOKE ALL ON FUNCTION private.agentis_import_revision_v1(date)FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.agentis_import_snapshot_v1(p_date_iso text)RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE d date;
BEGIN
 PERFORM private.agentis_import_context_v1();d:=private.agentis_import_date_v1(p_date_iso);
 RETURN jsonb_build_object('date',d,'revision',private.agentis_import_revision_v1(d));
END $$;
REVOKE ALL ON FUNCTION public.agentis_import_snapshot_v1(text)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agentis_import_snapshot_v1(text)TO authenticated;

-- Only minimal assignment rows leave this definer. Personnel constraints are
-- inspected completely here; comments/medical files are never projected.
CREATE FUNCTION private.agentis_normalize_import_v1(d date,items jsonb)RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE item jsonb;line integer:=0;a public.agents;s public.sites;service_row public.services;
 count_matches integer;rows jsonb:='[]';start_time time;end_time time;service_value bigint;
BEGIN
 PERFORM private.agentis_import_context_v1();
 IF jsonb_typeof(items)IS DISTINCT FROM'array'OR jsonb_array_length(items)=0 THEN
 RAISE EXCEPTION 'INVALID_IMPORT: Le lot doit contenir au moins une ligne.' USING ERRCODE='22023';END IF;
 FOR item IN SELECT * FROM jsonb_array_elements(items)LOOP
 line:=line+1;
 IF jsonb_typeof(item)<>'object'OR COALESCE(btrim(item->>'nom'),'')=''OR COALESCE(btrim(item->>'centre'),'')=''
 OR item->>'statut'IS NULL OR item->>'statut'NOT IN('Présent','Absent','Remplacé')THEN
 RAISE EXCEPTION 'INVALID_IMPORT: Ligne % : nom, site ou statut inexploitable.',line USING ERRCODE='22023';END IF;
 IF item->>'heure_debut'IS NULL OR item->>'heure_fin'IS NULL
 OR item->>'heure_debut'!~'^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
 OR item->>'heure_fin'!~'^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'THEN
 RAISE EXCEPTION 'INVALID_IMPORT: Ligne % : début et fin HH:MM obligatoires.',line USING ERRCODE='22023';END IF;
 start_time:=(item->>'heure_debut')::time;end_time:=(item->>'heure_fin')::time;
 IF start_time>=end_time THEN RAISE EXCEPTION 'INVALID_IMPORT: Ligne % : fin après début, sur la même journée.',line USING ERRCODE='22023';END IF;
 SELECT count(*)INTO count_matches FROM public.agents x WHERE lower(btrim(x.nom))=lower(btrim(item->>'nom'))
 AND(item->>'agent_id'IS NULL OR x.id::text=item->>'agent_id');
 IF count_matches<>1 THEN RAISE EXCEPTION 'AMBIGUOUS_IDENTITY: Ligne % : agent absent ou homonyme ; corrigez la correspondance.',line USING ERRCODE='P0001';END IF;
 SELECT * INTO a FROM public.agents x WHERE lower(btrim(x.nom))=lower(btrim(item->>'nom'))AND(item->>'agent_id'IS NULL OR x.id::text=item->>'agent_id');
 SELECT count(*)INTO count_matches FROM public.sites x WHERE lower(btrim(x.nom))=lower(btrim(item->>'centre'))AND(item->>'site_id'IS NULL OR x.id::text=item->>'site_id');
 IF count_matches<>1 THEN RAISE EXCEPTION 'AMBIGUOUS_IDENTITY: Ligne % : site absent ou ambigu ; créez-le séparément.',line USING ERRCODE='P0001';END IF;
 SELECT * INTO s FROM public.sites x WHERE lower(btrim(x.nom))=lower(btrim(item->>'centre'))AND(item->>'site_id'IS NULL OR x.id::text=item->>'site_id');
 IF s.actif IS DISTINCT FROM true OR a.statut IS DISTINCT FROM'Actif'THEN RAISE EXCEPTION 'AGENT_UNAVAILABLE: Ligne % : agent ou site désactivé.',line USING ERRCODE='P0001';END IF;
 service_value:=NULL;
 IF item->>'service_id'IS NOT NULL THEN
 SELECT * INTO service_row FROM public.services x WHERE x.id::text=item->>'service_id';
 IF NOT FOUND OR service_row.actif IS DISTINCT FROM true THEN RAISE EXCEPTION 'INVALID_IMPORT: Ligne % : service introuvable ou désactivé.',line USING ERRCODE='22023';END IF;
 service_value:=service_row.id;
 END IF;
 IF NOT private.agentis_candidate_on_date_v2(a.id,d,s.id,service_value)THEN
 RAISE EXCEPTION 'FORBIDDEN: Ligne % : rattachement agent non autorisé à cette date.',line USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM public.absences x WHERE x.agent_id=a.id AND x.statut_validation='Validée'
 AND(x.date_debut IS NULL OR x.date_fin IS NULL OR x.date_fin<x.date_debut OR(x.date_debut<=d AND x.date_fin>=d)))THEN
 RAISE EXCEPTION 'AGENT_UNAVAILABLE: Ligne % : absence validée ou dates d''absence non vérifiables.',line USING ERRCODE='P0001';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(rows)x WHERE(x->>'agent_id')::bigint=a.id
 AND(start_time<(x->>'heure_fin')::time AND(x->>'heure_debut')::time<end_time))THEN
 RAISE EXCEPTION 'PLANNING_CONFLICT: Ligne % : doublon ou chevauchement dans le fichier.',line USING ERRCODE='P0001';END IF;
 rows:=rows||jsonb_build_array(jsonb_build_object('date',d,'agent_id',a.id,'site_id',s.id,'service_id',service_value,
 'service',NULL,'heure_debut',start_time,'heure_fin',end_time,'statut',item->>'statut','commentaire',item->>'brut','est_poste_vacant',false));
 END LOOP;RETURN rows;
END $$;
REVOKE ALL ON FUNCTION private.agentis_normalize_import_v1(date,jsonb)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_normalize_import_v1(date,jsonb)TO authenticated;

CREATE FUNCTION private.agentis_begin_import_v1(d date,items jsonb,request_id uuid,expected_revision text)RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE receipt private.agentis_import_receipts;body_hash text;revision text;normalized jsonb;
BEGIN
 PERFORM private.agentis_import_context_v1();
 IF request_id IS NULL OR expected_revision IS NULL THEN RAISE EXCEPTION 'INVALID_IMPORT: Identifiant de reprise et révision obligatoires.' USING ERRCODE='22023';END IF;
 LOCK TABLE public.planning_journalier IN EXCLUSIVE MODE;
 LOCK TABLE public.agents,public.agent_affectations,public.sites,public.services,public.absences IN SHARE MODE;
 body_hash:=encode(sha256(convert_to(items::text,'UTF8')),'hex');
 SELECT * INTO receipt FROM private.agentis_import_receipts r WHERE r.actor=auth.uid()AND r.request_id=$3;
 IF FOUND THEN
 IF receipt.day<>d OR receipt.payload_hash IS DISTINCT FROM body_hash THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Identifiant déjà utilisé avec un autre fichier.' USING ERRCODE='P0001';END IF;
 IF receipt.result IS NOT NULL THEN RETURN jsonb_build_object('replay',receipt.result||'{"replayed":true}'::jsonb);END IF;
 DELETE FROM private.agentis_import_receipts r WHERE r.actor=auth.uid()AND r.request_id=$3;
 END IF;
 revision:=private.agentis_import_revision_v1(d);
 IF revision IS DISTINCT FROM expected_revision THEN RAISE EXCEPTION 'STALE_REVISION: Journée modifiée ; vérifiez le planning puis confirmez un nouvel import.' USING ERRCODE='P0001';END IF;
 normalized:=private.agentis_normalize_import_v1(d,items);
 INSERT INTO private.agentis_import_receipts(actor,request_id,day,payload_hash,revision_before,transaction_id)
 VALUES(auth.uid(),request_id,d,body_hash,revision,pg_current_xact_id());
 RETURN jsonb_build_object('rows',normalized);
END $$;
REVOKE ALL ON FUNCTION private.agentis_begin_import_v1(date,jsonb,uuid,text)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_begin_import_v1(date,jsonb,uuid,text)TO authenticated;

CREATE FUNCTION private.agentis_finish_import_v1(d date,items jsonb,request_id uuid)RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE receipt private.agentis_import_receipts;normalized jsonb;actual jsonb;outcome jsonb;
BEGIN
 PERFORM private.agentis_import_context_v1();
 LOCK TABLE public.planning_journalier IN EXCLUSIVE MODE;
 LOCK TABLE public.agents,public.agent_affectations,public.sites,public.services,public.absences IN SHARE MODE;
 SELECT * INTO receipt FROM private.agentis_import_receipts r WHERE r.actor=auth.uid()AND r.request_id=$3 FOR UPDATE;
 IF NOT FOUND OR receipt.result IS NOT NULL OR receipt.transaction_id<>pg_current_xact_id()OR receipt.day<>d
 OR receipt.payload_hash IS DISTINCT FROM encode(sha256(convert_to(items::text,'UTF8')),'hex')THEN
 RAISE EXCEPTION 'IMPORT_FAILED: Reçu transactionnel non vérifiable.' USING ERRCODE='P0001';END IF;
 normalized:=private.agentis_normalize_import_v1(d,items);
 SELECT jsonb_agg(jsonb_build_object('date',p.date,'agent_id',p.agent_id,'site_id',p.site_id,'service_id',p.service_id,'service',p.service,
 'heure_debut',p.heure_debut,'heure_fin',p.heure_fin,'statut',p.statut,'commentaire',p.commentaire,'est_poste_vacant',p.est_poste_vacant)ORDER BY p.id)
 INTO actual FROM public.planning_journalier p WHERE p.date=d;
 IF actual IS DISTINCT FROM normalized OR EXISTS(SELECT 1 FROM public.planning_journalier p WHERE p.date=d
 AND p.xmin::text::numeric<>mod(pg_current_xact_id()::text::numeric,4294967296))THEN
 RAISE EXCEPTION 'IMPORT_FAILED: Écriture complète non confirmée.' USING ERRCODE='P0001';END IF;
 IF EXISTS(SELECT 1 FROM public.planning_journalier p WHERE p.date=d AND NOT EXISTS(
 SELECT 1 FROM public.planning_history h WHERE h.assignment_id=p.id AND h.utilisateur_id=auth.uid()
 AND h.import_request_id=$3 AND h.action='creation'AND h.xmin::text::numeric=mod(pg_current_xact_id()::text::numeric,4294967296)))THEN
 RAISE EXCEPTION 'IMPORT_FAILED: Traçabilité serveur incomplète.' USING ERRCODE='P0001';END IF;
 outcome:=jsonb_build_object('success',true,'requestId',request_id,'date',d,'revision',private.agentis_import_revision_v1(d),
 'imported',jsonb_array_length(normalized),'historyEntries',(SELECT count(*)FROM public.planning_history h WHERE h.utilisateur_id=auth.uid()AND h.import_request_id=$3),'agentsCrees',0,'sitesCrees',0,'lignesIgnorees',0,'replayed',false);
 UPDATE private.agentis_import_receipts r SET result=outcome WHERE r.actor=auth.uid()AND r.request_id=$3;
 RETURN outcome;
END $$;
REVOKE ALL ON FUNCTION private.agentis_finish_import_v1(date,jsonb,uuid)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.agentis_finish_import_v1(date,jsonb,uuid)TO authenticated;

-- The ONLY planning writes are INVOKER writes: ordinary authenticated SQL grants,
-- RLS and every existing authorization/availability/audit trigger remain active.
CREATE FUNCTION public.import_planning_atomic_v1(p_date_iso text,p_affectations jsonb,p_request_id uuid,p_expected_revision text)RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='5s' AS $$
DECLARE d date;prepared jsonb;item jsonb;written integer;
BEGIN
 PERFORM private.agentis_import_context_v1();d:=private.agentis_import_date_v1(p_date_iso);
 -- Conservative table-level coordination covers ALL existing write paths without
 -- trusting an import-only advisory lock. Reads remain possible; writes serialize.
 LOCK TABLE public.planning_journalier IN EXCLUSIVE MODE;
 LOCK TABLE public.agents,public.agent_affectations,public.sites,public.services,public.absences IN SHARE MODE;
 prepared:=private.agentis_begin_import_v1(d,p_affectations,p_request_id,p_expected_revision);
 IF prepared ? 'replay'THEN RETURN prepared->'replay';END IF;
 DELETE FROM public.planning_journalier WHERE date=d;
 FOR item IN SELECT * FROM jsonb_array_elements(prepared->'rows')LOOP
 INSERT INTO public.planning_journalier(date,agent_id,site_id,service_id,service,heure_debut,heure_fin,statut,commentaire,est_poste_vacant)
 VALUES(d,(item->>'agent_id')::bigint,(item->>'site_id')::bigint,(item->>'service_id')::bigint,item->>'service',
 (item->>'heure_debut')::time,(item->>'heure_fin')::time,item->>'statut',item->>'commentaire',false);
 GET DIAGNOSTICS written=ROW_COUNT;
 IF written<>1 THEN RAISE EXCEPTION 'IMPORT_FAILED: Ligne non écrite.' USING ERRCODE='P0001';END IF;
 END LOOP;
 RETURN private.agentis_finish_import_v1(d,p_affectations,p_request_id);
END $$;
REVOKE ALL ON FUNCTION public.import_planning_atomic_v1(text,jsonb,uuid,text)FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.import_planning_atomic_v1(text,jsonb,uuid,text)TO authenticated;

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(11,'7f26633090e85e3cc054b065aa0a7d30e6c9375fd7f8711e02435c29fca02a87');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 11,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_begin_import_v1','private.agentis_bind_import_audit_v1','private.agentis_finish_import_v1','private.agentis_import_context_v1','private.agentis_import_date_v1','private.agentis_import_revision_v1','private.agentis_normalize_import_v1','private.agentis_track_import_day_v1','public.agentis_import_snapshot_v1','public.import_planning_atomic_v1');
COMMIT;
