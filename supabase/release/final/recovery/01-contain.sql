-- Safe containment, NEVER restores previous grants, policies or data.
BEGIN;
DO $$BEGIN
 IF current_database()<>'postgres'OR current_user<>'postgres'OR session_user<>'postgres'THEN RAISE EXCEPTION 'Reviewed operator required';END IF;
END $$;
REVOKE USAGE ON SCHEMA public FROM PUBLIC,anon,authenticated,service_role;
UPDATE private.agentis_deployment_recovery SET frozen=true,contained=true,application_ready=false WHERE id=1;
COMMIT;
-- Keep maintenance deployed; stop privileged writers. Dashboard: remove the four
-- known agentis_files_* policies if needed, keep RLS on and buckets PRIVATE.
-- Do not drop audit tables, receipts, added columns or security triggers.
