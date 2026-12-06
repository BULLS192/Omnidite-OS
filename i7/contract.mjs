// I7 portable monitoring export: provider observations, not uptime certification.
export const SCHEMA='omnidite.hq.infrastructure.v1';
export const PROVIDERS=['github','neon','vercel','website','render','supabase','firebase','cloudflare','other'];
export const STATES=['observed','ready','attention','archived','unavailable'];
const units={logical_size_bytes:'bytes',storage_bytes:'bytes',transfer_bytes:'bytes',compute_unit_seconds:'cu_seconds',cpu_percent:'percent',memory_bytes:'bytes',requests:'count',open_issues_and_prs:'count',branch_count:'count',repo_size_kib:'KiB',billing_usd:'USD',http_status:'code'};
export const exact=(x,k)=>x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).length===k.length&&k.every(y=>Object.hasOwn(x,y));
export const id=v=>typeof v==='string'&&/^[A-Za-z0-9_-]{1,80}$/.test(v);
export const timestamp=v=>typeof v==='string'&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString()===v;
const value=v=>typeof v==='number'&&Number.isFinite(v)&&v>=0&&v<=Number.MAX_SAFE_INTEGER;
const label=v=>typeof v==='string'&&v.length>0&&v.length<=140&&v===v.trim()&&!/[\u0000-\u001f\u007f]/.test(v);
export function observation(v,now=Date.now()){
 if(!exact(v,['target_id','provider','label','source','observed_at','state','metrics'])||!id(v.target_id)||!PROVIDERS.includes(v.provider)||!label(v.label)||!['provider_api','manual_report'].includes(v.source)||!timestamp(v.observed_at)||Date.parse(v.observed_at)>now+60000||!STATES.includes(v.state)||!Array.isArray(v.metrics)||v.metrics.length>12)throw Error('Invalid observation');
 const seen=new Set(),metrics=v.metrics.map(m=>{
  if(!exact(m,['key','unit','used','limit','period'])||!Object.hasOwn(units,m.key)||m.unit!==units[m.key]||seen.has(m.key)||!(m.used===null||value(m.used))||!(m.limit===null||value(m.limit)&&m.limit>0)||!(m.period===null||typeof m.period==='string'&&/^[0-9]{4}-[0-9]{2}(?:-[0-9]{2})?$/.test(m.period)))throw Error('Invalid measurement');
  seen.add(m.key);return {key:m.key,unit:m.unit,used:m.used,limit:m.limit,period:m.period};
 });
 if(v.state==='unavailable'&&metrics.length)throw Error('Unavailable observation must not carry metrics');
 return {target_id:v.target_id,provider:v.provider,label:v.label,source:v.source,observed_at:v.observed_at,state:v.state,metrics};
}
export function snapshot(v,now=Date.now()){
 if(!exact(v,['schema','captured_at','observations'])||v.schema!==SCHEMA||!timestamp(v.captured_at)||Date.parse(v.captured_at)>now+60000||!Array.isArray(v.observations)||v.observations.length>12)throw Error('Invalid monitoring snapshot');
 const records=v.observations.map(o=>observation(o,Date.parse(v.captured_at)));if(new Set(records.map(o=>o.target_id)).size!==records.length)throw Error('Duplicate target');
 return {schema:SCHEMA,captured_at:v.captured_at,observations:records};
}
export function alerts(o,now=Date.now()){
 const a=[];if(now-Date.parse(o.observed_at)>86400000){a.push({level:'warning',reason:'Stale observation; refresh before assessing usage'});return a}
 if(o.state==='unavailable')a.push({level:'warning',reason:'Source unavailable; not proof of service outage'});
 if(o.state==='attention'||o.state==='archived')a.push({level:'warning',reason:'Recorded provider state: '+o.state});
 for(const m of o.metrics)if(m.used!==null&&m.limit!==null){const ratio=m.used/m.limit;if(ratio>=.8)a.push({level:ratio>=.95?'critical':'warning',reason:m.key+' at '+(ratio*100).toFixed(1)+'% of reported limit'})}
 return a;
}
