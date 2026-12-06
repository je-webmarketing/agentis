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
    out = pathlib.Path('/tmp/agentis-storage-rls-tests')
    out.mkdir(exist_ok=True)
    name = 'agentis-storage-rls-local'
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
        # Simplified native Storage catalog fixture; unchanged production MD5 gate is not bypassed.
        sql("CREATE ROLE supabase_storage_admin LOGIN NOSUPERUSER NOBYPASSRLS;CREATE SCHEMA storage AUTHORIZATION supabase_storage_admin;CREATE TABLE storage.buckets(id text PRIMARY KEY,public boolean);CREATE TABLE storage.objects(id uuid,bucket_id text,name text);ALTER TABLE storage.buckets OWNER TO supabase_storage_admin;ALTER TABLE storage.objects OWNER TO supabase_storage_admin;ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;GRANT USAGE ON SCHEMA storage TO postgres,authenticated,anon;GRANT USAGE ON SCHEMA private TO supabase_storage_admin;GRANT SELECT ON storage.buckets TO postgres;GRANT SELECT,INSERT,UPDATE,DELETE ON storage.objects,storage.buckets TO anon,authenticated;INSERT INTO storage.buckets VALUES('documents-rh',true),('agent-documents',true),('agentis-backups',true);CREATE POLICY old_reviewed_fixture ON storage.objects FOR ALL TO PUBLIC USING(true)WITH CHECK(true);",'agentis_bootstrap')
        def run(text,prefix='',user='postgres',ok=True):return sql(prefix+'\n'+text,user,'postgres',ok)
        def setting(k,v):return "SET agentis."+k+"='"+v+"';\n"
        run((final/'00-capture.sql').read_text(),setting('release_project_reviewed','approved')+setting('release_capture_authorized','approved'))
        digest=sql('SELECT snapshot_sha256 FROM private.agentis_deployment_recovery;').stdout.decode().strip()
        target=setting('release_snapshot_sha256',digest)+setting('release_snapshot_exported','approved')+setting('release_recovery_mode','targeted_test_data')+setting('release_targeted_recovery_approved','approved')+setting('release_test_data_loss_accepted','approved')
        run((final/'00-approve-recovery.sql').read_text(),target)
        sql('UPDATE storage.buckets SET public=false;DROP POLICY old_reviewed_fixture ON storage.objects;','supabase_storage_admin')
        run((final/'01-freeze.sql').read_text(),setting('release_project_reviewed','approved')+setting('release_external_producers_stopped','approved'))
        for stage in manifest['stages'][:17]:
            flags=(approval(stage)+target).replace("SET agentis.release_backup_restored='approved';\n",'')
            run((final/stage['file']).read_text(),flags)
        common=(approval(manifest['stages'][17])+target).replace("SET agentis.release_backup_restored='approved';\n",'')
        # Component setup of helper + audit facilities; full production helper guard deliberately
        # refuses the simplified fixture, preserving expected initial inventory/native fingerprints.
        expect(run((final/'storage/18a-helper.sql').read_text(),common,ok=False).returncode!=0,'full helper refuses a catalog not matching managed Storage metadata')
        a=(final/'storage/18a-helper.sql').read_text()
        run('BEGIN;SET LOCAL search_path=pg_catalog;'+a[a.index('CREATE FUNCTION private.agentis_document_file_authorized_v1'):],common)
        policies=(final/'storage/18b-policies-owner.sql').read_text()
        run(policies,setting('release_storage_policy_reviewed','approved'),user='supabase_storage_admin')
        def boundary():return sql('SELECT private.agentis_assert_storage_rls_boundary_v1();',check=False)
        expect(boundary().returncode==0,'residual native CRUD grants accepted with ordinary NOLOGIN roles and RLS')
        expect(sql("SELECT has_table_privilege('anon','storage.objects','SELECT')AND has_table_privilege('authenticated','storage.objects','DELETE');").stdout.strip()==b't','native ACLs remain present, not falsely reported as revoked')
        expect(run((final/'storage/18-acl-owner.sql').read_text(),ok=False).returncode!=0,'retired ACL script cannot modify native grants')
        before_acl=sql("SELECT md5(relacl::text)FROM pg_class WHERE oid='storage.objects'::regclass;").stdout
        sql('ALTER ROLE authenticated LOGIN;','agentis_bootstrap')
        expect(boundary().returncode!=0,'ordinary LOGIN is rejected')
        sql('ALTER ROLE authenticated NOLOGIN;','agentis_bootstrap')
        sql('GRANT TRUNCATE ON storage.objects TO anon;','supabase_storage_admin')
        expect(boundary().returncode!=0,'TRUNCATE bypassing RLS is rejected')
        sql('REVOKE TRUNCATE ON storage.objects FROM anon;','supabase_storage_admin')
        sql('GRANT TRIGGER ON storage.objects TO authenticated;','supabase_storage_admin')
        expect(boundary().returncode!=0,'ordinary trigger attachment privilege is rejected')
        sql('REVOKE TRIGGER ON storage.objects FROM authenticated;','supabase_storage_admin')
        sql('GRANT SELECT ON storage.objects TO anon WITH GRANT OPTION;','supabase_storage_admin')
        expect(boundary().returncode!=0,'ordinary native privilege delegation is rejected')
        sql('REVOKE GRANT OPTION FOR SELECT ON storage.objects FROM anon;','supabase_storage_admin')
        sql('ALTER TABLE storage.objects OWNER TO postgres;','agentis_bootstrap')
        expect(boundary().returncode!=0,'native Storage ownership changes are rejected')
        sql('ALTER TABLE storage.objects OWNER TO supabase_storage_admin;','agentis_bootstrap')
        sql('ALTER TABLE storage.objects DISABLE ROW LEVEL SECURITY;','supabase_storage_admin')
        expect(boundary().returncode!=0,'disabled object RLS is rejected')
        sql('ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;CREATE POLICY unsafe_bucket ON storage.buckets FOR UPDATE TO authenticated USING(true)WITH CHECK(true);','supabase_storage_admin')
        expect(boundary().returncode!=0,'ordinary bucket-setting policy is rejected')
        sql('DROP POLICY unsafe_bucket ON storage.buckets;','supabase_storage_admin')
        sql('CREATE VIEW public.fixture_storage_view AS SELECT * FROM storage.objects;GRANT SELECT ON public.fixture_storage_view TO authenticated;','agentis_bootstrap')
        expect(boundary().returncode!=0,'indirect Storage view exposed through Data API is rejected')
        sql('DROP VIEW public.fixture_storage_view;','agentis_bootstrap')
        sql("CREATE FUNCTION private.fixture_sql_exec(q text)RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$BEGIN EXECUTE q;END$$;",'agentis_bootstrap')
        expect(boundary().returncode!=0,'unsealed arbitrary-SQL definer routine is rejected')
        sql('DROP FUNCTION private.fixture_sql_exec(text);','agentis_bootstrap')
        sql('CREATE FUNCTION private.fixture_storage_leak()RETURNS SETOF storage.objects LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$SELECT * FROM storage.objects$$;','agentis_bootstrap')
        expect(boundary().returncode!=0,'unsealed privileged Storage read wrapper is rejected')
        sql('DROP FUNCTION private.fixture_storage_leak();','agentis_bootstrap')
        sql('CREATE FUNCTION private.fixture_storage_quoted()RETURNS SETOF storage.objects LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$SELECT * FROM "storage"."objects"$$;','agentis_bootstrap')
        expect(boundary().returncode!=0,'quoted Storage identifiers in a privileged wrapper are rejected')
        sql('DROP FUNCTION private.fixture_storage_quoted();','agentis_bootstrap')
        sql('CREATE FUNCTION private.fixture_storage_unqualified()RETURNS SETOF storage.objects LANGUAGE sql SECURITY DEFINER SET search_path=storage,pg_catalog AS $$SELECT * FROM objects$$;','agentis_bootstrap')
        expect(boundary().returncode!=0,'unqualified Storage table through search_path in privileged wrapper is rejected')
        sql('DROP FUNCTION private.fixture_storage_unqualified();','agentis_bootstrap')
        sql('CREATE SCHEMA graphql_public;GRANT USAGE ON SCHEMA graphql_public TO authenticated;CREATE FUNCTION graphql_public.fixture_storage_leak()RETURNS SETOF storage.objects LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$SELECT * FROM storage.objects$$;','agentis_bootstrap')
        expect(boundary().returncode!=0,'privileged wrapper in the exposed GraphQL schema is also rejected')
        sql('DROP SCHEMA graphql_public CASCADE;','agentis_bootstrap')
        review=(final/'storage/18-approve-rls-review.sql').read_text()
        def review_flags():
            digest=sql("SELECT encode(sha256(convert_to(private.agentis_storage_security_inventory_v1()::text,'UTF8')),'hex');").stdout.decode().strip()
            return setting('release_storage_rls_reviewed','approved')+setting('release_storage_indirect_paths_reviewed','approved')+setting('release_storage_login_roles_reviewed','approved')+setting('release_storage_api_schemas_reviewed','approved')+setting('release_storage_exposed_api_schemas','public')+setting('release_storage_inventory_sha256',digest)+setting('release_storage_trusted_login_roles','agentis_bootstrap,postgres,supabase_storage_admin')
        expect(run(review,ok=False).returncode!=0,'indirect-path and login-role reviews cannot be assumed')
        sql('CREATE ROLE unreviewed_sql_login LOGIN;GRANT authenticated TO unreviewed_sql_login;','agentis_bootstrap')
        expect(run(review,review_flags(),ok=False).returncode!=0,'untrusted SQL login able to assume authenticated cannot be silently approved')
        sql('DROP ROLE unreviewed_sql_login;','agentis_bootstrap')
        expect(run(review,review_flags()+setting('release_storage_exposed_api_schemas','public,storage'),ok=False).returncode!=0,'native Storage schema cannot be exposed as a generic Data API RPC schema')
        run(review,review_flags())
        c=(final/'storage/18c-verify-receipt.sql').read_text()
        expect(run(c,common,ok=False).returncode!=0,'full finalizer retains native protection fingerprints guard (no fixture forgery)')
        component='BEGIN;SET LOCAL search_path=pg_catalog;'+c[c.index('DO $$DECLARE f record;'):]
        sql('DROP POLICY agentis_files_delete ON storage.objects;','supabase_storage_admin')
        expect(run(component,ok=False).returncode!=0,'incomplete four-policy set writes no receipt')
        definition=json.loads((final/'storage/18-policy-definitions.json').read_text())['agentis_files_delete']['predicate']
        sql('CREATE POLICY agentis_files_delete ON storage.objects FOR DELETE TO authenticated USING('+definition+');','supabase_storage_admin')
        sql("UPDATE storage.buckets SET public=true WHERE id='agent-documents';",'supabase_storage_admin')
        expect(run(component,ok=False).returncode!=0,'public bucket writes no receipt')
        sql('UPDATE storage.buckets SET public=false;','supabase_storage_admin')
        sql('CREATE ROLE late_sql_login LOGIN;','agentis_bootstrap')
        expect(run(component,ok=False).returncode!=0,'login inventory drift after approval writes no receipt')
        sql('DROP ROLE late_sql_login;','agentis_bootstrap')
        sql('CREATE FUNCTION public.fixture_new_rpc()RETURNS int LANGUAGE sql AS $$SELECT 1$$;','agentis_bootstrap')
        expect(run(component,ok=False).returncode!=0,'callable RPC inventory drift after approval writes no receipt')
        sql('DROP FUNCTION public.fixture_new_rpc();','agentis_bootstrap')
        run(component)
        expect(sql("SELECT strategy='platform_managed_rls'AND NOT native_acls_modified AND verified_at IS NOT NULL FROM private.agentis_storage_rls_review WHERE id=1;").stdout.strip()==b't','honest RLS strategy receipt records that native ACLs were not modified')
        expect(sql('SELECT count(*) FROM private.agentis_release_steps;').stdout.strip()==b'18','stage18 component receipt committed only after RLS and SQL/login checks')
        # Fictional identities; SQL tests simulate a trusted gateway setting verified JWT claims.
        admin='90000000-0000-0000-0000-000000000002';agent='90000000-0000-0000-0000-000000000006';custom='90000000-0000-0000-0000-000000000007';empty='90000000-0000-0000-0000-000000000008'
        fixture="INSERT INTO auth.users(id,email)VALUES('"+admin+"','admin@example.invalid'),('"+agent+"','agent@example.invalid'),('"+custom+"','custom@example.invalid'),('"+empty+"','empty@example.invalid');INSERT INTO public.profiles(id,email,role,actif)VALUES('"+admin+"','admin@example.invalid','admin_rh',true);SET request.jwt.claim.sub='"+admin+"';INSERT INTO public.structures(id,nom)VALUES(101,'FICTIF A'),(102,'FICTIF B');INSERT INTO public.services(id,nom)VALUES(301,'FICTIF');INSERT INTO public.sites(id,nom,structure_id)VALUES(201,'FICTIF A',101),(202,'FICTIF B',102);INSERT INTO public.agents(id,nom,site_id,service_id)VALUES(401,'FICTIF A',201,301),(402,'FICTIF B',202,301);INSERT INTO public.security_roles(id,key,name,base_role,scope_type,is_system,active)VALUES(77,'fixture_view','FICTIF','admin_rh','site',false,true),(78,'fixture_empty','FICTIF','super_admin','global',false,true);INSERT INTO public.security_role_permissions(id,role_id,permission_key,created_at)VALUES(771,77,'documents.view',clock_timestamp());INSERT INTO public.profiles(id,email,role,actif,agent_id,site_id,custom_role_id)VALUES('"+agent+"','agent@example.invalid','agent',true,401,201,NULL),('"+custom+"','custom@example.invalid','admin_rh',true,NULL,201,77),('"+empty+"','empty@example.invalid','super_admin',true,NULL,NULL,78);INSERT INTO public.agent_affectations(agent_id,site_id,service_id,date_debut,date_fin,actif)VALUES(402,201,301,current_date-1,current_date+10,true);"
        sql(fixture,'agentis_bootstrap')
        sql("INSERT INTO storage.objects VALUES('20000000-0000-0000-0000-000000000001','documents-rh','401/fictitious.txt'),('20000000-0000-0000-0000-000000000002','documents-rh','402/fictitious.txt'),('20000000-0000-0000-0000-000000000003','agentis-backups','401/backup.txt');",'supabase_storage_admin')
        def actor_query(uid,query,role='authenticated',ok=True):return run("SET ROLE "+role+";SET request.jwt.claim.sub='"+uid+"';"+query,ok=ok)
        def count(uid,role='authenticated'):return int(actor_query(uid,'SELECT count(*)FROM storage.objects;',role).stdout.splitlines()[-1])
        expect(count(admin)==0,'new allow policies do not reopen Storage while deployment is frozen')
        reopen=setting('release_application_checks_passed','approved')+setting('release_privileged_producers_reviewed','approved')
        sql('CREATE POLICY unexpected_after_receipt ON storage.objects FOR SELECT TO PUBLIC USING(true);','supabase_storage_admin')
        expect(run((final/'99-reopen.sql').read_text(),reopen,ok=False).returncode!=0,'policy drift between stage18 receipt and reopening is rejected')
        sql('DROP POLICY unexpected_after_receipt ON storage.objects;','supabase_storage_admin')
        run((final/'99-reopen.sql').read_text(),reopen)
        expect(count(admin)==2,'standard RH reads both permitted documents but no backup object')
        expect(count(agent)==1,'standard agent reads only own document')
        expect(count(custom)==1,'custom explicit documents.view respects primary site perimeter; supplementary assignment gives no RH access')
        expect(count(empty)==0,'empty custom role never inherits super_admin document access')
        expect(count(admin,'anon')==0,'anonymous SQL sees no documents despite residual SELECT grant')
        expect(actor_query(admin,"INSERT INTO storage.objects VALUES('20000000-0000-0000-0000-000000000004','documents-rh','401/forbidden.txt');",'anon',False).returncode!=0,'anonymous INSERT denied despite residual INSERT grant')
        expect(actor_query(custom,"INSERT INTO storage.objects VALUES('20000000-0000-0000-0000-000000000004','documents-rh','401/forbidden.txt');",ok=False).returncode!=0,'view-only custom role cannot upload despite native INSERT grant')
        actor_query(custom,"UPDATE storage.objects SET name='401/changed.txt'WHERE name='402/fictitious.txt';DELETE FROM storage.objects WHERE name='402/fictitious.txt';")
        expect(sql("SELECT count(*)FROM storage.objects WHERE name='402/fictitious.txt';",'supabase_storage_admin').stdout.strip()==b'1','out-of-scope UPDATE/DELETE changes zero rows')
        expect(actor_query(admin,"INSERT INTO storage.objects VALUES('20000000-0000-0000-0000-000000000004','agentis-backups','401/forbidden.txt');",ok=False).returncode!=0,'ordinary RH cannot write backup objects')
        after_acl=sql("SELECT md5(relacl::text)FROM pg_class WHERE oid='storage.objects'::regclass;").stdout
        expect(before_acl==after_acl,'native Storage ACLs unchanged end to end, grantors retained')
        run((final/'recovery/01-contain.sql').read_text())
        expect(count(admin)==0,'containment denies document access without reopening anonymous grants')
        (out/'limits.json').write_text(json.dumps({'storage_catalog':'simplified fictional SQL fixture','full_native_storage_positive_test':False,'native_hash_guard_refusal_tested':True,'rls_and_indirect_role_checks_executed':True,'jwt_claims':'SQL fixture simulation, not real Auth in this run','native_acls_modified_in_release':False},indent=2))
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
    print(json.dumps({'passed': len(results), 'failed': 0, 'storage_positive_test': 'supported RLS strategy, simplified native SQL catalog'}))


if __name__ == '__main__':
    main()
