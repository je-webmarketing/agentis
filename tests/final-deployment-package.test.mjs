import {test} from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import crypto from 'node:crypto'
import {handler} from '../releases/global-maintenance/functions/maintenance.mjs'
const root='supabase/release/final',hash=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex')
test('maintenance edge returns 503 without upstream requests for application and API methods',async()=>{
 const previous=globalThis.fetch;globalThis.fetch=()=>{throw Error('Unexpected outbound request')}
 try{for(const method of ['GET','POST','PUT','PATCH','DELETE','OPTIONS'])for(const path of ['/','/login','/api/admin/users','/.netlify/functions/old']){
  const r=await handler({httpMethod:method,path});assert.equal(r.statusCode,503);assert.equal(r.headers['cache-control'],'no-store');assert.ok(!('set-cookie'in r.headers));assert.ok(r.body.includes('maintenance'))
 }}finally{globalThis.fetch=previous}
})
test('all final assets and validation evidence match SHA256 inventory',()=>{for(const l of fs.readFileSync(root+'/CHECKSUMS.sha256','utf8').trim().split('\n')){const [digest,p]=l.split('  ');assert.equal(hash(root+'/'+p),digest,p)}const v=JSON.parse(fs.readFileSync(root+'/validation.json'));if(v.tested_sql_sha256)for(const [p,digest]of Object.entries(v.tested_sql_sha256))assert.equal(hash(root+'/'+p),digest,p)})
test('new 01-17 candidates preserve the entire validated SQL except reviewed guard/seal additions',()=>{
 const manifest=JSON.parse(fs.readFileSync(root+'/manifest.json'))
 for(const stage of manifest.stages.slice(0,17)){
  let final=fs.readFileSync(root+'/'+stage.file,'utf8').replace(/^-- FINAL LOCAL CANDIDATE:.*\n/,'')
  final=final.replace('OR private.agentis_release_recovery_ready_v1() IS DISTINCT FROM true',"OR current_setting('agentis.release_backup_restored',true) IS DISTINCT FROM 'approved'")
  final=final.replace(/\nINSERT INTO private\.agentis_deployment_safe_functions\(stage,signature,definition,definition_md5,owner_name,acl\) SELECT [^\n]+;\nCOMMIT;\s*$/,'COMMIT;\n')
  const old=fs.readFileSync('supabase/release/managed/'+stage.file,'utf8')
  assert.equal(final.trim(),old.trim(),stage.file)
 }
})
test('previous 18-source validations are preserved, not silently attributed to changed candidates',()=>{
 const evidence=JSON.parse(fs.readFileSync('supabase/release/managed/local-validation.json'))
 assert.equal(Object.keys(evidence.tested_sql_sha256).length,18)
 for(const [f,digest]of Object.entries(evidence.tested_sql_sha256))assert.equal(hash('supabase/release/managed/'+f),digest)
})
test('psql wrappers use ON_ERROR_STOP and the exact ordered source hash without embedded credentials',()=>{
 const m=JSON.parse(fs.readFileSync(root+'/manifest.json'))
 for(const s of m.stages.slice(0,17)){
  const wrapper=fs.readFileSync(root+'/run/'+String(s.order).padStart(2,'0')+'.sql','utf8')
  assert.ok(wrapper.startsWith('\\set ON_ERROR_STOP on\n\\ir ../operator-settings.sql\n'))
  assert.ok(wrapper.includes(s.source_sha256));assert.ok(wrapper.endsWith('\\ir ../'+s.file+'\n'))
 }
 assert.ok(!fs.existsSync(root+'/operator-settings.sql'),'No preapproved operator settings should ship')
})
test('application artifact is bound to its manifest and includes both display corrections',()=>{
 const m=JSON.parse(fs.readFileSync(root+'/manifest.json'));assert.equal(hash(m.application.archive),m.application.sha256)
 assert.equal(hash('releases/global-secure-application/manifest.json'),m.application.manifest_sha256)
 const app=JSON.parse(fs.readFileSync('releases/global-secure-application/manifest.json'))
 for(const f of app.display_corrections)assert.equal(hash(f),app.files[f])
 for(const f of Object.keys(app.files))assert.ok(f.split('/')[0]!=='supabase'&&!f.endsWith('.sql')&&!f.split('/').some(p=>p.startsWith('.env')||['node_modules','.git'].includes(p)),f)
})
test('active stage18 uses platform RLS and contains no native Storage ACL mutation',()=>{
 const m=JSON.parse(fs.readFileSync(root+'/manifest.json'));const s=m.stages.at(-1)
 assert.equal(s.strategy,'platform_managed_rls');assert.equal(s.native_acl_mutations,false)
 assert.ok(!s.files.some(p=>p.includes('acl-owner')))
 for(const f of s.files.filter(p=>p.endsWith('.sql'))){
  const sql=fs.readFileSync(root+'/'+f,'utf8')
  assert.ok(!/^\s*(?:REVOKE|GRANT)\b[^;]*\bON\s+(?:TABLE\s+)?storage\./im.test(sql),f)
  assert.ok(!/ALTER\s+(?:TABLE|FUNCTION|SCHEMA)\s+storage\.[^;]*OWNER\s+TO/i.test(sql),f)
 }
})
test('retired ACL entrypoint cannot silently execute a native ACL change',()=>{
 const sql=fs.readFileSync(root+'/storage/18-acl-owner.sql','utf8')
 assert.match(sql,/RAISE EXCEPTION/);assert.ok(!/^\s*(?:REVOKE|GRANT)\b/im.test(sql))
 const s=fs.readFileSync(root+'/storage/18c-verify-receipt.sql','utf8');assert.match(s,/verified_policies_sha256/);assert.match(s,/NOT native_acls_modified/)
})
