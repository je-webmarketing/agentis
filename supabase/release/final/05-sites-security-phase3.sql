-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.
-- MANUAL managed-target candidate 05/18. NO PRODUCTION AUTHORIZATION.
-- Original preserved: supabase/manual/sites-security-phase3.sql; SHA256 ec995098be29cb7e13893c676dfa74c2ee8bbed061a2fd0ce088a7336bfe4628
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
 OR current_setting('agentis.release_reviewed_source',true) IS DISTINCT FROM 'ec995098be29cb7e13893c676dfa74c2ee8bbed061a2fd0ce088a7336bfe4628'
 OR expected_database IS DISTINCT FROM 'postgres' OR current_database() IS DISTINCT FROM expected_database
 OR current_setting('server_version_num')::integer <> 170006 THEN
  RAISE EXCEPTION 'Managed release preconditions not approved: STOP' USING ERRCODE='42501';
 END IF;
 IF 5<18 AND (current_user<>'postgres' OR session_user<>'postgres') THEN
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
 IF (SELECT count(*) FROM private.agentis_release_steps)<>4
 OR NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=4 AND source_sha256='f4c7b336b1ced225f82bc201e63d7fd21a578e35695699cbc3f39ea019f5d6ea') THEN
  RAISE EXCEPTION 'Wrong order, source version or replay: STOP';END IF;
END $$;

SET LOCAL search_path=pg_catalog;
DO $preflight$
DECLARE residual text;
BEGIN
  IF current_setting('agentis.release_sites_isolated_review', true) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'INTERDIT : revue isolée, schéma et sécurité des tables d autorisation non approuvés';
  END IF;
  IF current_user<>'postgres' OR current_setting('agentis.release_sites_business_metadata_reviewed',true) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'DDL métier déployé non confirmé : aucune modification Sites'; END IF;
  IF to_regprocedure('public.agentis_site_references_v1()') IS NULL THEN
    RAISE EXCEPTION 'Projection minimale service/personnel non préparée'; END IF;
  IF EXISTS(SELECT 1 FROM (VALUES ('planning_journalier','agent_id'),('planning_journalier','site_id'),
    ('planning_journalier','service_id'),('planning_journalier','date')) required(t,c)
    WHERE NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name=t AND column_name=c)) THEN
    RAISE EXCEPTION 'Colonnes planning non confirmées/absentes'; END IF;
  IF to_regprocedure('private.agentis_require_active_planning_site_v1()') IS NOT NULL
     OR to_regprocedure('private.agentis_planning_row_scope_v2(jsonb,jsonb)') IS NOT NULL THEN
    RAISE EXCEPTION 'Définitions de triggers inconnues déjà présentes'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='public.sites'::regclass AND relrowsecurity) THEN
    RAISE EXCEPTION 'RLS sites requise';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('anon','authenticated') AND (rolsuper OR rolbypassrls))
     OR EXISTS (SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname IN ('anon','authenticated')) THEN
    RAISE EXCEPTION 'Identité/héritage ordinaire inattendu';
  END IF;
  -- Arrêter plutôt que révoquer PUBLIC en aveugle et affecter des tiers légitimes.
  IF EXISTS (SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner))) a
             WHERE c.oid='public.sites'::regclass AND a.grantee=0) THEN
    RAISE EXCEPTION 'ACL PUBLIC résiduelle : analyse et correctif distinct requis';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.sites'::regclass AND attacl IS NOT NULL AND cardinality(attacl)>0) THEN
    RAISE EXCEPTION 'ACL colonnes inattendues';
  END IF;
  SELECT string_agg(policyname, ', ') INTO residual FROM pg_policies
  WHERE schemaname='public' AND tablename='sites'
    AND policyname NOT IN ('sites','sites2','sites3','sites4');
  IF residual IS NOT NULL THEN RAISE EXCEPTION 'Politiques additionnelles NON VALIDÉES : %', residual; END IF;
  IF (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='sites') <> 4 THEN
    RAISE EXCEPTION 'Inventaire des quatre politiques inattendu';
  END IF;
  IF to_regprocedure('private.agentis_sites_authorized(text,bigint,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BLOCAGE : adaptateur métier absent ; ne pas le remplacer par true ou le seul rôle de base';
  END IF;
  -- Marqueur à attribuer seulement après revue indépendante de la définition réelle.
  IF obj_description(to_regprocedure('private.agentis_sites_authorized(text,bigint,bigint)'), 'pg_proc')
     IS DISTINCT FROM 'AGENTIS_SITES_MANAGED_REVIEWED_V1' THEN
    RAISE EXCEPTION 'Adaptateur non audité';
  END IF;
END;
$preflight$;

-- Aucune modification des ACL postgres/service_role ni du propriétaire.
REVOKE ALL PRIVILEGES ON TABLE public.sites FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.sites TO authenticated;

-- Identité BY DEFAULT et ACL de la séquence confirmées par le CSV.
DO $sequence_acl$
DECLARE sequence_name regclass;
BEGIN
 sequence_name:=pg_get_serial_sequence('public.sites','id')::regclass;
 IF sequence_name IS NULL THEN RAISE EXCEPTION 'Séquence identité Sites manquante'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('s',c.relowner))) a
 WHERE c.oid=sequence_name AND a.grantee=0) THEN
 RAISE EXCEPTION 'ACL PUBLIC séquence Sites non revue'; END IF;
 EXECUTE format('REVOKE ALL ON SEQUENCE %s FROM anon,authenticated',sequence_name);
 EXECUTE format('GRANT USAGE ON SEQUENCE %s TO authenticated',sequence_name);
