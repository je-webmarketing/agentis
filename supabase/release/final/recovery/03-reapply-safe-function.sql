-- Forward repair ONLY: latest sealed version from an installed final stage.
-- No legacy function, ACL or policy replay. Identity/ACL changes require separate review.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$DECLARE v private.agentis_deployment_safe_functions;p pg_proc;sig text:=current_setting('agentis.release_repair_signature',true);BEGIN
 IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'
 OR current_setting('agentis.release_function_repair_approved',true)IS DISTINCT FROM'approved'
 OR NOT EXISTS(SELECT 1 FROM private.agentis_deployment_recovery WHERE id=1 AND frozen AND contained)
 THEN RAISE EXCEPTION 'Containment and explicit approved forward repair required';END IF;
 SELECT * INTO STRICT v FROM private.agentis_deployment_safe_functions WHERE signature=sig ORDER BY stage DESC LIMIT 1;
 IF NOT EXISTS(SELECT 1 FROM private.agentis_release_steps WHERE stage=v.stage)THEN RAISE EXCEPTION 'No successful deployment receipt';END IF;
 SELECT * INTO STRICT p FROM pg_proc WHERE oid=to_regprocedure(sig);
 IF md5(pg_get_functiondef(p.oid))IS DISTINCT FROM current_setting('agentis.release_expected_current_md5',true)
 OR pg_get_userbyid(p.proowner)<>v.owner_name OR COALESCE(p.proacl::text,'')<>v.acl
 OR md5(v.definition)<>v.definition_md5 THEN RAISE EXCEPTION 'Identity, ACL or digest changed: no automatic repair';END IF;
 EXECUTE v.definition;
 IF md5(pg_get_functiondef(p.oid))<>v.definition_md5 THEN RAISE EXCEPTION 'Function repair not confirmed';END IF;
END $$;
COMMIT;
