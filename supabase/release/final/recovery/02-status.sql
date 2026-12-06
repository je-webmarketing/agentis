-- Read-only: no snapshot function bodies or business rows printed.
SELECT id,mode,frozen,contained,snapshot_sha256,snapshot_exported,captured_at FROM private.agentis_deployment_recovery;
SELECT stage,source_sha256,applied_at FROM private.agentis_release_steps ORDER BY stage;
SELECT stage,signature,definition_md5,owner_name FROM private.agentis_deployment_safe_functions ORDER BY signature,stage;
