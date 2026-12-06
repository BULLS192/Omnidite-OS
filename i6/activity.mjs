// Safe OS business activity projection. No record names, IDs, contacts, amounts or notes.
export const SCHEMA='omnidite.os.business-activity.v1';
export const STATES=Object.freeze({contacts:['Lead','Active','Inactive'],deals:['Lead','Qualified','Proposal','Won','Lost'],invoices:['Draft','Sent','Paid','Overdue'],expenses:['Recorded','Approved','Reimbursed']});
const exact=(x,k)=>x!==null&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).length===k.length&&k.every(y=>Object.hasOwn(x,y));
const count=n=>Number.isInteger(n)&&n>=0&&n<=1000000;
export function validate(v,workspace,now=Date.now()){
 if(!exact(v,['schema','source','workspace_id','captured_at','counts'])||v.schema!==SCHEMA||v.source!=='omnidite-os-local'||typeof workspace!=='string'||!/^[A-Za-z0-9_-]{1,100}$/.test(workspace)||v.workspace_id!==workspace||typeof v.captured_at!=='string'||!Number.isFinite(Date.parse(v.captured_at))||new Date(v.captured_at).toISOString()!==v.captured_at||Date.parse(v.captured_at)>now+60000||!exact(v.counts,Object.keys(STATES)))throw Error('Invalid OS business activity snapshot');
 const counts={};for(const [type,states] of Object.entries(STATES)){
  if(!exact(v.counts[type],states)||!states.every(s=>count(v.counts[type][s]))||states.reduce((n,s)=>n+v.counts[type][s],0)>1000000)throw Error('Invalid OS activity counts');
  counts[type]=Object.fromEntries(states.map(s=>[s,v.counts[type][s]]))
 }
 return {schema:SCHEMA,source:'omnidite-os-local',workspace_id:workspace,captured_at:v.captured_at,counts};
}
export function projectActivity(os,now=new Date()){
 if(os.profile.id!=='omnidite')throw Error('Omnidite profile required');
 const workspace=os.activeWorkspace().id,counts={};
 for(const [type,states] of Object.entries(STATES)){
  const rows=os.list(type),c=Object.fromEntries(states.map(s=>[s,0])),ids=new Set();
  for(const r of rows){if(r.workspaceId!==workspace||typeof r.id!=='string'||ids.has(r.id)||!Object.hasOwn(c,r.status))throw Error('Invalid or duplicate local record');ids.add(r.id);c[r.status]++}
  counts[type]=c;
 }
 return validate({schema:SCHEMA,source:'omnidite-os-local',workspace_id:workspace,captured_at:now.toISOString(),counts},workspace,now.getTime())
}