END; $sequence_acl$;

-- Nouveau contrat requis, PAS une fonction existante supposée.
-- Si SECURITY DEFINER : propriétaire/search_path/droits des sources à auditer.
REVOKE ALL PRIVILEGES ON FUNCTION private.agentis_sites_authorized(text,bigint,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.agentis_sites_authorized(text,bigint,bigint) TO authenticated;
-- USAGE private : ACL du schéma encore à confirmer avant activation.

DROP POLICY "sites" ON public.sites;
DROP POLICY "sites2" ON public.sites;
DROP POLICY "sites3" ON public.sites;
DROP POLICY "sites4" ON public.sites;

CREATE POLICY sites_select_scoped ON public.sites AS PERMISSIVE FOR SELECT TO authenticated
  USING (private.agentis_sites_authorized('view', id, structure_id));
CREATE POLICY sites_insert_scoped ON public.sites AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (private.agentis_sites_authorized('create', id, structure_id));
CREATE POLICY sites_update_scoped ON public.sites AS PERMISSIVE FOR UPDATE TO authenticated
  USING (private.agentis_sites_authorized('edit', id, structure_id))
  WITH CHECK (private.agentis_sites_authorized('edit', id, structure_id));
-- Défense supplémentaire si de nouvelles permissives étaient ajoutées ultérieurement.
CREATE POLICY sites_select_fence ON public.sites AS RESTRICTIVE FOR SELECT TO authenticated
  USING (private.agentis_sites_authorized('view', id, structure_id));
CREATE POLICY sites_insert_fence ON public.sites AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (private.agentis_sites_authorized('create', id, structure_id));
CREATE POLICY sites_update_fence ON public.sites AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (private.agentis_sites_authorized('edit', id, structure_id))
  WITH CHECK (private.agentis_sites_authorized('edit', id, structure_id));
CREATE POLICY sites_delete_fence ON public.sites AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
-- Aucun filtre actif=true : préserver historique et réactivation.

-- Filtre de périmètre conforme aux contextes PermissionService existants.
-- Helper interne : aucun EXECUTE ordinaire, pas d'argument utilisateur exposé par RPC.
CREATE FUNCTION private.agentis_planning_row_scope_v2(ctx jsonb, candidate jsonb) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $scope$
 SELECT CASE ctx->'scope'->>'type'
 WHEN 'global' THEN true
 WHEN 'structure' THEN EXISTS(SELECT 1 FROM public.sites s WHERE s.id::text=candidate->>'site_id'
    AND (ctx->'scope'->'structureIds') ? s.structure_id::text)
 WHEN 'site' THEN (ctx->'scope'->'siteIds') ? (candidate->>'site_id')
 WHEN 'service' THEN (ctx->'scope'->'serviceIds') ? (candidate->>'service_id')
 WHEN 'self' THEN ctx->'scope'->>'agentId' IS NOT NULL AND ctx->'scope'->>'agentId'=candidate->>'agent_id'
 ELSE false END;
$scope$;
REVOKE ALL ON FUNCTION private.agentis_planning_row_scope_v2(jsonb,jsonb) FROM PUBLIC,anon,authenticated;

-- SECURITY DEFINER étroit : les rôles de référence n'ont pas accès au catalogue
-- complet ; il ne faut pas dépendre de SELECT/UPDATE Sites pour verrouiller la ligne.
-- Le contexte effectif, la permission et les deux périmètres sont contrôlés avant lecture.
CREATE FUNCTION private.agentis_require_active_planning_site_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE enabled boolean; ctx jsonb; permission text;
BEGIN
 IF TG_OP='UPDATE' THEN
   IF NEW.site_id IS NOT DISTINCT FROM OLD.site_id AND NEW.agent_id IS NOT DISTINCT FROM OLD.agent_id
      AND NEW.date IS NOT DISTINCT FROM OLD.date AND NEW.service_id IS NOT DISTINCT FROM OLD.service_id THEN RETURN NEW; END IF;
 END IF;
 ctx:=public.agentis_effective_permissions_v1();
 permission:=CASE WHEN TG_OP='INSERT' THEN 'planning.create' ELSE 'planning.edit' END;
 IF NOT ((ctx->'permissions') ? permission OR (ctx->'permissions') ? '*')
    OR private.agentis_planning_row_scope_v2(ctx,to_jsonb(NEW)) IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Affectation hors permission ou périmètre' USING ERRCODE='42501'; END IF;
 IF TG_OP='UPDATE' THEN
   IF private.agentis_planning_row_scope_v2(ctx,to_jsonb(OLD)) IS DISTINCT FROM true THEN
     RAISE EXCEPTION 'Affectation source hors périmètre' USING ERRCODE='42501'; END IF;
 END IF;
 IF NEW.agent_id IS NULL THEN RETURN NEW; END IF; -- poste vacant, pas de nouvelle affectation agent
 SELECT s.actif INTO enabled FROM public.sites s WHERE s.id=NEW.site_id FOR SHARE;
 IF enabled IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Site désactivé ou inaccessible : nouvelle affectation interdite' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END; $body$;
ALTER FUNCTION private.agentis_planning_row_scope_v2(jsonb,jsonb) OWNER TO postgres;
ALTER FUNCTION private.agentis_require_active_planning_site_v1() OWNER TO postgres;
REVOKE ALL ON FUNCTION private.agentis_require_active_planning_site_v1() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agentis_active_planning_site_v1 BEFORE INSERT OR UPDATE ON public.planning_journalier
FOR EACH ROW EXECUTE FUNCTION private.agentis_require_active_planning_site_v1();
-- Ne change ni les conflits, ni les absences, ni les RLS existantes du planning.
-- Les mises à jour historiques sans changement d'affectation restent sous leurs RLS.
-- Les écritures sans identité utilisateur ne reçoivent aucun bypass administratif implicite.

DO $postcheck$
DECLARE p text;
BEGIN
  FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER','REFERENCES','MAINTAIN'] LOOP
    IF has_table_privilege('anon','public.sites',p) THEN RAISE EXCEPTION 'Privilège anon résiduel : %',p; END IF;
  END LOOP;
  FOREACH p IN ARRAY ARRAY['DELETE','TRUNCATE','TRIGGER','REFERENCES','MAINTAIN'] LOOP
    IF has_table_privilege('authenticated','public.sites',p) THEN RAISE EXCEPTION 'Privilège authenticated résiduel : %',p; END IF;
  END LOOP;
END;
$postcheck$;
-- Essai transactionnel uniquement : aucune persistance par défaut.

INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(5,'ec995098be29cb7e13893c676dfa74c2ee8bbed061a2fd0ce088a7336bfe4628');

INSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT 5,p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN('private.agentis_planning_row_scope_v2','private.agentis_require_active_planning_site_v1');
COMMIT;
