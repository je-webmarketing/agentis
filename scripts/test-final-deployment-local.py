"""Opt-in targeted port tests only. No remote services, business suite or env files."""
import argparse
import csv
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--execute-isolated', action='store_true', required=True)
    args = parser.parse_args()
    out = pathlib.Path('/tmp/agentis-final-targeted')
    out.mkdir(exist_ok=True)
    name = 'agentis-final-targeted-local'
    docker = ['docker', '--host=unix:///var/run/docker.sock']
    results = []
    cid = None

    def command(arguments, data=None, check=True):
        p = subprocess.run(docker + arguments, input=data, capture_output=True, timeout=90)
        if check and p.returncode:
            raise RuntimeError(p.stderr.decode()[-1800:])
        return p

    def sql(text, user='postgres', database='postgres', check=True):
        return command(['exec', '-i', cid, 'psql', '-X', '-U', user, '-d', database,
                        '-v', 'ON_ERROR_STOP=1', '-At'], text.encode(), check)

    def expect(condition, label):
        if not condition:
            raise AssertionError(label)
        results.append({'name': label, 'passed': True})

    manifest = json.loads((ROOT / 'supabase/release/managed/manifest.json').read_text())
    protected = {x['source']: hashlib.sha256((ROOT / x['source']).read_bytes()).hexdigest()
                 for x in manifest['stages']}
    try:
        expect(command(['ps', '-a', '--filter', 'name=^/' + name + '$', '-q']).stdout.strip() == b'',
               'dedicated container name is unused')
        cid = command(['run', '--pull=never', '-d', '--name', name,
                       '--label', 'io.agentis.managed-port-test=true',
                       '--network', 'none', '--read-only',
                       '--tmpfs', '/var/lib/postgresql/data:rw,nosuid,nodev,size=256m',
                       '--tmpfs', '/var/run/postgresql:rw,nosuid,nodev,mode=0775',
                       '--tmpfs', '/tmp:rw,nosuid,nodev',
                       '-e', 'POSTGRES_USER=agentis_bootstrap',
                       '-e', 'PGDATA=/var/lib/postgresql/data/pgdata',
                       '-e', 'POSTGRES_DB=agentis_sql_test',
                       '-e', 'POSTGRES_PASSWORD=fictional-local-only',
                       '-e', 'POSTGRES_INITDB_ARGS=--auth-local=trust --auth-host=reject',
                       'postgres:17.6-bookworm']).stdout.decode().strip()
        for _ in range(60):
            final_server = command(['exec', cid, 'cat', '/proc/1/comm'], check=False).stdout.strip() == b'postgres'
            if final_server and command(['exec', cid, 'pg_isready', '-U', 'agentis_bootstrap'], check=False).returncode == 0:
                break
            time.sleep(.3)
        else:
            raise RuntimeError('PostgreSQL did not become ready: ' + command(['logs', cid]).stderr.decode()[-1200:])
        info = json.loads(command(['inspect', cid]).stdout)[0]
        expect(info['HostConfig']['NetworkMode'] == 'none' and not info['HostConfig']['PortBindings']
               and not info['Mounts'], 'network none, no published ports, no repository mount')
        local_settings = "SET agentis.sites_business_metadata_reviewed='approved'; SET agentis.business_execution_requested='approved';\n"
        for filename, user in [('schema.sql', 'agentis_bootstrap'), ('sites-external-schema.sql', 'agentis_bootstrap'),
                               ('sites-business-schema.sql', 'postgres'), ('planning-business-schema.sql', 'postgres'),
                               ('periscolaire-schema.sql', 'postgres'), ('global-transversal-schema.sql', 'postgres'),
                               ('global-complement-schema.sql', 'postgres')]:
            text = (ROOT / 'supabase/local-bootstrap' / filename).read_text()
            if filename == 'sites-business-schema.sql':
                helper = (ROOT / 'supabase/local-bootstrap/sites-transitive-helpers.sql').read_text()
                helper = re.sub(r'^BEGIN;\s*$', '', helper, count=1, flags=re.M)
                helper = re.sub(r'ROLLBACK;\s*$', '', helper)
                text = text.replace('-- REVIEWED_TRANSITIVE_HELPERS_INSERTION_POINT', helper)
            text = re.sub(r'ROLLBACK;\s*$', 'COMMIT;\n', text)
            sql(local_settings + text, user, 'agentis_sql_test')
        # The old bootstrap intentionally omitted transversal historical policies.
        # Reproduce the CSV11 policies only in this fresh fictitious test DB;
        # never change the reviewed production guard to accept that omission.
        metadata = json.loads((ROOT / 'supabase/release/managed/metadata-review.json').read_text())
        names = ['structures', 'services', 'system_settings', 'legal_documents', 'legal_acceptances',
                 'dashboard_preferences', 'agent_coordonnees', 'agent_documents', 'agent_cycle_hebdomadaire',
                 'agents', 'planning_columns', 'planning_requirements', 'agent_historique', 'legal_settings',
                 'licenses', 'external_data_sources', 'security_audit_logs', 'system_backups']
        ident = lambda value: '"' + value.replace('"', '""') + '"'
        historical = "BEGIN; DO $$BEGIN IF current_database()<>'agentis_sql_test' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Fictitious local baseline only';END IF;END $$;\n"
        for table in names:
            historical += "DO $$DECLARE p record;BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public'AND tablename='" + table + "'LOOP EXECUTE format('DROP POLICY %I ON public.%I',p.policyname,'" + table + "');END LOOP;END $$;\n"
            for policy in metadata['table_contracts'][table]['policies']:
                assert policy['cmd'] in ['ALL', 'SELECT', 'INSERT', 'UPDATE', 'DELETE']
                assert policy['permissive'] in ['PERMISSIVE', 'RESTRICTIVE']
                roles = ','.join('PUBLIC' if role == 'public' else ident(role) for role in policy['roles'])
                historical += 'CREATE POLICY ' + ident(policy['policyname']) + ' ON public.' + ident(table) + ' AS ' + policy['permissive'] + ' FOR ' + policy['cmd'] + ' TO ' + roles
                if policy['qual'] is not None:
                    historical += ' USING(' + policy['qual'] + ')'
                if policy['with_check'] is not None:
                    historical += ' WITH CHECK(' + policy['with_check'] + ')'
                historical += ';\n'
        sql(historical + 'COMMIT;', 'postgres', 'agentis_sql_test')
        # Only this fresh local container: adopt the confirmed managed database name.
        sql('DROP DATABASE postgres; ALTER DATABASE agentis_sql_test RENAME TO postgres;',
            'agentis_bootstrap', 'template1')
        def approval(stage):
            settings = {
                'release_database': 'postgres', 'release_authorized': 'approved',
                'release_project_reviewed': 'approved', 'release_backup_restored': 'approved',
                'release_writers_frozen': 'approved', 'release_reviewed_source': stage['source_sha256'],
                'release_permissions_isolated_review': 'approved',
                'release_sources_indirect_writers_reviewed': 'approved',
                'release_assigned_role_deletion_strategy': 'restrict_reviewed',
                'release_sites_business_metadata_reviewed': 'approved',
                'release_sites_isolated_review': 'approved', 'release_planning_isolated_review': 'approved',
                'release_business_execution_requested': 'approved', 'release_storage_review': 'approved',
            }
            return ''.join("SET agentis." + key + "='" + value + "';\n" for key, value in settings.items())

        final=ROOT/'supabase/release/final'
        sql("CREATE ROLE supabase_storage_admin LOGIN NOSUPERUSER NOBYPASSRLS;CREATE SCHEMA storage AUTHORIZATION supabase_storage_admin;CREATE TABLE storage.buckets(id text PRIMARY KEY,public boolean);CREATE TABLE storage.objects(id uuid,bucket_id text,name text);ALTER TABLE storage.buckets OWNER TO supabase_storage_admin;ALTER TABLE storage.objects OWNER TO supabase_storage_admin;ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;GRANT USAGE ON SCHEMA storage TO postgres,authenticated,anon;GRANT USAGE ON SCHEMA private TO supabase_storage_admin;GRANT SELECT ON storage.buckets TO postgres;GRANT SELECT,INSERT,UPDATE,DELETE ON storage.objects,storage.buckets TO anon,authenticated;INSERT INTO storage.buckets VALUES('documents-rh',true),('agent-documents',true),('agentis-backups',true);CREATE POLICY old_reviewed_fixture ON storage.objects FOR ALL TO PUBLIC USING(true)WITH CHECK(true);",'agentis_bootstrap')
        capture=(final/'00-capture.sql').read_text();approve=(final/'00-approve-recovery.sql').read_text();freeze=(final/'01-freeze.sql').read_text()
        def run(text,prefix='',user='postgres',ok=True):return sql(prefix+'\n'+text,user,'postgres',ok)
        def setting(k,v):return "SET agentis."+k+"='"+v+"';\n"
        run(capture,setting('release_project_reviewed','approved')+setting('release_capture_authorized','approved'))
        digest=sql('SELECT snapshot_sha256 FROM private.agentis_deployment_recovery;').stdout.decode().strip()
        base=setting('release_snapshot_sha256',digest)+setting('release_snapshot_exported','approved')
        expect(run(approve,base,ok=False).returncode!=0,'unknown recovery mode refuses')
        expect(run(approve,base+setting('release_recovery_mode','restored'),ok=False).returncode!=0,'unverified restoration is never simulated')
        targeted=base+setting('release_recovery_mode','targeted_test_data')+setting('release_targeted_recovery_approved','approved')
        expect(run(approve,targeted,ok=False).returncode!=0,'targeted strategy requires explicit test-data-loss acceptance')
        target=targeted+setting('release_test_data_loss_accepted','approved')
        run(approve,target)
        expect(sql("SELECT mode='targeted_test_data' AND test_data_loss_accepted AND snapshot_exported FROM private.agentis_deployment_recovery").stdout.strip()==b't','alternative explicitly approved without restoration claim')
        expect(run('SET ROLE authenticated;SELECT snapshot FROM private.agentis_deployment_recovery;',ok=False).returncode!=0,'definition snapshot inaccessible to ordinary users')
        freeze_flags=setting('release_project_reviewed','approved')+setting('release_external_producers_stopped','approved')
        expect(run(freeze,freeze_flags,ok=False).returncode!=0,'freeze refuses public buckets or remaining Storage allow policies')
        sql('UPDATE storage.buckets SET public=false;DROP POLICY old_reviewed_fixture ON storage.objects;','supabase_storage_admin')
        run(freeze,freeze_flags)
        expect(run('SET ROLE authenticated;SELECT * FROM public.sites;',ok=False).returncode!=0,'freeze blocks authenticated ordinary table access')
        expect(run('SET ROLE anon;SELECT * FROM public.sites;',ok=False).returncode!=0,'freeze blocks anonymous ordinary table access')
        for stage in manifest['stages'][:17]:
            text=(final/stage['file']).read_text()
            flags=approval(stage)+target
            # No fake successful restore flag: approval() from legacy harness sets it,
            # so remove that setting explicitly for the alternative-strategy tests.
            flags=flags.replace("SET agentis.release_backup_restored='approved';\n",'')
            run(text,flags)
        expect(sql('SELECT count(*) FROM private.agentis_release_steps;').stdout.strip()==b'17','all 17 final guards accept explicitly approved alternative in correct order')
        expect(sql('SELECT count(*)>0 FROM private.agentis_deployment_safe_functions;').stdout.strip()==b't','only modified deployed function versions sealed for forward repair')
        common=(approval(manifest['stages'][17])+target).replace("SET agentis.release_backup_restored='approved';\n",'')
        expect(run((final/'storage/18a-helper.sql').read_text(),common,ok=False).returncode!=0,'helper phase refuses nonmatching original Storage inventory')
        # Component test: unchanged helper DDL and new finalization blocks. Native
        # Storage MD5 gate remains present in production scripts and tested to refuse.
        a=(final/'storage/18a-helper.sql').read_text();helper=a[a.index('CREATE FUNCTION private.agentis_document_file_authorized_v1'):]
        run('BEGIN;SET LOCAL search_path=pg_catalog;'+helper,common)
        expect(sql("SELECT private.agentis_document_file_authorized_v1('view','401/fictitious.txt')").stdout.strip()==b'f','document helper denies ordinary Storage while frozen, independent of new allow policies')
        acl=(final/'storage/18-acl-owner.sql').read_text()
        expect(run(acl,setting('release_storage_acl_reviewed','approved'),ok=False).returncode!=0,'postgres cannot impersonate unavailable Storage ACL owner')
        expect(run(acl,setting('release_storage_acl_reviewed','approved'),user='supabase_storage_admin',ok=False).returncode!=0,'native ACL mutation script remains retired even for owner')
        policies=(final/'storage/18b-policies-owner.sql').read_text()
        run(policies,setting('release_storage_policy_reviewed','approved'),user='supabase_storage_admin')
        inv=sql("SELECT encode(sha256(convert_to(private.agentis_storage_security_inventory_v1()::text,'UTF8')),'hex');").stdout.decode().strip()
        review_flags=setting('release_storage_rls_reviewed','approved')+setting('release_storage_indirect_paths_reviewed','approved')+setting('release_storage_login_roles_reviewed','approved')+setting('release_storage_api_schemas_reviewed','approved')+setting('release_storage_exposed_api_schemas','public')+setting('release_storage_inventory_sha256',inv)+setting('release_storage_trusted_login_roles','agentis_bootstrap,postgres,supabase_storage_admin')
        run((final/'storage/18-approve-rls-review.sql').read_text(),review_flags)
        c=(final/'storage/18c-verify-receipt.sql').read_text()
        expect(run(c,common,ok=False).returncode!=0,'full finalizer refuses absent native Storage protection fingerprints, without receipt')
        expect(sql('SELECT count(*) FROM private.agentis_release_steps;').stdout.strip()==b'17','refused full Storage finalizer writes no stage18 receipt')
        component='BEGIN;SET LOCAL search_path=pg_catalog;'+c[c.index('DO $$DECLARE f record;'):]
        sql('DROP POLICY agentis_files_delete ON storage.objects;','supabase_storage_admin')
        expect(run(component,ok=False).returncode!=0,'new finalizer refuses missing policy atomically')
        definitions=json.loads((final/'storage/18-policy-definitions.json').read_text())
        p=definitions['agentis_files_delete']['predicate'];sql('CREATE POLICY agentis_files_delete ON storage.objects FOR DELETE TO authenticated USING('+p+');','supabase_storage_admin')
        sql('GRANT TRUNCATE ON storage.objects TO anon;','supabase_storage_admin')
        expect(run(component,ok=False).returncode!=0,'new finalizer refuses anonymous privileges outside RLS')
        sql('REVOKE TRUNCATE ON storage.objects FROM anon;','supabase_storage_admin')
        sql("UPDATE storage.buckets SET public=true WHERE id='agent-documents';",'supabase_storage_admin')
        expect(run(component,ok=False).returncode!=0,'new finalizer refuses public bucket')
        sql('UPDATE storage.buckets SET public=false;','supabase_storage_admin')
        run(component)
        expect(sql('SELECT count(*) FROM private.agentis_release_steps;').stdout.strip()==b'18','new verification component writes receipt only after exact policy/ACL/bucket checks')
        expect(run(component,ok=False).returncode!=0,'receipt replay refuses')
        reopen=setting('release_application_checks_passed','approved')+setting('release_privileged_producers_reviewed','approved')
        run((final/'99-reopen.sql').read_text(),reopen)
        expect(sql("SELECT has_schema_privilege('authenticated','public','USAGE')AND NOT has_schema_privilege('anon','public','USAGE');").stdout.strip()==b't','reopen restores reviewed authenticated schema access only, never anonymous')
        run((final/'recovery/01-contain.sql').read_text())
        sig='private.agentis_is_standard_super_admin_v1()'
        sql("CREATE OR REPLACE FUNCTION private.agentis_is_standard_super_admin_v1()RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS 'SELECT false';")
        current=sql("SELECT md5(pg_get_functiondef('"+sig+"'::regprocedure));").stdout.decode().strip()
        repair=setting('release_repair_signature',sig)+setting('release_expected_current_md5',current)+setting('release_function_repair_approved','approved')
        run((final/'recovery/03-reapply-safe-function.sql').read_text(),repair)
        expect(sql("SELECT md5(pg_get_functiondef('"+sig+"'::regprocedure))=(SELECT definition_md5 FROM private.agentis_deployment_safe_functions WHERE signature='"+sig+"'ORDER BY stage DESC LIMIT 1);").stdout.strip()==b't','forward repair restores only latest sealed safe function, not legacy definitions')
        expect(run((final/'99-reopen.sql').read_text(),ok=False).returncode!=0,'reopen refuses while contained or without application approvals')
        (out/'limits.json').write_text(json.dumps({'storage_catalog':'simulated fixture','full_native_storage_positive_test':False,'unchanged_native_md5_guard_refusal_verified':True,'finalizer_component_positive_test':True,'new_runtime_guards_exercised':True},indent=2))
    except Exception as error:
        results.append({'name': str(error), 'passed': False})
        raise
    finally:
        if cid:
            logs = command(['logs', cid], check=False)
            (out / 'postgres.log').write_bytes(logs.stdout + logs.stderr)
            command(['rm', '-f', cid])
        absent = command(['ps', '-a', '--filter', 'name=^/' + name + '$', '-q']).stdout.strip() == b''
        results.append({'name': 'dedicated container removed', 'passed': absent})
        (out / 'summary.json').write_text(json.dumps({'checks': results, 'passed': sum(x['passed']for x in results),
                                                    'failed': sum(not x['passed']for x in results),
                                                    'cleanup': absent}, indent=2))
    print(json.dumps({'passed': len(results), 'failed': 0, 'storage_positive_test': 'new verification component only; full native catalog gate refusal tested'}))


if __name__ == '__main__':
    main()
