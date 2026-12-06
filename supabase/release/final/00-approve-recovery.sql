BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$DECLARE r private.agentis_deployment_recovery; chosen_mode text:=current_setting('agentis.release_recovery_mode',true);BEGIN
 IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'
 OR current_setting('agentis.release_snapshot_exported',true)IS DISTINCT FROM'approved'
 THEN RAISE EXCEPTION 'Operator and actual encrypted snapshot export confirmation required';END IF;
 SELECT * INTO STRICT r FROM private.agentis_deployment_recovery WHERE id=1 FOR UPDATE;
 IF r.snapshot_sha256 IS DISTINCT FROM current_setting('agentis.release_snapshot_sha256',true)
 OR r.snapshot_sha256<>encode(sha256(convert_to(r.snapshot::text,'UTF8')),'hex')THEN RAISE EXCEPTION 'Snapshot digest differs';END IF;
 IF chosen_mode='restored'THEN
  IF current_setting('agentis.release_backup_restored',true)IS DISTINCT FROM'approved'THEN RAISE EXCEPTION 'Actual restored backup not verified';END IF;
 ELSIF chosen_mode='targeted_test_data'THEN
  IF current_setting('agentis.release_targeted_recovery_approved',true)IS DISTINCT FROM'approved'
  OR current_setting('agentis.release_test_data_loss_accepted',true)IS DISTINCT FROM'approved'
  THEN RAISE EXCEPTION 'Explicit alternative approval and acceptance of unrecoverable test data required';END IF;
 ELSE RAISE EXCEPTION 'Unknown recovery strategy';END IF;
 UPDATE private.agentis_deployment_recovery SET snapshot_exported=true,mode=chosen_mode,
 test_data_loss_accepted=(chosen_mode='targeted_test_data')WHERE id=1;
END $$;
COMMIT;
