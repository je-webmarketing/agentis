"""Offline release assembly. Preserves validated managed/manual originals. Never connects."""
from pathlib import Path
import json,hashlib,re,shutil,tarfile
ROOT=Path(__file__).resolve().parents[1];D=ROOT/'supabase/release/final';M=ROOT/'supabase/release/managed'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 m=json.loads((M/'manifest.json').read_text());stages=[]
 for e in m['stages'][:17]:
  original=(M/e['file']).read_text();needle="OR current_setting('agentis.release_backup_restored',true) IS DISTINCT FROM 'approved'"
  assert original.count(needle)==1
  text=original.replace(needle,"OR private.agentis_release_recovery_ready_v1() IS DISTINCT FROM true")
  names=sorted(set(re.findall(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+((?:public|private)\.[a-zA-Z0-9_]+)',original,re.I)))
  literals=','.join("'"+n+"'"for n in names)
  if names:
   seal="\nINSERT INTO private.agentis_deployment_safe_functions(stage,signature,definition,definition_md5,owner_name,acl) SELECT "+str(e['order'])+",p.oid::regprocedure::text,pg_get_functiondef(p.oid),md5(pg_get_functiondef(p.oid)),pg_get_userbyid(p.proowner),COALESCE(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname||'.'||p.proname) IN("+literals+");\n"
   assert text.rstrip().endswith('COMMIT;')
   text=text.rstrip()[:-7]+seal+'COMMIT;\n'
  (D/e['file']).write_text('-- FINAL LOCAL CANDIDATE: alternative recovery requires explicit recorded approval.\n'+text)
  stages.append({**e,'previous_validated_sha256':sha(M/e['file']),'sha256':sha(D/e['file']),'status':'prepared_guard_and_seal_change_see_validation'})
 source=(M/m['stages'][17]['file']).read_text()
 common=source[source.index('DO $managed_preflight$'):source.index('-- BLOCKED for the CSV12')].replace("OR current_setting('agentis.release_backup_restored',true) IS DISTINCT FROM 'approved'","OR private.agentis_release_recovery_ready_v1() IS DISTINCT FROM true")
 native=source[source.index('DO $storage_functions$'):source.index('CREATE FUNCTION private.agentis_document_file_authorized_v1')]
 helper=source[source.index('CREATE FUNCTION private.agentis_document_file_authorized_v1'):source.index('\n\n\nDO $$DECLARE p record;')]
 helper=helper.replace("BEGIN\n IF action","BEGIN\n IF NOT EXISTS(SELECT 1 FROM private.agentis_deployment_recovery WHERE id=1 AND NOT frozen AND NOT contained AND application_ready)THEN RETURN false;END IF;\n IF action",1)
 expected=re.search(r'\$storage_expected\$(.*?)\$storage_expected\$',source,re.S).group(1)
 a="""BEGIN;
SET LOCAL search_path=pg_catalog;
"""+common+"""
DO $$DECLARE saved jsonb;BEGIN
 IF current_user<>'postgres' OR session_user<>'postgres' THEN RAISE EXCEPTION 'Reviewed postgres helper operator required';END IF;
 SELECT snapshot->'storage_policies' INTO STRICT saved FROM private.agentis_deployment_recovery WHERE id=1 AND frozen;
 IF saved IS DISTINCT FROM $expected$"""+expected+"""$expected$::jsonb THEN RAISE EXCEPTION 'Initial Storage policy inventory differs';END IF;
 IF EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage'AND tablename='objects')THEN RAISE EXCEPTION 'Storage writes not frozen: remove reviewed old policies via authorized Dashboard';END IF;
 IF (SELECT count(*) FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3 THEN RAISE EXCEPTION 'All three buckets must be private';END IF;
 IF to_regprocedure('private.agentis_document_file_authorized_v1(text,text)') IS NOT NULL THEN RAISE EXCEPTION 'Helper exists: no automatic replacement';END IF;
END $$;
"""+native+helper+"\nCOMMIT;\n"
 (D/'storage/18a-helper.sql').write_text(a)
 # SQL definitions are unchanged. Dashboard executes these same four policy definitions.
 policies='\n'.join(l for l in source.splitlines()if l.startswith('CREATE POLICY agentis_files_'))
 (D/'storage/18b-policies-owner.sql').write_text("""-- OPTIONAL SQL equivalent of the Dashboard operations. Existing authorized Storage owner only.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $$BEGIN
 IF current_setting('agentis.release_storage_policy_reviewed',true) IS DISTINCT FROM 'approved'
 OR current_database()<>'postgres' OR NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='storage'AND c.relname='objects'AND c.relowner=current_user::regrole)
 THEN RAISE EXCEPTION 'Existing authorized Storage owner required; no role escalation';END IF;
 IF EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage'AND tablename='objects')THEN RAISE EXCEPTION 'Policies not empty: no overwrite';END IF;
 IF (SELECT count(*) FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3 THEN RAISE EXCEPTION 'Private buckets required';END IF;
END $$;
"""+policies+'\nCOMMIT;\n')
 # Generate the exact expected catalog representation in a local transaction, never guessing deparser text.
 (D/'storage/18-policy-definitions.json').write_text(json.dumps({n:{'command':cmd,'action':action,'predicate':"bucket_id IN('documents-rh','agent-documents')AND private.agentis_document_file_authorized_v1('"+action+"',name)"}for n,cmd,action in [('agentis_files_select','SELECT','view'),('agentis_files_insert','INSERT','create'),('agentis_files_update','UPDATE','edit'),('agentis_files_delete','DELETE','delete')]},indent=2)+'\n')
 # Final verifier creates reference policies on an empty temporary LIKE table and compares pg_policies.
 ref=policies.replace(' ON storage.objects ',' ON pg_temp.agentis_policy_reference ')
 c='BEGIN;\nSET LOCAL search_path=pg_catalog;\n'+common+native+"""
DO $$DECLARE f record;BEGIN
 SELECT p.*,pg_get_userbyid(p.proowner) AS owner_name INTO STRICT f FROM pg_proc p WHERE p.oid=to_regprocedure('private.agentis_document_file_authorized_v1(text,text)');
 IF f.owner_name<>'postgres' OR NOT f.prosecdef OR f.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[]
 OR has_function_privilege('anon',f.oid,'EXECUTE') OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')THEN RAISE EXCEPTION 'Document helper security differs';END IF;
 IF md5(pg_get_functiondef(f.oid)) IS DISTINCT FROM (SELECT helper_md5 FROM private.agentis_deployment_recovery WHERE id=1)THEN RAISE EXCEPTION 'Helper body changed after review';END IF;
 IF EXISTS(SELECT 1 FROM aclexplode(COALESCE(f.proacl,acldefault('f',f.proowner)))WHERE grantee=0 AND privilege_type='EXECUTE')THEN RAISE EXCEPTION 'PUBLIC helper execute forbidden';END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='storage.objects'::regclass AND relrowsecurity)THEN RAISE EXCEPTION 'Storage RLS disabled';END IF;
 IF (SELECT count(*) FROM storage.buckets WHERE id IN('documents-rh','agent-documents','agentis-backups')AND public IS FALSE)<>3 THEN RAISE EXCEPTION 'Buckets must stay private';END IF;
 IF EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid IN('storage.objects'::regclass,'storage.buckets'::regclass)AND attacl IS NOT NULL AND cardinality(attacl)>0)THEN RAISE EXCEPTION 'Unreviewed Storage column grants';END IF;
END $$;
DO $$DECLARE v jsonb;digest text;r private.agentis_storage_rls_review;BEGIN
 PERFORM private.agentis_assert_storage_rls_boundary_v1();
 SELECT * INTO STRICT r FROM private.agentis_storage_rls_review WHERE id=1 AND strategy='platform_managed_rls'AND NOT native_acls_modified;
 v:=private.agentis_storage_security_inventory_v1();digest:=encode(sha256(convert_to(v::text,'UTF8')),'hex');
 IF r.inventory_sha256<>digest THEN RAISE EXCEPTION 'Storage SQL paths, roles or ACL inventory changed after review';END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolcanlogin AND rolname<>ALL(r.trusted_login_roles))THEN RAISE EXCEPTION 'Unreviewed login role';END IF;
END $$;
CREATE TEMP TABLE agentis_policy_reference(LIKE storage.objects) ON COMMIT DROP;
"""+ref+"""
DO $$DECLARE wanted jsonb;actual jsonb;BEGIN
 SELECT jsonb_agg(jsonb_build_object('policyname',policyname,'permissive',permissive,'roles',roles,'cmd',cmd,'qual',qual,'with_check',with_check)ORDER BY policyname) INTO wanted FROM pg_policies WHERE schemaname=pg_my_temp_schema()::regnamespace::text AND tablename='agentis_policy_reference';
 SELECT jsonb_agg(jsonb_build_object('policyname',policyname,'permissive',permissive,'roles',roles,'cmd',cmd,'qual',qual,'with_check',with_check)ORDER BY policyname) INTO actual FROM pg_policies WHERE schemaname='storage'AND tablename='objects';
 IF actual IS DISTINCT FROM wanted THEN RAISE EXCEPTION 'Exact four Storage policies not present (including UPDATE old/new checks)';END IF;
END $$;
UPDATE private.agentis_storage_rls_review SET verified_at=clock_timestamp(),verified_inventory_sha256=inventory_sha256,verified_policies_sha256=(SELECT encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(p)ORDER BY policyname),'[]')::text,'UTF8')),'hex')FROM pg_policies p WHERE schemaname='storage'AND tablename='objects') WHERE id=1 AND strategy='platform_managed_rls'AND NOT native_acls_modified;
INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(18,'"""+m['stages'][17]['source_sha256']+"""');
COMMIT;
"""
 # Record the exact reviewed helper immediately after installing it, under the same transaction.
 a=a.replace('\nCOMMIT;',"\nUPDATE private.agentis_deployment_recovery SET helper_md5=md5(pg_get_functiondef('private.agentis_document_file_authorized_v1(text,text)'::regprocedure)) WHERE id=1;\nCOMMIT;")
 review_support=(D/'storage/18-review-support.sql').read_text()
 a=a.replace('\nCOMMIT;','\n'+review_support+'\nCOMMIT;')
 (D/'storage/18a-helper.sql').write_text(a);(D/'storage/18c-verify-receipt.sql').write_text(c)
 resume="BEGIN;SET LOCAL search_path=pg_catalog;DO $$BEGIN IF current_user<>'postgres'OR session_user<>'postgres'OR current_database()<>'postgres'OR current_setting('agentis.release_resume_authorized',true)IS DISTINCT FROM'approved'OR(SELECT count(*)FROM private.agentis_release_steps)<>18 THEN RAISE EXCEPTION 'Approved resume and all receipts required';END IF;END $$;\n"+native+c[c.index('DO $$DECLARE f record;'):c.index('INSERT INTO private.agentis_release_steps(stage,source_sha256)VALUES(18,')]+"UPDATE private.agentis_deployment_recovery SET contained=false WHERE id=1 AND frozen;\nCOMMIT;\n"
 (D/'recovery/04-verify-resume.sql').write_text(resume)
 stages.append({'order':18,'files':['storage/18a-helper.sql','storage/18-review-indirect.sql','storage/18-approve-rls-review.sql','storage/18c-verify-receipt.sql'],'source':m['stages'][17]['source'],'source_sha256':m['stages'][17]['source_sha256'],'status':'platform_managed_rls_catalog_review_required','strategy':'platform_managed_rls','native_acl_mutations':False,'policy_method':'official_dashboard','dashboard_definitions':'storage/18-policy-definitions.json','optional_policy_sql':'storage/18b-policies-owner.sql'})
 (D/'manifest.json').write_text(json.dumps({'production_authorized':False,'automatic_execution':False,'target_database':'postgres','postgres_version':'17.6','stages':stages},indent=2)+'\n')
 run=D/'run';run.mkdir(exist_ok=True)
 for e in stages[:17]:
  (run/(str(e['order']).zfill(2)+'.sql')).write_text("\\set ON_ERROR_STOP on\n\\ir ../operator-settings.sql\nSET agentis.release_reviewed_source='"+e['source_sha256']+"';\n\\ir ../"+e['file']+"\n")
 for n,f in [('00-capture','00-capture.sql'),('00-approve-recovery','00-approve-recovery.sql'),('00-freeze','01-freeze.sql'),('18a','storage/18a-helper.sql'),('18-review','storage/18-review-indirect.sql'),('18-approve-review','storage/18-approve-rls-review.sql'),('18b','storage/18b-policies-owner.sql'),('18c','storage/18c-verify-receipt.sql'),('99-reopen','99-reopen.sql')]:
  (run/(n+'.sql')).write_text("\\set ON_ERROR_STOP on\n\\ir ../operator-settings.sql\n"+("SET agentis.release_reviewed_source='"+m['stages'][17]['source_sha256']+"';\n"if n.startswith('18')else'')+"\\ir ../"+f+"\n")
 # Full local application, without secrets, dependency changes, SQL, tests or release tools.
 app=ROOT/'releases/global-secure-application';app.mkdir(parents=True,exist_ok=True)
 paths=[p for folder in ['app','lib','components','public']for p in(ROOT/folder).rglob('*')if p.is_file()and '__pycache__'not in p.parts and not p.name.startswith('.env')]
 paths += [ROOT/n for n in ['package.json','package-lock.json','tsconfig.json','next-env.d.ts','next.config.ts','postcss.config.mjs','proxy.ts','eslint.config.mjs','netlify.toml','components.json']if(ROOT/n).exists()]
 with tarfile.open(app/'application.tar.gz','w:gz')as t:
  for p in sorted(paths):t.add(p,arcname=str(p.relative_to(ROOT)))
 (app/'manifest.json').write_text(json.dumps({'files':{str(p.relative_to(ROOT)):sha(p)for p in sorted(paths)},'requires_final_sql_steps':list(range(1,19)),'display_corrections':['app/dashboard/mon-espace/page.tsx','app/dashboard/agents/[id]/AgentProfile.tsx','app/dashboard/agents/[id]/AccountContactEmail.tsx','lib/services/AgentDisplayData.ts'],'not_deployed':True},indent=2)+'\n')
 supporting=[ROOT/'scripts/prepare-final-deployment.py',ROOT/'scripts/test-final-deployment-local.py',ROOT/'scripts/test-storage-rls-local.py',ROOT/'docs/storage-supported-rls.md',ROOT/'tests/final-deployment-package.test.mjs',ROOT/'docs/secure-deployment-preparation.md']+[p for p in(ROOT/'releases/global-maintenance').rglob('*')if p.is_file()]
 archive_manifest=json.loads((D/'manifest.json').read_text());archive_manifest['supporting_files']={str(p.relative_to(ROOT)):sha(p)for p in supporting};archive_manifest['application']={'archive':'releases/global-secure-application/application.tar.gz','sha256':sha(app/'application.tar.gz'),'manifest_sha256':sha(app/'manifest.json')};(D/'manifest.json').write_text(json.dumps(archive_manifest,indent=2)+'\n')
 files=[p for p in D.rglob('*')if p.is_file()and p.name not in ['CHECKSUMS.sha256','validation.json']]
 (D/'CHECKSUMS.sha256').write_text(''.join(sha(p)+'  '+str(p.relative_to(D))+'\n'for p in sorted(files)))
 print('Prepared 17 guarded final copies + split stage18 + application archive; nothing executed')
if __name__=='__main__':main()
