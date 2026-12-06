-- Copy to operator-settings.sql ONLY in the operator's protected local working copy.
-- REPLACE each pending approval after the corresponding check; never bulk-approve blindly.
SET agentis.release_database='postgres';
SET agentis.release_authorized='pending';
SET agentis.release_project_reviewed='pending';
SET agentis.release_capture_authorized='pending';
SET agentis.release_snapshot_exported='pending';
SET agentis.release_snapshot_sha256='COPY_CAPTURED_SHA256';
SET agentis.release_recovery_mode='targeted_test_data';
SET agentis.release_backup_restored='not_verified';
SET agentis.release_targeted_recovery_approved='pending';
SET agentis.release_test_data_loss_accepted='pending';
SET agentis.release_external_producers_stopped='pending';
SET agentis.release_writers_frozen='pending';
SET agentis.release_permissions_isolated_review='pending';
SET agentis.release_sources_indirect_writers_reviewed='pending';
SET agentis.release_assigned_role_deletion_strategy='pending'; -- restrict_reviewed, not approved
SET agentis.release_sites_business_metadata_reviewed='pending';
SET agentis.release_sites_isolated_review='pending';
SET agentis.release_planning_isolated_review='pending';
SET agentis.release_business_execution_requested='pending';
SET agentis.release_storage_review='pending';
-- Native Storage ACLs stay platform-managed. No ACL-revocation approval.
SET agentis.release_storage_rls_reviewed='pending';
SET agentis.release_storage_indirect_paths_reviewed='pending';
SET agentis.release_storage_login_roles_reviewed='pending';
SET agentis.release_storage_api_schemas_reviewed='pending';
SET agentis.release_storage_exposed_api_schemas='COPY_OBSERVED_EXPOSED_API_SCHEMAS';
SET agentis.release_storage_inventory_sha256='COPY_REVIEW_SHA256';
SET agentis.release_storage_trusted_login_roles='EXPLICIT_REVIEWED_LOGIN_ROLES_WITHOUT_SPACES';
SET agentis.release_storage_policy_reviewed='pending';
SET agentis.release_application_checks_passed='pending';
SET agentis.release_privileged_producers_reviewed='pending';
SET agentis.release_resume_authorized='pending';
-- No key, password, database URL or privileged credential belongs in this file.
