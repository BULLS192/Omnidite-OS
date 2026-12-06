import {snapshot,alerts} from './contract.mjs';
const el=(t,v)=>{const n=document.createElement(t);if(v!==undefined&&v!==null)n.textContent=String(v);return n};
const value=v=>v===null||v===undefined?'Not recorded':String(v);
const time=v=>new Date(v).toLocaleString();
export function mountMonitoring(){
 const host=document.getElementById('infrastructure');if(!host)return;
 const root=el('article');root.className='panel os-entity';root.id='osI7Monitoring';
 const heading=el('h3','Reviewed infrastructure observations'),notice=el('p','The legacy registry above is configuration metadata, not live monitoring. Import a selected HQ export for this session only. Imported files are not signed or independently verified by OS. No network requests or credentials are used.');
 const file=el('input');file.type='file';file.accept='.json,application/json';file.setAttribute('aria-label','Import HQ infrastructure observations');const clear=el('button','Clear imported observations');clear.type='button';clear.className='btn';
 const status=el('p','No snapshot imported; provider measurements unavailable.'),out=el('div');status.setAttribute('role','status');root.append(heading,notice,file,clear,status,out);host.append(root);
 let generation=0;
 const reset=()=>{generation++;file.value='';out.replaceChildren();status.textContent='No snapshot imported; provider measurements unavailable.'};clear.onclick=reset;
 file.onchange=async()=>{const g=++generation;const f=file.files?.[0];out.replaceChildren();if(!f){reset();return}
  try{if(f.size>100000)throw Error('Snapshot exceeds size limit');const raw=await f.text();if(g!==generation)return;const r=snapshot(JSON.parse(raw));
   status.textContent='Imported snapshot captured '+time(r.captured_at)+' · historical source observations only.';
   if(!r.observations.length)out.append(el('p','No accepted observations in this file.'));
   for(const o of r.observations){
    const card=el('section');card.className='os-entity';card.append(el('h4',o.label),el('p',o.provider+' · '+o.source+' · '+o.state+' · observed '+time(o.observed_at)));
    const list=el('ul');for(const m of o.metrics)list.append(el('li',m.key+': '+value(m.used)+' / '+value(m.limit)+' '+m.unit+(m.period?' · '+m.period:'')+(m.used!==null&&m.limit!==null?' · '+(100*m.used/m.limit).toFixed(1)+'%':' · limit comparison unavailable')));card.append(list);
    for(const a of alerts(o))card.append(el('p',a.level.toUpperCase()+': '+a.reason));out.append(card)
   }
   out.append(el('p','Missing targets and latest failed attempts may be omitted. No uptime, current availability or completeness is inferred.'));
  }catch(e){if(g!==generation)return;status.textContent='Import rejected: '+e.message;out.replaceChildren()}
 }
}
