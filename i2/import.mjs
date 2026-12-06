// Local operator only. No browser storage upload or automatic publication.
import {readFile,stat} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {exact,identifier,projects,snapshot,difference,fingerprint,requireValue,MAX_BYTES} from './contract.mjs';
export function plan(manifest,previous,workspace,now=new Date().toISOString()){
 requireValue(exact(manifest,['workspace_id','projects'])&&identifier(workspace)&&manifest.workspace_id===workspace,'Wrong workspace or manifest fields');
 const prior=previous===null?null:snapshot(previous,workspace,Date.parse(now));
 const selected=projects(manifest.projects,now);
 const change=difference(prior?.projects,selected);
 const input={workspace_id:workspace,expected_revision:prior?.revision??0,projects:selected};
 requireValue(Buffer.byteLength(JSON.stringify(input))<=MAX_BYTES,'Manifest too large');
 return {...input,change,confirmation:fingerprint(input)};
}
export async function current(db,w){return (await db.query('select os_i2.current_snapshot($1) as result',[w])).rows[0].result}
export async function publish(db,p,confirmation,allowRemoved=false){
 requireValue(p.confirmation===confirmation,'Confirmation fingerprint mismatch');
 requireValue(!p.change.removed.length||allowRemoved===true,'Removed IDs require explicit acknowledgment; history is retained');
 return (await db.query('select os_i2.publish($1,$2,$3::jsonb,$4) as result',[p.workspace_id,p.expected_revision,JSON.stringify(p.projects),p.confirmation])).rows[0].result;
}
async function cli(){
 const [mode,file,confirm,removals]=process.argv.slice(2),w=process.env.OS_I2_WORKSPACE;
 if(!['plan','publish'].includes(mode)||!file||!process.env.OS_I2_OPERATOR_DATABASE_URL||!identifier(w)||(mode==='plan'&&(confirm||removals))||(mode==='publish'&&(!confirm||(removals&&removals!=='--acknowledge-removals'))))throw Error('Usage: node import.mjs plan FILE | publish FILE CONFIRMATION [--acknowledge-removals]');
 if((await stat(file)).size>MAX_BYTES)throw Error('Manifest too large');
 const {default:pg}=await import('pg');const db=new pg.Client({connectionString:process.env.OS_I2_OPERATOR_DATABASE_URL,connectionTimeoutMillis:5000,statement_timeout:10000});
 await db.connect();try{
  const manifest=JSON.parse(await readFile(file,'utf8'));
  const p=plan(manifest,await current(db,w),w);
  if(mode==='plan')console.log(JSON.stringify({expected_revision:p.expected_revision,change:p.change,confirmation:p.confirmation,project_count:p.projects.length},null,2));
  else{const result=await publish(db,p,confirm,removals==='--acknowledge-removals');console.log(JSON.stringify({workspace_id:w,revision:result.revision,project_count:result.projects.length}))}
 }finally{await db.end()}
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)cli().catch(()=>{console.error('Import rejected; check scope, manifest, confirmation, revision and database access');process.exitCode=1});
