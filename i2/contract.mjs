// I2 narrow portfolio contract; no raw OS records or credentials cross this boundary.
import {createHash} from 'node:crypto';
export const SCHEMA='omnidite.os.portfolio.v1', MAX_PROJECTS=200, MAX_BYTES=256000;
export const ID=/^[A-Za-z0-9_-]{1,100}$/;
export const hash=s=>createHash('sha256').update(s).digest('hex');
export const identifier=v=>typeof v==='string'&&ID.test(v);
export function exact(o,keys){return !!o&&typeof o==='object'&&!Array.isArray(o)&&Object.keys(o).length===keys.length&&keys.every(k=>Object.hasOwn(o,k))}
export function timestamp(v){return typeof v==='string'&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString()===v}
export function requireValue(ok,msg){if(!ok)throw new Error(msg)}
const projectKeys=['id','title','status','priority','progress','milestone_total','milestone_completed','source_updated_at'];
export function projects(value,asOf){
 requireValue(Array.isArray(value)&&value.length<=MAX_PROJECTS,'Invalid project count');
 const ids=new Set();
 return value.map(p=>{
  requireValue(exact(p,projectKeys)&&identifier(p.id)&&!ids.has(p.id),'Invalid or duplicate project ID/fields');
  ids.add(p.id);
  requireValue(typeof p.title==='string'&&p.title===p.title.trim()&&p.title.length>0&&p.title.length<=180&&!/[\u0000-\u001f\u007f]/.test(p.title),'Invalid approved title');
  requireValue(['planned','active','on_hold','completed'].includes(p.status)&&['P0','P1','P2','P3'].includes(p.priority)&&Number.isInteger(p.progress)&&p.progress>=0&&p.progress<=100,'Invalid project state');
  const t=p.milestone_total,c=p.milestone_completed;
  requireValue((t===null&&c===null)||(Number.isInteger(t)&&t>=0&&t<=100000&&Number.isInteger(c)&&c>=0&&c<=t),'Invalid milestone counts');
  requireValue(timestamp(p.source_updated_at)&&Date.parse(p.source_updated_at)<=Date.parse(asOf),'Invalid project timestamp');
  return Object.fromEntries(projectKeys.map(k=>[k,p[k]]));
 }).sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
}
export function snapshot(value,workspace,now=Date.now()){
 requireValue(exact(value,['schema','source','workspace_id','revision','captured_at','projects'])&&value.schema===SCHEMA&&value.source==='omnidite-os'&&identifier(workspace)&&value.workspace_id===workspace,'Unexpected snapshot source/workspace');
 requireValue(Number.isSafeInteger(value.revision)&&value.revision>=1&&value.revision<=2147483647&&timestamp(value.captured_at)&&Date.parse(value.captured_at)<=now+60000,'Invalid snapshot revision/time');
 const clean={schema:SCHEMA,source:'omnidite-os',workspace_id:workspace,revision:value.revision,captured_at:value.captured_at,projects:projects(value.projects,value.captured_at)};
 requireValue(Buffer.byteLength(JSON.stringify(clean))<=MAX_BYTES,'Snapshot exceeds limit');
 return clean;
}
export function fingerprint(s){return hash(JSON.stringify(s))}
export function difference(before,after){
 const a=new Map((before||[]).map(p=>[p.id,p])),b=new Map(after.map(p=>[p.id,p]));
 return {added:[...b.keys()].filter(k=>!a.has(k)),removed:[...a.keys()].filter(k=>!b.has(k)),changed:[...b.keys()].filter(k=>a.has(k)&&JSON.stringify(a.get(k))!==JSON.stringify(b.get(k)))};
}
