// I4 versioned execution plan contract, deliberately independent of the I2 portfolio format.
import {createHash} from 'node:crypto';
import {exact,identifier,timestamp,requireValue} from '../i2/contract.mjs';
export const SCHEMA='omnidite.os.execution.v1',MAX=400,MAX_BYTES=256000;
export const digest=v=>createHash('sha256').update(JSON.stringify(v)).digest('hex');
const ok=requireValue;
const date=v=>v===null||typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v+'T00:00:00.000Z'))&&new Date(v+'T00:00:00.000Z').toISOString().slice(0,10)===v;
const id=v=>identifier(v);
const state=v=>['planned','active','blocked','completed','cancelled'].includes(v);
const sort=(a,b)=>a.id<b.id?-1:a.id>b.id?1:0;
function base(p,keys,now){
 ok(exact(p,keys)&&id(p.id)&&id(p.project_id)&&typeof p.title==='string'&&p.title===p.title.trim()&&p.title.length>0&&p.title.length<=180&&!/[\u0000-\u001f\u007f]/.test(p.title)&&state(p.status)&&Number.isInteger(p.progress)&&p.progress>=0&&p.progress<=100&&(p.status==='completed')===(p.progress===100)&&date(p.due_date)&&timestamp(p.source_updated_at)&&Date.parse(p.source_updated_at)<=now,'Invalid execution record');
 return Object.fromEntries(keys.map(k=>[k,p[k]]));
}
export function manifest(v,w,now=Date.now()){
 ok(exact(v,['workspace_id','portfolio_revision','milestones','tasks'])&&id(w)&&v.workspace_id===w&&Number.isInteger(v.portfolio_revision)&&v.portfolio_revision>0&&v.portfolio_revision<=2147483647,'Invalid execution scope');
 ok(Array.isArray(v.milestones)&&Array.isArray(v.tasks)&&v.milestones.length<=MAX&&v.tasks.length<=MAX,'Execution record limit');
 const mk=['id','project_id','title','status','progress','due_date','source_updated_at'],tk=[...mk,'milestone_id','depends_on'];
 const ms=v.milestones.map(p=>base(p,mk,now)).sort(sort),ts=v.tasks.map(p=>base(p,tk,now)).sort(sort);
 const mm=new Map(ms.map(p=>[p.id,p])),tm=new Map(ts.map(p=>[p.id,p]));ok(mm.size===ms.length&&tm.size===ts.length,'Duplicate execution IDs');
 for(const t of ts){
  ok(t.milestone_id===null||id(t.milestone_id)&&mm.get(t.milestone_id)?.project_id===t.project_id,'Invalid milestone linkage');
  ok(Array.isArray(t.depends_on)&&t.depends_on.length<=50&&new Set(t.depends_on).size===t.depends_on.length&&t.depends_on.every(d=>id(d)&&d!==t.id&&tm.get(d)?.project_id===t.project_id),'Invalid task dependency');
  t.depends_on=[...t.depends_on].sort();
  if(t.status==='completed')ok(t.depends_on.every(d=>tm.get(d).status==='completed'),'Completed task has incomplete dependency');
 }
 const visiting=new Set(),done=new Set();
 function visit(i){if(done.has(i))return;ok(!visiting.has(i),'Cyclic task dependency');visiting.add(i);for(const d of tm.get(i).depends_on)visit(d);visiting.delete(i);done.add(i)}
 for(const t of ts)visit(t.id);
 for(const m of ms)if(m.status==='completed')ok(ts.filter(t=>t.milestone_id===m.id).every(t=>['completed','cancelled'].includes(t.status)),'Completed milestone has open tasks');
 const clean={workspace_id:w,portfolio_revision:v.portfolio_revision,milestones:ms,tasks:ts};ok(Buffer.byteLength(JSON.stringify(clean))<=MAX_BYTES,'Execution payload too large');return clean;
}
export function snapshot(v,w,now=Date.now()){
 ok(exact(v,['schema','source','workspace_id','portfolio_revision','revision','captured_at','milestones','tasks'])&&v.schema===SCHEMA&&v.source==='omnidite-os'&&Number.isInteger(v.revision)&&v.revision>0&&v.revision<=2147483647&&timestamp(v.captured_at)&&Date.parse(v.captured_at)<=now+60000,'Invalid execution snapshot');
 const m=manifest({workspace_id:v.workspace_id,portfolio_revision:v.portfolio_revision,milestones:v.milestones,tasks:v.tasks},w,Date.parse(v.captured_at));return {schema:SCHEMA,source:'omnidite-os',workspace_id:w,portfolio_revision:m.portfolio_revision,revision:v.revision,captured_at:v.captured_at,milestones:m.milestones,tasks:m.tasks};
}
export function plan(m,previous,portfolio,w,now=Date.now()){
 const v=manifest(m,w,now);ok(portfolio&&portfolio.workspace_id===w&&portfolio.revision===v.portfolio_revision,'Portfolio revision changed or unavailable');
 const ids=new Set(portfolio.projects.map(p=>p.id));ok([...v.milestones,...v.tasks].every(p=>ids.has(p.project_id)),'Unknown portfolio project ID');
 // Known aggregate counts must agree with the individual records; null counts remain unknown.
 for(const p of portfolio.projects){if(p.milestone_total!==null){const a=v.milestones.filter(x=>x.project_id===p.id);ok(a.length===p.milestone_total&&a.filter(x=>x.status==='completed').length===p.milestone_completed,'Portfolio milestone counts conflict')}}
 const prior=previous?snapshot(previous,w,now):null;
 const delta=(a,b)=>{const x=new Map(a.map(p=>[p.id,p])),y=new Map(b.map(p=>[p.id,p]));return {added:[...y.keys()].filter(i=>!x.has(i)),removed:[...x.keys()].filter(i=>!y.has(i)),changed:[...y.keys()].filter(i=>x.has(i)&&JSON.stringify(x.get(i))!==JSON.stringify(y.get(i)))}};
 const expected_revision=prior?.revision??0,change={milestones:delta(prior?.milestones??[],v.milestones),tasks:delta(prior?.tasks??[],v.tasks)};
 return {manifest:v,expected_revision,change,confirmation:digest({manifest:v,expected_revision})};
}
