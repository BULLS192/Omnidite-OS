// Small, dependency-free UI adapter. Legacy portfolio/roadmap is preserved unchanged.
import {STATUSES,money} from './core.mjs';
import {projectActivity} from '../i6/activity.mjs';

const MODULES=[
  {id:'crm',view:'os-crm',label:'Clients & Sales',types:['contacts','deals']},
  {id:'delivery',view:'os-delivery',label:'Work & Tasks',types:['projects','tasks']},
  {id:'finance',view:'os-finance',label:'Finance',types:['invoices','expenses']},
  {id:'settings',view:'os-settings',label:'OS Settings',types:[]}
];
const TYPES={
  contacts:{label:'Contacts',fields:[['name','Contact name','text',true],['company','Company','text'],['email','Email','email'],['status','Status','status'],['notes','Notes','textarea']]},
  deals:{label:'Opportunities',fields:[['title','Opportunity','text',true],['contactId','Related contact','ref:contacts'],['amount','Value','money'],['status','Stage','status'],['notes','Notes','textarea']]},
  projects:{label:'Projects',fields:[['name','Project name','text',true],['priority','Priority','priority'],['status','Status','status'],['progress','Progress %','number'],['outcome','Outcome','textarea'],['notes','Notes','textarea']]},
  tasks:{label:'Tasks',fields:[['title','Task','text',true],['projectId','Related project','ref:projects'],['dueDate','Due date','date'],['priority','Priority','priority'],['status','Status','status'],['notes','Notes','textarea']]},
  invoices:{label:'Invoices',fields:[['number','Invoice reference','text',true],['contactId','Client','ref:contacts'],['amount','Amount','money'],['dueDate','Due date','date'],['status','Status','status'],['notes','Notes','textarea']]},
  expenses:{label:'Expenses',fields:[['title','Expense','text',true],['category','Category','text'],['amount','Amount','money'],['status','Status','status'],['notes','Notes','textarea']]}
};
const COLUMN={
  contacts:['name','company','email','status'],
  deals:['title','contactId','amountCents','status'],
  projects:['name','priority','status','progress'],
  tasks:['title','projectId','dueDate','status'],
  invoices:['number','contactId','amountCents','status'],
  expenses:['title','category','amountCents','status']
};
const LABEL={name:'Name',title:'Title',company:'Company',email:'Email',status:'Status',
  contactId:'Client',projectId:'Project',amountCents:'Amount',priority:'Priority',
  progress:'Progress',dueDate:'Due',number:'Reference',category:'Category'};
const escape=(value)=>String(value??'').replace(/[&<>"']/g,char=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const attr=escape;
const currentFormat=(os,value)=>new Intl.NumberFormat(undefined,{style:'currency',currency:os.profile.currency||'USD'}).format((value||0)/100);
function renderField(os,type,field,record) {
  const [key,label,kind,required,choices]=field;
  const raw=kind==='money'?(record?money(record.amountCents):'0.00'):(record?.[key]??'');
  const options=kind==='select'?choices:kind==='status'?STATUSES[type]:
    kind==='priority'?['P0','P1','P2','P3']:null;
  if(options) return '<label>'+escape(label)+'<select name="'+attr(key)+'" class="input">'+options.map(x=>'<option value="'+attr(x)+'"'+(x===(raw||(kind==='priority'?'P2':options[0]))?' selected':'')+'>'+escape(x)+'</option>').join('')+'</select></label>';
  if(kind.startsWith('ref:')) {
    const target=kind.slice(4);
    return '<label>'+escape(label)+'<select name="'+attr(key)+'" class="input"><option value="">Unlinked</option>'+
      os.list(target).map(row=>'<option value="'+attr(row.id)+'"'+(raw===row.id?' selected':'')+'>'+escape(row.name||row.title||row.number)+'</option>').join('')+'</select></label>';
  }
  if(kind==='textarea')return '<label>'+escape(label)+'<textarea class="input" name="'+attr(key)+'" rows="3">'+escape(raw)+'</textarea></label>';
  const inputType=kind==='money'?'number':kind;
  const min=kind==='money'||key==='progress'?' min="0"':'';
  const max=key==='progress'?' max="100"':'';
  const step=kind==='money'?' step="0.01"':(kind==='number'?' step="1"':'');
  return '<label>'+escape(label)+'<input class="input" name="'+attr(key)+'" type="'+attr(inputType)+'" value="'+attr(raw)+'"'+min+max+step+(required?' required':'')+' /></label>';
}
function createCard(os,type) {
  const config=TYPES[type],rows=os.list(type).sort((a,b)=>b.updatedAt.localeCompare(a.updatedAt));
  const header=COLUMN[type].map(k=>'<th>'+escape(LABEL[k]||k)+'</th>').join('');
  const cell=(item,k)=>{
    let text=item[k]??'';
    if(k==='amountCents')text=currentFormat(os,text);
    else if(k==='contactId')text=os.find('contacts',text)?.name||'—';
    else if(k==='projectId')text=os.find('projects',text)?.name||'—';
    else if(k==='progress')text=String(text)+'%';
    return '<td>'+escape(text||'—')+'</td>';
  };
  const body=rows.map(item=>
    '<tr>'+COLUMN[type].map(k=>cell(item,k)).join('')+
    '<td class="os-actions"><button data-os-action="edit" data-os-type="'+type+'" data-os-id="'+attr(item.id)+'">Edit</button>'+
    (type==='deals'&&item.status==='Won'?'<button data-os-action="convert" data-os-id="'+attr(item.id)+'">Make project</button>':'')+
    '<button class="os-delete" data-os-action="delete" data-os-type="'+type+'" data-os-id="'+attr(item.id)+'">Delete</button></td></tr>'
  ).join('');
  return '<article class="panel os-entity"><div class="panel-head"><div><div class="eyebrow">OS CORE / '+escape(type.toUpperCase())+
    '</div><h3>'+escape(config.label)+' <span class="os-count">'+rows.length+'</span></h3></div>'+
    '<button class="btn primary" data-os-action="add" data-os-type="'+type+'">+ Add</button></div>'+
    (rows.length?'<div class="table-wrap"><table class="os-table"><thead><tr>'+header+'<th>Actions</th></tr></thead><tbody>'+body+'</tbody></table></div>':
    '<div class="os-empty">No '+escape(config.label.toLowerCase())+' yet. Add your first record to this workspace.</div>')+'</article>';
}
const summaryCards=(os)=>{
  const data=os.summary();
  const items=[['Contacts',data.counts.contacts],['Open opportunities',os.list('deals').filter(x=>!['Won','Lost'].includes(x.status)).length],['Projects',data.counts.projects],['Open tasks',data.counts.tasks-data.completedTasks]];
  return '<div class="os-kpis">'+items.map(([title,value])=>'<div class="os-kpi"><small>'+escape(title)+'</small><strong>'+escape(value)+'</strong></div>').join('')+'</div>';
};
const businessActivity=(os)=>{
  if(os.profile.id!=='omnidite')return '';
  try{
    const report=projectActivity(os),sections=Object.entries(report.counts).map(([kind,counts])=>'<h4>'+escape(kind)+'</h4><div class="os-kpis">'+Object.entries(counts).map(([state,n])=>'<div class="os-kpi"><small>'+escape(state)+'</small><strong>'+escape(n)+'</strong></div>').join('')+'</div>').join('');
    return '<article class="panel os-entity"><h3>Workspace business activity</h3><p>Local records only. Profile display currency is not per-record currency evidence. No monetary values or client details are transferred. Status counts are not independently verified approvals or transactions.</p>'+sections+'<button type="button" class="btn" data-os-action="export-business-activity">Export activity counts for HQ review</button></article>';
  }catch(e){return '<article class="panel os-entity"><h3>Business activity unavailable</h3><p>'+escape(e.message)+'</p></article>'}
};
const dialog=(os,type,id)=>{
  const data=id?os.find(type,id):null;
  if(id&&!data)throw new Error('Record not found.');
  const element=document.getElementById('oskit-dialog');
  element.innerHTML='<form method="dialog" id="oskit-form" class="modal"><div class="panel-head"><div><div class="eyebrow">OS CORE · '+escape(os.activeWorkspace().name)+'</div><h3>'+escape(id?'Edit ':'Add ')+escape(TYPES[type].label)+'</h3></div>'+
    '<button type="button" class="close" data-os-action="close" aria-label="Close">×</button></div>'+
    '<div class="os-form-grid">'+TYPES[type].fields.map(f=>renderField(os,type,f,data)).join('')+'</div>'+
    '<div class="modal-actions"><button type="button" class="btn" data-os-action="close">Cancel</button>'+
    '<button type="submit" class="btn primary">Save</button></div></form>';
  element.querySelector('form').addEventListener('submit',(event)=>{
    event.preventDefault();
    if(!event.target.reportValidity())return;
    try {
      const payload=Object.fromEntries(new FormData(event.target).entries());
      os.upsert(type,payload,id);
      element.close();render(os);
    } catch(e){window.alert(e.message);}
  });
  element.querySelectorAll('[data-os-action="close"]').forEach(button =>
    button.addEventListener('click', () => element.close())
  );
  element.showModal();
};
let titles={};
function renderSettings(os) {
  const ws=os.workspaces(),active=os.activeWorkspace();
  return '<div class="os-two"><article class="panel os-entity"><div class="eyebrow">WHITE-LABEL CONTROL</div><h3>Workspaces</h3>'+
    '<p class="os-description">Records are separated by workspace in this browser. This is not an access-control system.</p>'+
    '<label class="os-label">Active workspace<select class="input" id="oskit-workspace-select">'+ws.map(w=>'<option value="'+attr(w.id)+'"'+(w.id===active.id?' selected':'')+'>'+escape(w.name)+'</option>').join('')+'</select></label>'+
    '<button class="btn" data-os-action="workspace">+ Workspace</button></article>'+
    '<article class="panel os-entity"><div class="eyebrow">DATA PORTABILITY</div><h3>Backups & imports</h3>'+
    '<p class="os-description">Export the OS Core records as JSON. Legacy portfolio is backed up separately in the existing header.</p>'+
    '<div class="os-button-row"><button class="btn primary" data-os-action="export">Export OS Core JSON</button>'+
    '<button class="btn" data-os-action="import">Import OS Core JSON</button>'+
    '<input id="oskit-import-input" type="file" accept=".json,application/json" hidden></div>'+
    '<hr class="os-rule"><p class="os-description">Optional: copy legacy Omnidite portfolio projects into this new core (does not delete or synchronize the old portfolio).</p>'+
    '<button class="btn" data-os-action="legacy">Copy legacy portfolio projects</button></article></div>'+
    '<article class="panel os-security"><strong>Local prototype only</strong><p>No authentication, secure multi-user backend, or cross-device sync is active. Avoid sensitive business records. A production deployment needs server-side access control and audited backups.</p></article>';
}
function render(os) {
  const place=document.getElementById('oskit-shell');
  if(!place)return;
  const summary=os.summary();
  const select=document.getElementById('oskit-global-workspace');
  if(select)select.innerHTML=os.workspaces().map(w=>'<option value="'+attr(w.id)+'"'+(w.id===summary.workspace.id?' selected':'')+'>'+escape(w.name)+'</option>').join('');
  for(const module of MODULES.filter(m=>os.profile.modules.includes(m.id))) {
    const region=document.getElementById(module.view);
    if(!region)continue;
    region.innerHTML=
      '<div class="os-section-title"><span class="eyebrow">INDEPENDENT OMNIDITE OS CORE · '+escape(summary.workspace.name.toUpperCase())+'</span>'+
      '<h2>'+escape(module.label)+'</h2>'+
      '<p>Standalone records under this brand and workspace. No Gauzy connection.</p></div>'+
      (module.id==='crm'?summaryCards(os):'')+
      (['crm','finance'].includes(module.id)?businessActivity(os):'')+
      (module.types.length?'<div class="os-entity-grid">'+module.types.map(t=>createCard(os,t)).join('')+'</div>':renderSettings(os));
  }
}
function download(text,filename){
  const blob=new Blob([text],{type:'application/json'});
  const url=URL.createObjectURL(blob);
  const a=document.createElement('a');
  a.href=url;a.download=filename;document.body.append(a);a.click();a.remove();
  setTimeout(()=>URL.revokeObjectURL(url),1000);
}
function legacyProjects(){
  let stored;
  try{stored=JSON.parse(localStorage.getItem('omnidite-os-v01')||'null');}catch{stored=null;}
  return Array.isArray(stored?.projects)?stored.projects:(window.OMNIDITE_SEED?.projects||[]);
}
export function mountOS(os) {
  // Optional custom modules: vehicle jobs, equipment, assets, service tickets...
  // Their schema and presentation derive from the profile, not a fork of the kernel.
  for(const extension of os.profile.extensions||[]) {
    const section=MODULES.find(x=>x.id===extension.module);
    if(!section)continue;
    section.types.push(extension.id);
    TYPES[extension.id]={
      label:extension.label,
      fields:extension.fields.map(f=>[f.key,f.label,f.kind,!!f.required,f.options||[]])
    };
    COLUMN[extension.id]=extension.listColumns||extension.fields.slice(0,4).map(f=>f.key);
    for(const f of extension.fields)LABEL[f.key]=f.label;
  }
  const main=document.querySelector('.shell main');
  const sidebar=document.querySelector('.sidebar nav');
  if(!main||!sidebar)throw new Error('Omnidite legacy shell not found.');
  const wrapper=document.createElement('div');
  wrapper.id='oskit-shell';
  main.append(wrapper);
  for(const module of MODULES.filter(m=>os.profile.modules.includes(m.id))) {
    const nav=document.createElement('button');
    nav.className='nav oskit-nav';nav.dataset.view=module.view;nav.textContent=module.label;
    sidebar.append(nav);
    const section=document.createElement('section');
    section.className='view';section.id=module.view;wrapper.append(section);
    titles[module.view]=module.label;
  }
  const dlg=document.createElement('dialog');dlg.id='oskit-dialog';document.body.append(dlg);
  const globalSelector=document.createElement('label');
  globalSelector.className='os-global-select';
  globalSelector.innerHTML='<span>Workspace</span><select class="input" id="oskit-global-workspace" aria-label="OS Core workspace"></select>';
  document.querySelector('.topbar .actions')?.prepend(globalSelector);
  const mobile=document.createElement('div');mobile.className='os-mobile-tabs';
  mobile.innerHTML='<button type="button" data-mobile-view="overview">Overview</button><button type="button" data-mobile-view="portfolio">Portfolio</button>'+
    MODULES.filter(m=>os.profile.modules.includes(m.id)).map(m=>'<button type="button" data-mobile-view="'+attr(m.view)+'">'+escape(m.label)+'</button>').join('');
  main.insertBefore(mobile,main.querySelector('.topbar')?.nextSibling||main.firstChild);
  const setTitle=(view)=>{ if(titles[view])document.getElementById('title').textContent=titles[view]; };
  sidebar.addEventListener('click',(event)=>{
    const view=event.target.closest('[data-view]')?.dataset.view;
    if(view&&titles[view]) {setTitle(view);render(os);}
  });
  mobile.addEventListener('click',(event)=>{
    const view=event.target.closest('[data-mobile-view]')?.dataset.mobileView;
    if(!view)return;
    if(typeof window.navigate==='function')window.navigate(view);
    else {
      document.querySelectorAll('.view').forEach(el=>el.classList.toggle('active',el.id===view));
      document.querySelectorAll('.nav').forEach(el=>el.classList.toggle('active',el.dataset.view===view));
    }
    document.getElementById('title').textContent=titles[view]||({overview:'Overview',portfolio:'Portfolio Registry'}[view]||view);
    render(os);
  });
  globalSelector.addEventListener('change',event=>{try{os.selectWorkspace(event.target.value);render(os);}catch(err){alert(err.message);}});
  wrapper.addEventListener('change',event=>{
    if(event.target.id==='oskit-workspace-select'){
      try{os.selectWorkspace(event.target.value);render(os);}catch(e){alert(e.message);}
    }
  });
  wrapper.addEventListener('click',async event=>{
    const button=event.target.closest('[data-os-action]');
    if(!button)return;
    const action=button.dataset.osAction,type=button.dataset.osType,id=button.dataset.osId;
    try{
      if(action==='add'||action==='edit')dialog(os,type,id||null);
      if(action==='close')dlg.close();
      if(action==='delete'&&confirm('Delete this record? This cannot be undone.')){os.remove(type,id);render(os);}
      if(action==='convert'){const p=os.projectFromWonDeal(id);render(os);alert('Project created or already linked: '+p.name);}
      if(action==='workspace') {
        const name=prompt('New workspace name');if(name!==null){os.addWorkspace(name);render(os);}
      }
      if(action==='export-business-activity'){if(confirm('Export only selected workspace status counts for manual review in HQ? No contacts, amounts or notes are included.')){const report=projectActivity(os);download(JSON.stringify(report,null,2),'omnidite-business-activity-'+report.workspace_id+'.json')}}
      if(action==='export')download(os.exportBackup(),os.profile.id+'-oscore-backup-'+new Date().toISOString().slice(0,10)+'.json');
      if(action==='import')document.getElementById('oskit-import-input').click();
      if(action==='legacy') {
        if(confirm('Copy the legacy Omnidite portfolio projects into the selected workspace? Existing portfolio data remains unchanged.')){
          const n=os.importLegacyProjects(legacyProjects());render(os);alert('Copied '+n+' new projects. Legacy portfolio is still independent.');
        }
      }
    }catch(error){alert(error.message);}
  });
  wrapper.addEventListener('change',async event=>{
    if(event.target.id!=='oskit-import-input')return;
    const file=event.target.files?.[0];event.target.value='';
    if(!file)return;
    try{
      const data=await file.text();
      if(confirm('Replace all OS Core records for this profile with this backup?')){
        os.importBackup(data);render(os);alert('OS Core backup restored.');
      }
    }catch(error){alert('Import failed: '+error.message);}
  });
  render(os);
}


// OS-01 foundation. Only explicit synthetic data; no backup access, storage or network.
export const foundationBoards=Object.freeze([
 {id:'delivery-demo',folder:'Operations',name:'Delivery board',groups:[{name:'Planned',items:[['Draft scope','Unassigned','Not started','—'],['Confirm milestones','Unassigned','Working on it','—']]},{name:'In progress',items:[['Review prototype','Unassigned','Working on it','—']]}]},
 {id:'sales-demo',folder:'Commercial',name:'Pipeline board',groups:[{name:'New opportunities',items:[['Example prospect','Unassigned','Not started','—']]}]}
]);
export function foundationRows(board,query=''){
 const q=String(query).trim().toLowerCase();
 return board.groups.map(g=>({name:g.name,items:g.items.filter(row=>!q||row.some(cell=>cell.toLowerCase().includes(q)))})).filter(g=>g.items.length);
}

export function makeBoardDemo(){
 const seed=[
 ['Portfolio execution','Strategy & Delivery',[['Current sprint',[['Define acceptance criteria','Project lead','Working on it','High','2026-12-10'],['Review roadmap dependencies','Operations','Stuck','High','2026-12-12'],['Prepare weekly review','Project lead','Done','Medium','2026-12-09'],['Validate release evidence','Engineering','Working on it','High','2026-12-14']]],['Upcoming',[['Plan next sprint','Operations','Not started','Medium','2026-12-18'],['Review resource allocation','Project lead','Not started','Medium','2026-12-20'],['Update project documentation','Engineering','Not started','Low','2026-12-22']]]]],
 ['Product development','Strategy & Delivery',[['Discovery',[['Review user feedback','Product','Working on it','High','2026-12-11'],['Draft feature specification','Product','Not started','Medium','2026-12-16']]],['Engineering',[['Build test fixture','Engineering','Done','Medium','2026-12-09']]]]],
 ['Sales pipeline','Commercial',[['Qualified opportunities',[['Example opportunity A','Sales','Working on it','High','2026-12-14'],['Example opportunity B','Sales','Not started','Medium','2026-12-21']]]]],
 ['Internal operations','Operations',[['This month',[['Review operating checklist','Operations','Working on it','Medium','2026-12-15'],['Prepare monthly summary','Operations','Not started','Low','2026-12-30']]]]]
 ];
 let n=0;return seed.map(([name,folder,groups],i)=>({id:'demo-board-'+i,name,folder,groups:groups.map(([name,items],j)=>({id:'g'+i+'-'+j,name,items:items.map(([name,owner,status,priority,due])=>({id:'item-'+(++n),name,owner,status,priority,due,updates:[],subitems:[]}))}))}));
}
export function filterDemoItems(board,query='',status='All statuses'){
 const q=String(query).trim().toLowerCase();
 return board.groups.map(g=>({...g,items:g.items.filter(i=>(status==='All statuses'||i.status===status)&&(!q||[i.name,i.owner,i.status,i.priority,i.due].some(v=>v.toLowerCase().includes(q))))}));
}

export const PILOT_KEY='omnidite-os-v1-pilot-03';
export const COLUMN_TYPES=['text','number','date','checkbox','status','person','link'];
export function normalizePilot(boards){
 const folders=[...new Set(boards.map(b=>b.folder))].map((name,i)=>({id:'folder-'+i,name,workspaceId:'workspace-demo',parentId:null}));
 for(const b of boards){b.folderId=folders.find(f=>f.name===b.folder).id;b.workspaceId='workspace-demo';b.columns=[];for(const g of b.groups)for(const i of g.items){i.values={};i.start='';i.attachments=[];}}
 return {version:1,workspaces:[{id:'workspace-demo',name:'Omnidite · Pilot'}],folders,boards};
}
export function validatePilot(s){
 const fail=()=>{throw new Error('Invalid pilot graph; existing storage retained');};
 if(!s||s.version!==1||!Array.isArray(s.workspaces)||!Array.isArray(s.folders)||!Array.isArray(s.boards)||!s.workspaces.length||!s.boards.length)fail();
 const map=rows=>{const m=new Map();for(const r of rows){if(!r||typeof r.id!=='string'||!r.id||typeof r.name!=='string'||!r.name.trim()||m.has(r.id))fail();m.set(r.id,r);}return m;};
 const w=map(s.workspaces),f=map(s.folders);map(s.boards);
 for(const r of f.values()){if(!w.has(r.workspaceId))fail();let seen=new Set([r.id]),p=r.parentId;while(p!=null){const node=f.get(p);if(!node||node.workspaceId!==r.workspaceId||seen.has(p))fail();seen.add(p);p=node.parentId;}}
 for(const b of s.boards){
  if(!w.has(b.workspaceId)||(b.folderId!=null&&f.get(b.folderId)?.workspaceId!==b.workspaceId)||!Array.isArray(b.groups)||!b.groups.length||!Array.isArray(b.columns))fail();
  const columns=map(b.columns);for(const col of columns.values()){if(!COLUMN_TYPES.includes(col.kind))fail();}
  map(b.groups);const items=map(b.groups.flatMap(g=>{if(!Array.isArray(g.items))fail();return g.items;}));
  for(const i of items.values()){
   if(!['Not started','Working on it','Stuck','Done'].includes(i.status)||!['High','Medium','Low'].includes(i.priority)||![i.owner,i.due,i.start].every(v=>typeof v==='string')||!Array.isArray(i.updates)||!Array.isArray(i.subitems)||!Array.isArray(i.attachments)||!i.values||Array.isArray(i.values)||typeof i.values!=='object')fail();
   for(const [k,v] of Object.entries(i.values)){if(!columns.has(k)||!validPilotValue(columns.get(k).kind,v))fail();}
   for(const u of i.updates)if(typeof u!=='string')fail();
   for(const sub of i.subitems)if(typeof sub.name!=='string'||typeof sub.done!=='boolean')fail();
   for(const a of i.attachments)if(typeof a.name!=='string'||!Number.isSafeInteger(a.bytes)||a.bytes<0)fail();
  }
 }
 return s;
}
export function validPilotValue(kind,v){
 if(v===null)return true;
 if(kind==='number')return typeof v==='number'&&Number.isFinite(v);
 if(kind==='checkbox')return typeof v==='boolean';
 if(typeof v!=='string'||v.length>4000)return false;
 if(kind==='date')return v===''||/^\d{4}-\d{2}-\d{2}$/.test(v)&&!Number.isNaN(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
 if(kind==='status')return ['','Not started','Working on it','Stuck','Done'].includes(v);
 if(kind==='link')return v===''||/^https?:\/\/[^\s]+$/i.test(v);
 return true;
}
export function createPilotStore(storage){
 let previous=storage.getItem(PILOT_KEY);
 const state=previous===null?normalizePilot(makeBoardDemo()):validatePilot(JSON.parse(previous));
 return {state,save(){
  validatePilot(state);
  const next=JSON.stringify(state);
  if(next===previous)return;
  if(storage.getItem(PILOT_KEY)!==previous)throw Error('Another tab changed this pilot. Reload before saving.');
  storage.setItem(PILOT_KEY,next);previous=next;
 }};
}
export const APPEARANCE_KEY='omnidite-os-appearance-v1';
export function normalizeTheme(v){return ['light','dark','system'].includes(v)?v:'system';}
export function mountAppearance(main,make,button){
 let preference='system';try{preference=normalizeTheme(localStorage.getItem(APPEARANCE_KEY));}catch{}
 const media=matchMedia('(prefers-color-scheme: dark)');
 const holder=make('div','os-v1-account-controls');
 const theme=make('select','os-v1-theme-select');theme.setAttribute('aria-label','Appearance theme');
 for(const [v,label] of [['system','System theme'],['light','Light mode'],['dark','Dark mode']]){const o=make('option','',label);o.value=v;theme.append(o);}
 const profile=button('Profile','os-v1-account-avatar',()=>onProfile?.());profile.setAttribute('aria-label','Open my profile');profile.hidden=true;
 // V2-A density is a device-local presentation preference, not a shared board setting.
 const density=make('select','os-v2-density-select');density.setAttribute('aria-label','Interface density');density.title='Board density (this browser)';
 for(const [v,label] of [['compact','Compact'],['standard','Standard'],['comfortable','Comfortable']]){const o=make('option','',label);o.value=v;density.append(o);}
 function applyDensity(value){const normalized=['compact','standard','comfortable'].includes(value)?value:'standard';density.value=normalized;document.documentElement.dataset.osDensity=normalized;try{localStorage.setItem('omnidite.os.v2.density',normalized);}catch{}}
 let savedDensity='standard';try{savedDensity=localStorage.getItem('omnidite.os.v2.density');}catch{}
 applyDensity(savedDensity);density.addEventListener('change',()=>applyDensity(density.value));
 holder.append(theme,density,profile);main.querySelector('.topbar')?.append(holder);
 let onTheme=null,onProfile=null;
 function apply(value){preference=normalizeTheme(value);theme.value=preference;document.documentElement.dataset.osTheme=preference==='system'?(media.matches?'dark':'light'):preference;document.documentElement.style.colorScheme=document.documentElement.dataset.osTheme;try{localStorage.setItem(APPEARANCE_KEY,preference);}catch{}}
 theme.addEventListener('change',()=>{apply(theme.value);onTheme?.(preference);});
 media.addEventListener?.('change',()=>{if(preference==='system')apply('system');});
 apply(preference);
 return {get value(){return preference;},apply,setCallbacks({theme,profile}={}){onTheme=theme||null;onProfile=profile||null;},setProfile(data){profile.replaceChildren();profile.hidden=!data;if(!data)return;profile.append(makeProfileAvatar(data,make));profile.title=data.display_name;},setBusy(busy){theme.disabled=busy;profile.disabled=busy;}};
}
function makeProfileAvatar(data,make){
 const avatar=make('span','os-v1-avatar');
 const photo=data?.avatar_jpeg;
 if(typeof photo==='string'&&photo.length<=21848&&/^[A-Za-z0-9+/]+={0,2}$/.test(photo)){
  const img=make('img');img.src='data:image/jpeg;base64,'+photo;img.alt='Profile photo';avatar.append(img);
 }else{avatar.textContent=String(data?.display_name||'User').trim().split(/\s+/).slice(0,2).map(x=>x[0]?.toUpperCase()).join('')||'U';}
 return avatar;
}
async function compressProfilePhoto(file){
 if(!file||!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>5*1024*1024)throw Error('Choose a JPEG, PNG or WebP image under 5 MB.');
 const bitmap=await createImageBitmap(file);
 try{
  if(!bitmap.width||!bitmap.height||bitmap.width*bitmap.height>25000000)throw Error('Image dimensions exceed the profile limit.');
  const canvas=document.createElement('canvas');canvas.width=128;canvas.height=128;
  const ctx=canvas.getContext('2d',{alpha:false});const side=Math.min(bitmap.width,bitmap.height);ctx.fillStyle='#ffffff';ctx.fillRect(0,0,128,128);ctx.drawImage(bitmap,(bitmap.width-side)/2,(bitmap.height-side)/2,side,side,0,0,128,128);
  for(const q of [.86,.72,.6,.45,.3]){const data=canvas.toDataURL('image/jpeg',q).split(',')[1];if(data&&data.length<=21844)return data;}
  throw Error('Could not fit image within the profile photo limit.');
 }finally{bitmap.close();}
}

// OS-04 local archive reader. Never sends file content to the board API or storage.
// Only the exact structured backup layout is recognized. No archive extraction,
// HTML injection, implicit upload, localStorage persistence or execution of source settings.
export function classifyArchiveFiles(files){
 const found=new Map();
 for(const file of files){
  const path=file.webkitRelativePath||'';
  const m=/^(.*(?:^|\/)(active_boards|archived_boards)\/([0-9]+))\/(metadata|items|updates|complete)\.json$/.exec(path);
  if(!m)continue;
  const [,folder,kind,id,key]=m;
  if(!found.has(folder))found.set(folder,{folder,kind,id,files:{}});
  const row=found.get(folder);
  if(row.files[key])row.duplicate=true;
  row.files[key]=file;
 }
 return [...found.values()].sort((a,b)=>a.folder.localeCompare(b.folder));
}
async function readArchiveJson(file,max){
 if(!file||file.size>max)throw Error('Missing or oversized JSON file');
 return JSON.parse(await file.text());
}
export async function readArchiveBoardInfo(entry){
 if(entry.duplicate)throw Error('Duplicate file path');
 const [metadata,complete]=await Promise.all([readArchiveJson(entry.files.metadata,4*1024*1024),readArchiveJson(entry.files.complete,64*1024)]);
 if(String(metadata?.id)!==entry.id||String(complete?.id)!==entry.id||typeof metadata.name!=='string'||!Array.isArray(metadata.columns)||!Array.isArray(metadata.groups)||!Number.isSafeInteger(complete.items)||complete.items<0||!Number.isSafeInteger(complete.updates)||complete.updates<0)throw Error('Board metadata or marker invalid');
 if(!entry.files.items||!entry.files.updates)throw Error('Incomplete board files');
 return {...entry,metadata,complete};
}
export async function readArchiveBoardRows(entry){
 const [items,updates]=await Promise.all([readArchiveJson(entry.files.items,32*1024*1024),readArchiveJson(entry.files.updates,16*1024*1024)]);
 if(!Array.isArray(items)||!Array.isArray(updates)||items.length!==entry.complete.items||updates.length!==entry.complete.updates)throw Error('Completion marker count mismatch');
 const ids=new Set(),groupIds=new Set(entry.metadata.groups.map(g=>String(g.id)));
 for(const item of items){
  if(item?.id==null||typeof item.name!=='string'||ids.has(String(item.id))||!Array.isArray(item.column_values))throw Error('Malformed or duplicate item');
  ids.add(String(item.id));
 }
 const exceptions={unknown_group:0,missing_parent:0,missing_update_item:0};
 for(const item of items){
  if(!groupIds.has(String(item.group?.id)))exceptions.unknown_group++;
  if(item.parent_item?.id!=null&&!ids.has(String(item.parent_item.id)))exceptions.missing_parent++;
 }
 for(const update of updates)if(update.item_id!=null&&!ids.has(String(update.item_id)))exceptions.missing_update_item++;
 return {items,updates,exceptions};
}

export function buildArchiveReference(entry,loaded){
 const meta=entry.metadata,source=String(entry.id);
 if(!/^[0-9]{1,40}$/.test(source)||!Array.isArray(meta.groups)||!Array.isArray(meta.columns)||!Array.isArray(loaded.items))throw Error('Invalid archive snapshot');
 const clean=(value,max)=>{const s=String(value??'').trim();if(!s||s.length>max||s.includes('\u0000'))throw Error('A source name or identifier exceeds the restore limit');return s;};
 if(meta.groups.length<1||meta.groups.length>60||meta.columns.length>60||loaded.items.length>200)throw Error('This reference copy supports up to 60 groups, 60 columns and 200 items. The original archive remains readable.');
 const groups=meta.groups.map(g=>({id:clean(g.id,100),name:clean(g.title||g.id,180)})),columns=meta.columns.map(z=>({id:clean(z.id,100),name:clean(z.title||z.id,180)}));
 const gset=new Set(groups.map(g=>g.id)),cset=new Set(columns.map(z=>z.id));
 if(gset.size!==groups.length||cset.size!==columns.length)throw Error('Duplicate source group or column IDs');
 const byId=new Map(),ordered=[],visiting=new Set(),visited=new Set();let count=0;
 for(const row of loaded.items){const id=clean(row.id,100);if(byId.has(id))throw Error('Duplicate source item ID');byId.set(id,row);}
 function visit(id){
  if(visited.has(id))return;if(visiting.has(id))throw Error('Source hierarchy contains a cycle');
  const row=byId.get(id);if(!row)throw Error('Source parent item is missing');visiting.add(id);
  const group=clean(row.group?.id,100),parent=row.parent_item?.id==null?null:clean(row.parent_item.id,100);
  if(!gset.has(group))throw Error('Source group missing');
  if(parent!==null){visit(parent);if(String(byId.get(parent).group?.id)!==group)throw Error('Source parent belongs to another group');}
  const cells=Object.create(null);
  for(const cell of row.column_values){const key=clean(cell.id,100);if(!cset.has(key)||Object.hasOwn(cells,key))throw Error('Unmapped or duplicate source cell');const val=cell.text??cell.value??'';const text=typeof val==='string'?val:JSON.stringify(val);if(typeof text!=='string'||text.length>4000||text.includes('\u0000'))throw Error('Source cell exceeds the reference-copy limit');cells[key]=text;if(++count>2000)throw Error('Source snapshot exceeds 2,000 reference cells');}
  ordered.push({id,name:clean(row.name,180),group,parent,cells});visiting.delete(id);visited.add(id);
 }
 for(const id of byId.keys())visit(id);
 const payload={confirmation:'private_reference_copy',source_board_id:source,name:clean(meta.name,160),groups,columns,items:ordered};
 if(new TextEncoder().encode(JSON.stringify(payload)).length>220000)throw Error('Selected reference copy exceeds the 220 KB client payload limit');
 return {payload,summary:{groups:groups.length,columns:columns.length,items:ordered.length,cells:count,updates_excluded:loaded.updates.length,views_excluded:Array.isArray(meta.views)?meta.views.length:0}};
}

export function mountLocalArchive(view,make,button,cloud=()=>null){
 view.append(make('div','os-v1-kicker','ARCHIVE / LOCAL ONLY'),make('h2','','Archive vault'),make('p','os-v1-note','Open the consolidated Monday.com backup folder to browse captured board structures and historical records locally. No files are uploaded or imported into the database. The archive remains read-only. An owner may explicitly create a bounded private reference copy of a selected board.'));
 const picker=make('input','input');picker.type='file';picker.multiple=true;picker.setAttribute('webkitdirectory','');picker.setAttribute('aria-label','Select local Monday backup folder');const notice=make('p','os-v1-note');notice.setAttribute('role','status');
 const panel=make('div','os-v1-local-archive');let generation=0,rows=[],selected=null,loaded=null,query='',state='all',page=0,itemQuery='',itemPage=0,audit=null,scanRejected=0,auditing=false;
 const clear=()=>{generation++;audit=null;scanRejected=0;auditing=false;rows=[];selected=null;loaded=null;query='';state='all';page=0;itemQuery='';itemPage=0;picker.value='';panel.replaceChildren();notice.textContent='Local archive cleared from this page.';};
 view.append(picker,button('Clear local archive','os-v1-secondary',clear),notice,panel);
 function draw(){
  panel.replaceChildren();if(!rows.length)return;
  const auditPanel=make('section','os-v1-settings-panel');auditPanel.append(make('h3','','Archive validation'),make('p','os-v1-note','Validate all selected snapshots locally. Only anonymous counts are included in the downloadable summary. This does not verify attachment bytes, account completeness or restoration.'));
  const auditButton=button(auditing?'Validating…':'Validate all snapshots','os-v1-primary',async()=>{if(auditing)return;const ticket=++generation;auditing=true;audit=null;draw();const summary={format:'omnidite-os-local-archive-validation-v1',captured_snapshots:rows.length,metadata_rejected:scanRejected,unique_board_ids:new Set(rows.map(r=>r.id)).size,valid_snapshots:0,failed_snapshots:0,items:0,updates:0,active_snapshots:0,archived_snapshots:0,reference_exceptions:{unknown_group:0,missing_parent:0,missing_update_item:0},duplicate_board_ids:0,content_imported:false,attachment_integrity_verified:false,account_completeness_verified:false,restore_verified:false};summary.duplicate_board_ids=summary.captured_snapshots-summary.unique_board_ids;for(const entry of rows){if(ticket!==generation)return;try{const data=await readArchiveBoardRows(entry);if(ticket!==generation)return;summary.valid_snapshots++;summary.items+=data.items.length;summary.updates+=data.updates.length;summary[entry.kind==='active_boards'?'active_snapshots':'archived_snapshots']++;for(const k of Object.keys(summary.reference_exceptions))summary.reference_exceptions[k]+=data.exceptions[k];}catch{summary.failed_snapshots++;}notice.textContent='Validated '+(summary.valid_snapshots+summary.failed_snapshots)+' of '+rows.length+' snapshots locally.';}if(ticket!==generation)return;auditing=false;audit=summary;notice.textContent='Local validation finished. No records were uploaded.';draw();});auditButton.disabled=auditing;auditPanel.append(auditButton);
  if(audit){const p=make('p','os-v1-note',audit.valid_snapshots+' valid snapshots · '+audit.failed_snapshots+' failed · '+audit.items+' items · '+audit.updates+' updates · '+audit.duplicate_board_ids+' repeated board IDs');auditPanel.append(p,button('Download anonymous validation summary','os-v1-secondary',()=>{const blob=new Blob([JSON.stringify(audit,null,2)+'\n'],{type:'application/json'}),url=URL.createObjectURL(blob),a=document.createElement('a');a.href=url;a.download='SHARE-archive-validation-summary.json';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);}));}panel.append(auditPanel);
  const toolbar=make('div','os-v1-controls'),search=make('input','input os-v1-search');search.type='search';search.value=query;search.placeholder='Find archived board';search.setAttribute('aria-label','Search local archive boards');search.addEventListener('change',()=>{query=search.value.trim();page=0;draw();});
  const filter=make('select','os-v1-select');filter.setAttribute('aria-label','Source board state');for(const [v,n] of [['all','All captured boards'],['active_boards','Originally active'],['archived_boards','Originally archived']]){const o=make('option','',n);o.value=v;filter.append(o);}filter.value=state;filter.addEventListener('change',()=>{state=filter.value;page=0;draw();});toolbar.append(search,filter);panel.append(toolbar);
  const list=rows.filter(r=>(state==='all'||r.kind===state)&&(!query||[r.metadata.name,r.id].some(v=>String(v).toLowerCase().includes(query.toLowerCase()))));
  const result=make('div','os-v1-archive-list');result.append(make('p','os-v1-note',list.length+' matching board snapshots'));
  for(const row of list.slice(page*25,(page+1)*25)){
   const b=button(row.metadata.name,'os-v1-secondary',async()=>{if(auditing)return;const ticket=++generation;selected=row;loaded=null;itemPage=0;itemQuery='';notice.textContent='Reading selected board locally…';draw();try{const data=await readArchiveBoardRows(row);if(ticket!==generation)return;loaded=data;notice.textContent='Selected board counts match its completion marker. Not a full integrity or restore test.';draw();}catch(err){if(ticket===generation)notice.textContent=err.message;}});b.setAttribute('aria-label','Open local board '+row.metadata.name+' '+row.id);const line=make('div','os-v1-navigation-row');line.append(b,make('span','os-v1-note',row.kind==='active_boards'?'Active source':'Archived source'),make('span','os-v1-note',row.complete.items+' items'));result.append(line);
  }
  const controls=make('div','os-v1-controls');const prev=button('Previous boards','os-v1-secondary',()=>{page--;draw();}),next=button('Next boards','os-v1-secondary',()=>{page++;draw();});prev.disabled=page===0;next.disabled=(page+1)*25>=list.length;controls.append(prev,next);result.append(controls);panel.append(result);
  if(!selected||!loaded)return;
  const meta=selected.metadata,detail=make('section','os-v1-settings-panel os-v1-archive-detail');detail.append(make('h2','',meta.name),make('p','os-v1-note','Source board '+selected.id+' · '+loaded.items.length+' items · '+loaded.updates.length+' updates · '+(meta.views||[]).length+' captured view definitions'));
  const problems=Object.values(loaded.exceptions).reduce((a,b)=>a+b,0);
  detail.append(make('p','os-v1-note',problems?problems+' unresolved group, parent or update references. Raw source records retained.':'No missing group, parent or update references detected in this board.'));
  if(meta.description)detail.append(make('p','',String(meta.description).slice(0,4000)));
  const restoreBox=make('section','os-v1-settings-panel');restoreBox.append(make('h3','','Selective reference restoration'),make('p','os-v1-note','Create a separate private board in your active workspace. This copies groups, items, parent relationships and column display text only. Updates, attachments, original permissions, view settings and automations remain in the local backup. No copy is made until you explicitly confirm.'));
  restoreBox.append(button('Review reference copy','os-v1-secondary',()=>{
   restoreBox.querySelector('.os-v1-restore-preview')?.remove();
   const preview=make('div','os-v1-restore-preview'),status=make('p','os-v1-note');preview.append(status);restoreBox.append(preview);
   let plan;try{plan=buildArchiveReference(selected,loaded);}catch(err){status.textContent=err.message;return;}
   status.textContent=plan.summary.groups+' groups · '+plan.summary.columns+' text columns · '+plan.summary.items+' items · '+plan.summary.cells+' cells. Excluded: '+plan.summary.updates_excluded+' updates, '+plan.summary.views_excluded+' view definitions, files and configuration.';
   const send=button('Create private reference copy','os-v1-primary',async()=>{
    const connector=cloud();if(!connector?.canRestore()){status.textContent='Connect as workspace owner first, then return to the Archive Vault.';return;}
    if(!window.confirm('Upload only the reviewed board structure and display values to the active Omnidite workspace as a new private reference copy? The original archive is unchanged.'))return;
    send.disabled=true;status.textContent='Creating private reference copy…';
    try{const result=await connector.restoreReference(plan.payload);status.textContent=result.reused?'This exact reference copy already exists.':'Private reference copy created. Original archive unchanged.';preview.append(button('Open recovered board','os-v1-secondary',()=>connector.openBoard(result.id)));}catch(err){status.textContent=err.message;send.disabled=false;}
   });preview.append(send);
  }));detail.append(restoreBox);

  detail.append(make('h3','','Captured columns'),make('p','os-v1-note',meta.columns.map(col=>String(col.title||col.id)+' ('+String(col.type||'unknown')+')').join(' · ')));
  detail.append(make('h3','','Captured views'),make('p','os-v1-note',Array.isArray(meta.views)?meta.views.map(v=>String(v.name||v.id)+' ('+String(v.type||'unknown')+')').join(' · '):'No view definitions'));
  const searchItems=make('input','input');searchItems.type='search';searchItems.value=itemQuery;searchItems.placeholder='Search items in this snapshot';searchItems.setAttribute('aria-label','Search local archive items');searchItems.addEventListener('change',()=>{itemQuery=searchItems.value.trim();itemPage=0;draw();});detail.append(searchItems);
  const matches=loaded.items.filter(i=>!itemQuery||i.name.toLowerCase().includes(itemQuery.toLowerCase()));
  const paged=matches.slice(itemPage*100,(itemPage+1)*100),groups=new Map(meta.groups.map(g=>[String(g.id),String(g.title||g.id)]));const wrap=make('div','table-wrap'),table=make('table','os-v1-table'),head=make('thead'),tr=make('tr');for(const name of ['Item','Group','Parent',...meta.columns.slice(0,100).map(c=>String(c.title||c.id))])tr.append(make('th','',name));head.append(tr);table.append(head);const tb=make('tbody');
  for(const item of paged){const row=make('tr');const title=make('td');title.append(button(item.name,'os-v1-itemlink',()=>{detail.querySelector('.os-v1-archive-updates')?.remove();const updates=make('section','os-v1-archive-updates');updates.append(make('h3','',item.name+' · captured updates'));const matching=loaded.updates.filter(u=>String(u.item_id)===String(item.id));for(const u of matching.slice(0,100)){updates.append(make('p','os-v1-update',String(u.body||'').slice(0,10000)));for(const reply of (Array.isArray(u.replies)?u.replies:[]).slice(0,50))updates.append(make('p','os-v1-update','Reply: '+String(reply.body||'').slice(0,10000)));}if(!matching.length)updates.append(make('p','os-v1-note','No captured updates for this item.'));updates.append(make('p','os-v1-note','Update markup is displayed as plain text; attachment bytes are not opened.'));detail.append(updates);updates.scrollIntoView({block:'nearest'});}));row.append(title,make('td','',groups.get(String(item.group?.id))||'Unknown'),make('td','',item.parent_item?.id==null?'—':loaded.items.find(i=>String(i.id)===String(item.parent_item.id))?.name||'Unresolved'));
   const vals=new Map(item.column_values.map(v=>[String(v.id),v]));for(const col of meta.columns.slice(0,100)){const v=vals.get(String(col.id));row.append(make('td','',v?String(v.text??v.value??'').slice(0,4000):'—'));}tb.append(row);
  }table.append(tb);wrap.append(table);detail.append(wrap);
  const paging=make('div','os-v1-controls'),back=button('Previous items','os-v1-secondary',()=>{itemPage--;draw();}),more=button('Next items','os-v1-secondary',()=>{itemPage++;draw();});back.disabled=itemPage===0;more.disabled=(itemPage+1)*100>=matches.length;paging.append(back,make('span','os-v1-note',matches.length+' matching items'),more);detail.append(paging);panel.append(detail);
 }
 picker.addEventListener('change',async()=>{
  const ticket=++generation;audit=null;scanRejected=0;auditing=false;selected=null;loaded=null;rows=[];page=0;query='';state='all';panel.replaceChildren();const files=Array.from(picker.files||[]);notice.textContent='Scanning local board metadata…';
  if(files.length>20000){notice.textContent='Select a smaller backup folder (20,000 file limit).';return;}
  const candidates=classifyArchiveFiles(files);if(candidates.length>2000){notice.textContent='Select a smaller backup folder (2,000 board limit).';return;}
  const next=[];let failed=0,metadataBytes=0;for(const entry of candidates){
   if(ticket!==generation)return;
   metadataBytes+=(entry.files.metadata?.size||0)+(entry.files.complete?.size||0);if(metadataBytes>128*1024*1024){notice.textContent='Metadata scan exceeds 128 MiB; select a smaller folder.';return;}
   try{next.push(await readArchiveBoardInfo(entry));}catch{failed++;}
  }
  if(ticket!==generation)return;rows=next;scanRejected=failed;notice.textContent=next.length+' readable board snapshots; '+failed+' incomplete or invalid. Files remain on this device. Counts are checked when each board is opened.';draw();
 });
}

export function mountFoundation(){
 const main=document.querySelector('.shell main'),sidebar=document.querySelector('.sidebar'),nav=sidebar?.querySelector('nav');
 if(!main||!nav||document.getElementById('os-v1-board'))return;
 const make=(tag,cls,txt)=>{const e=document.createElement(tag);if(cls)e.className=cls;if(txt!==undefined)e.textContent=txt;return e;};
 const button=(text,cls,fn)=>{const b=make('button',cls,text);b.type='button';b.addEventListener('click',fn);return b;};
 const statuses=['Not started','Working on it','Stuck','Done'],priorities=['High','Medium','Low'];
 const pilot=createPilotStore(window.localStorage),state=pilot.state,boards=state.boards;let selected=boards[0],query='',status='All statuses',mode='Table',sort='Group order',current=null;const uid=()=>crypto.randomUUID();
 const closed=new Set();let calendarMonth=new Date().toISOString().slice(0,7);let dragItem=null;
 document.body.classList.add('os-v1');
 const toggle=button('☰','btn os-v1-toggle',()=>{const c=document.body.classList.toggle('os-v1-collapsed');toggle.setAttribute('aria-expanded',String(!c));});
 toggle.setAttribute('aria-label','Toggle workspace navigation');toggle.setAttribute('aria-controls','os-v1-sidebar');sidebar.id='os-v1-sidebar';
 if(window.matchMedia('(max-width:700px)').matches)document.body.classList.add('os-v1-collapsed');
 toggle.setAttribute('aria-expanded',String(!document.body.classList.contains('os-v1-collapsed')));
 main.querySelector('.topbar')?.prepend(toggle);
 // V2-A: browser-local desktop navigation width. No organization data is stored.
 const separator=make('div','os-v2-sidebar-resize');separator.tabIndex=0;separator.setAttribute('role','separator');separator.setAttribute('aria-label','Resize workspace navigation');separator.setAttribute('aria-orientation','vertical');separator.setAttribute('aria-controls','os-v1-sidebar');separator.setAttribute('aria-valuemin','220');separator.setAttribute('aria-valuemax','420');sidebar.append(separator);
 let sidebarWidth=270,resizeStart=null;
 function applySidebarWidth(value,persist=false){sidebarWidth=Math.min(420,Math.max(220,Math.round(Number(value)||270)));document.documentElement.style.setProperty('--os-v2-sidebar-width',sidebarWidth+'px');separator.setAttribute('aria-valuenow',String(sidebarWidth));if(persist)try{localStorage.setItem('omnidite.os.v2.sidebarWidth',String(sidebarWidth));}catch{}}
 try{applySidebarWidth(localStorage.getItem('omnidite.os.v2.sidebarWidth'));}catch{applySidebarWidth(270);}
 separator.addEventListener('pointerdown',e=>{if(e.button!==0)return;e.preventDefault();resizeStart={id:e.pointerId,x:e.clientX,width:sidebarWidth};separator.setPointerCapture(e.pointerId);});
 separator.addEventListener('pointermove',e=>{if(resizeStart?.id===e.pointerId)applySidebarWidth(resizeStart.width+e.clientX-resizeStart.x);});
 separator.addEventListener('pointerup',e=>{if(resizeStart?.id!==e.pointerId)return;resizeStart=null;applySidebarWidth(sidebarWidth,true);});
 separator.addEventListener('pointercancel',e=>{if(resizeStart?.id!==e.pointerId)return;const width=resizeStart.width;resizeStart=null;applySidebarWidth(width);});
 separator.addEventListener('keydown',e=>{const values={ArrowLeft:sidebarWidth-20,ArrowRight:sidebarWidth+20,Home:220,End:420};if(!Object.hasOwn(values,e.key))return;e.preventDefault();applySidebarWidth(values[e.key],true);});
 separator.addEventListener('dblclick',()=>applySidebarWidth(270,true));
 function closeMobile(){if(window.matchMedia('(max-width:700px)').matches){document.body.classList.add('os-v1-collapsed');toggle.setAttribute('aria-expanded','false');}}
 const boardView=make('section','view os-v1-work os-v1-modern');boardView.id='os-v1-board';
 const archiveView=make('section','view os-v1-work os-v1-modern');archiveView.id='os-v1-archive';main.append(boardView,archiveView);
 const tree=make('div','os-v1-tree');nav.prepend(tree);
 const legacy=make('div','os-v1-navlabel','LOCAL REFERENCE · NOT SYNCED');tree.after(legacy);
 const workspace=make('div','os-v1-workspaces');tree.append(workspace);
 const labels=make('div','os-v1-navlabel','WORK MANAGEMENT');tree.prepend(labels);
 const folders=new Map();
 const boardLinks=new Map();
 function go(id,title){
   window.navigate(id);document.getElementById('title').textContent=title;document.body.classList.toggle('os-v1-board-mode',id===boardView.id||id===archiveView.id||id==='os-v1-connected');closeMobile();
 }
 function pick(b){selected=b;query='';search.value='';status='All statuses';statusSelect.value=status;current=null;go(boardView.id,b.name);render();for(const [id,link] of boardLinks)link.classList.toggle('active',id===b.id);}
 function ask(label,initial=''){const v=window.prompt(label,initial);return v?.trim().slice(0,180)||null;}
 function persist(){try{pilot.save();return true;}catch(e){desc.textContent='NOT SAVED · '+e.message;desc.classList.add('os-v1-save-error');return false;}}
 function makeGroup(name='New group'){return {id:uid(),name,items:[]};}
 function drawTree(){
   workspace.replaceChildren();folders.clear();boardLinks.clear();
   workspace.append(button('+ Workspace','os-v1-tree-action',()=>{const name=ask('Workspace name');if(!name)return;state.workspaces.push({id:uid(),name});drawTree();persist();}));
   for(const w of state.workspaces){
     const section=make('details','os-v1-workspace');section.open=true;section.append(make('summary','',w.name));
     const tools=make('div','os-v1-tree-tools');
     tools.append(button('+ Folder','os-v1-tree-action',()=>newFolder(w.id,null)),button('+ Board','os-v1-tree-action',()=>newBoard(w.id,null)),button('Rename','os-v1-tree-action',()=>{const name=ask('Workspace name',w.name);if(name){w.name=name;drawTree();persist();render();}}));
     tools.append(button('Remove empty','os-v1-tree-action',()=>{if(state.workspaces.length<2||boards.some(b=>b.workspaceId===w.id)||state.folders.some(f=>f.workspaceId===w.id)){window.alert('Move or remove workspace contents first.');return;}if(window.confirm('Remove this empty pilot workspace?')){state.workspaces.splice(state.workspaces.indexOf(w),1);drawTree();persist();}}));section.append(tools);workspace.append(section);
     function addBoardLinks(container,folderId){for(const b of boards.filter(b=>b.workspaceId===w.id&&b.folderId===folderId)){const link=button('▤  '+b.name,'nav os-v1-boardlink',e=>{e.stopPropagation();pick(b);});link.dataset.view=boardView.id;link.classList.toggle('active',b===selected);container.append(link);boardLinks.set(b.id,link);}}
     function children(container,parentId){for(const f of state.folders.filter(f=>f.workspaceId===w.id&&f.parentId===parentId)){
       const node=make('details','os-v1-folder');node.open=true;node.append(make('summary','',f.name));const actions=make('div','os-v1-tree-tools');
       actions.append(button('+ Folder','os-v1-tree-action',()=>newFolder(w.id,f.id)),button('+ Board','os-v1-tree-action',()=>newBoard(w.id,f.id)),button('Rename','os-v1-tree-action',()=>{const name=ask('Folder name',f.name);if(name){f.name=name;drawTree();persist();render();}}));
       actions.append(button('Remove empty','os-v1-tree-action',()=>{if(state.folders.some(x=>x.parentId===f.id)||boards.some(b=>b.folderId===f.id)){window.alert('Folder must be empty.');return;}if(window.confirm('Remove empty folder?')){state.folders.splice(state.folders.indexOf(f),1);drawTree();persist();}}));node.append(actions);container.append(node);folders.set(f.id,node);addBoardLinks(node,f.id);children(node,f.id);
     }}
     addBoardLinks(section,null);children(section,null);
   }
 }
 function newFolder(workspaceId,parentId){const name=ask('Folder name');if(!name)return;state.folders.push({id:uid(),workspaceId,parentId,name});drawTree();persist();}
 function newBoard(workspaceId,folderId){const name=ask('Board name');if(!name)return;const b={id:uid(),workspaceId,folderId,name,folder:'',groups:[makeGroup('Tasks')],columns:[]};boards.push(b);drawTree();pick(b);}
 const archive=button('▣  Archive vault','nav',e=>{e.stopPropagation();go(archiveView.id,'Archive vault');archive.classList.add('active');});archive.dataset.view=archiveView.id;tree.append(archive);
 let cloudRestore=null;mountLocalArchive(archiveView,make,button,()=>cloudRestore);
 nav.addEventListener('click',e=>{const v=e.target.closest('[data-view]')?.dataset.view;if(v&&v!==boardView.id&&v!==archiveView.id){document.body.classList.remove('os-v1-board-mode');closeMobile();}});
 const header=make('header','os-v1-board-header'),crumb=make('div','os-v1-kicker'),heading=make('h2'),desc=make('p','os-v1-note','Local pilot · Saved on this device only. Do not enter confidential records. No cloud sync.');
 header.append(crumb,heading,desc);
 const tabs=make('div','os-v1-views');const controls=make('div','os-v1-controls');
 const search=make('input','input os-v1-search');search.type='search';search.placeholder='Search items';search.setAttribute('aria-label','Search items');
 const options=(values,value,label,fn)=>{const s=make('select','os-v1-select');s.setAttribute('aria-label',label);for(const v of values){const o=make('option','',v);o.value=v;s.append(o);}s.value=value;s.addEventListener('change',()=>fn(s.value));return s;};
 const statusSelect=options(['All statuses',...statuses],status,'Filter status',v=>{status=v;render();});
 const sortSelect=options(['Group order','Item name','Due date'],sort,'Sort items',v=>{sort=v;render();});
 const stats=make('div','os-v1-stats'),content=make('div','os-v1-board-content'),detail=make('aside','os-v1-detail');detail.hidden=true;
 const newTask=(g)=>{const item={id:uid(),name:'New item',owner:'Unassigned',status:'Not started',priority:'Medium',due:'',start:'',updates:[],subitems:[],attachments:[],values:{}};g.items.push(item);current=item;render();detail.querySelector('input')?.focus();};
 controls.append(button('+ New item','os-v1-primary',()=>newTask(selected.groups[0])),button('+ Group','os-v1-secondary',()=>{const name=window.prompt('Group name');if(name?.trim()){selected.groups.push(makeGroup(name.trim()));render();}}),button('+ Column','os-v1-secondary',()=>{const name=ask('Column name');if(!name)return;const kind=ask('Type: '+COLUMN_TYPES.join(', '),'text');if(!COLUMN_TYPES.includes(kind)){window.alert('Unsupported column type');return;}selected.columns.push({id:uid(),name,kind});render();}),button('Rename board','os-v1-secondary',()=>{const name=ask('Board name',selected.name);if(name){selected.name=name;drawTree();go(boardView.id,name);render();}}),button('Remove empty board','os-v1-secondary',()=>{if(boards.length<2||selected.groups.some(g=>g.items.length)){window.alert('Board must be empty and at least one board must remain.');return;}if(window.confirm('Remove this empty pilot board?')){boards.splice(boards.indexOf(selected),1);selected=boards[0];drawTree();pick(selected);}}),search,statusSelect,sortSelect);
 search.addEventListener('input',()=>{query=search.value;render();});
 const tabButtons=new Map();
 for(const name of ['Table','Kanban','Timeline','Calendar','My Work']){const b=button(name==='Table'?'▤  Main table':name==='Kanban'?'▥  Kanban':name,'os-v1-tab',()=>{mode=name;render();});tabs.append(b);tabButtons.set(name,b);}
 boardView.append(header,tabs,controls,stats,content,detail);
 const statusClass=v=>({'Not started':'idle','Working on it':'working','Stuck':'stuck','Done':'done'}[v]||'idle');
 const field=(value,label,type,onchange)=>{const el=make('input','os-v1-cell');el.type=type;el.value=value;el.setAttribute('aria-label',label);el.addEventListener('change',()=>onchange(el.value));return el;};
 function renderDetail(){
   detail.replaceChildren();detail.hidden=!current;if(!current)return;
   const i=current;const head=make('div','os-v1-detail-head');head.append(make('strong','','Item details'),button('×','os-v1-secondary',()=>{current=null;renderDetail();}));detail.append(head);
   detail.append(make('label','','Item name'),field(i.name,'Item name','text',v=>{if(v.trim())i.name=v.trim();render();}));
   detail.append(make('label','','Owner'),field(i.owner,'Item owner','text',v=>{i.owner=v.trim()||'Unassigned';render();}));
   detail.append(make('label','','Status'),options(statuses,i.status,'Item status',v=>{i.status=v;render();}));
   detail.append(make('label','','Due date'),field(i.due,'Item due date','date',v=>{i.due=v;render();}));
   detail.append(make('h3','','Subitems'));
   for(const sub of i.subitems){const line=make('label','os-v1-subitem');const check=make('input');check.type='checkbox';check.checked=sub.done;check.addEventListener('change',()=>{sub.done=check.checked;persist();});line.append(check,make('span','',sub.name));detail.append(line);}
   const sub=make('input','input');sub.placeholder='New subitem';sub.setAttribute('aria-label','New subitem');const add=button('Add subitem','os-v1-secondary',()=>{if(sub.value.trim()){i.subitems.push({name:sub.value.trim(),done:false});persist();renderDetail();}});detail.append(sub,add);
   detail.append(make('h3','','Updates'));
   for(const u of i.updates)detail.append(make('p','os-v1-update',u));
   const comment=make('textarea','input');comment.placeholder='Write an update';comment.setAttribute('aria-label','Write an update');detail.append(comment,button('Post update','os-v1-primary',()=>{if(comment.value.trim()){i.updates.push(comment.value.trim());persist();render();}}));
   detail.append(make('label','','Start date'),field(i.start,'Item start date','date',v=>{i.start=v;render();}));
   const group=selected.groups.find(g=>g.items.includes(i));const move=options(selected.groups.map(g=>g.name+' · '+g.id),group.name+' · '+group.id,'Move item to group',v=>{const dest=selected.groups.find(g=>g.name+' · '+g.id===v);if(dest&&dest!==group){group.items.splice(group.items.indexOf(i),1);dest.items.push(i);render();}});detail.append(make('label','','Move to group'),move);
   detail.append(make('h3','','Attachment references'),make('p','os-v1-note','Metadata only; file bytes are not uploaded or retained.'));
   for(const a of i.attachments)detail.append(make('p','os-v1-update',a.name+' · '+a.bytes+' bytes'));
   const file=make('input','input');file.type='file';file.setAttribute('aria-label','Add attachment reference');file.addEventListener('change',()=>{const f=file.files?.[0];if(f){i.attachments.push({name:f.name,bytes:f.size});persist();renderDetail();}});detail.append(file);
   detail.append(button('Delete item','os-v1-secondary',()=>{if(window.confirm('Delete this local pilot item?')){group.items.splice(group.items.indexOf(i),1);current=null;render();}}));
 }
 function render(){
   heading.textContent=selected.name;crumb.textContent=(state.workspaces.find(w=>w.id===selected.workspaceId)?.name||'Workspace')+'  /  '+(state.folders.find(f=>f.id===selected.folderId)?.name||'Boards');for(const [name,b] of tabButtons){b.classList.toggle('active',mode===name);b.setAttribute('aria-pressed',String(mode===name));}
   const all=selected.groups.flatMap(g=>g.items),done=all.filter(i=>i.status==='Done').length;stats.replaceChildren(make('span','',all.length+' items'),make('span','',done+' completed'),make('span','',all.filter(i=>i.status==='Stuck').length+' blocked'));
   const progress=make('div','os-v1-progress');const fill=make('span');fill.style.width=(all.length?done/all.length*100:0)+'%';progress.append(fill);stats.append(progress);content.replaceChildren();
   const groups=filterDemoItems(selected,query,status);for(const g of groups){if(sort==='Item name')g.items.sort((a,b)=>a.name.localeCompare(b.name));if(sort==='Due date')g.items.sort((a,b)=>(a.due||'9999').localeCompare(b.due||'9999'));}
   if(mode==='Kanban'){
     const kanban=make('div','os-v1-kanban');
     for(const s of statuses){const lane=make('section','os-v1-lane');lane.addEventListener('dragover',e=>{if(dragItem)e.preventDefault();});lane.addEventListener('drop',e=>{e.preventDefault();if(dragItem){dragItem.status=s;dragItem=null;render();}});lane.append(make('h3','os-v1-'+statusClass(s),s));for(const i of groups.flatMap(g=>g.items).filter(i=>i.status===s)){const card=make('article','os-v1-task-card');card.draggable=true;card.addEventListener('dragstart',e=>{dragItem=i;e.dataTransfer?.setData('text/plain',i.id);});card.addEventListener('dragend',()=>{dragItem=null;});card.append(button(i.name,'os-v1-itemlink',()=>{current=i;renderDetail();}),make('p','',i.owner+' · '+i.priority),make('p','',i.due||'No due date'),options(statuses,i.status,'Change status for '+i.name,v=>{i.status=v;render();}));lane.append(card);}kanban.append(lane);}content.append(kanban);
   }else if(mode==='Timeline'||mode==='Calendar'||mode==='My Work'){
     const view=make('div','os-v1-schedule');
     let rows=(mode==='My Work'?boards.flatMap(b=>b.groups.flatMap(g=>g.items.map(i=>({i,b})))):groups.flatMap(g=>g.items.map(i=>({i,b:selected}))));
     if(mode==='My Work'){const owner=make('input','input');owner.placeholder='Filter assignee';owner.setAttribute('aria-label','Filter assignee');view.append(owner);const list=make('div');view.append(list);function my(){list.replaceChildren();for(const {i,b} of rows.filter(x=>x.i.owner.toLowerCase().includes(owner.value.toLowerCase()))){const row=make('div','os-v1-schedule-row');row.append(button(i.name,'os-v1-itemlink',()=>{pick(b);current=i;renderDetail();}),make('span','',b.name),make('span','',i.owner),make('span','',i.status));list.append(row);}}owner.addEventListener('input',my);my();}
     else{
       rows.sort((a,b)=>(a.i.due||'9999').localeCompare(b.i.due||'9999'));
       const dated=rows.filter(x=>x.i.due),dates=[...new Set(dated.map(x=>x.i.due))];
       if(mode==='Calendar'){
         const [yr,mo]=calendarMonth.split('-').map(Number),first=new Date(Date.UTC(yr,mo-1,1)),last=new Date(Date.UTC(yr,mo,0)).getUTCDate();
         const shift=n=>{const d=new Date(Date.UTC(yr,mo-1+n,1));calendarMonth=d.toISOString().slice(0,7);render();};
         const bar=make('div','os-v1-calendar-bar');bar.append(button('‹','os-v1-secondary',()=>shift(-1)),make('strong','',first.toLocaleDateString('en',{month:'long',year:'numeric',timeZone:'UTC'})),button('›','os-v1-secondary',()=>shift(1)),button('Today','os-v1-secondary',()=>{calendarMonth=new Date().toISOString().slice(0,7);render();}));view.append(bar);
         const grid=make('div','os-v1-calendar-grid');for(const day of ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'])grid.append(make('strong','os-v1-calendar-weekday',day));for(let i=0;i<first.getUTCDay();i++)grid.append(make('div','os-v1-calendar-empty'));
         for(let n=1;n<=last;n++){const day=calendarMonth+'-'+String(n).padStart(2,'0'),box=make('section','os-v1-calendar-group');box.append(make('h3','',String(n)));for(const {i} of dated.filter(x=>x.i.due===day)){const task=button(i.name,'os-v1-itemlink os-v1-'+statusClass(i.status),()=>{current=i;renderDetail();});box.append(task);}grid.append(box);}view.append(grid);
       }
       else{
         const day=86400000,now=new Date().toISOString().slice(0,10),start=Math.min(Date.parse(now),...dated.map(x=>Date.parse(x.i.start||x.i.due))),end=Math.max(start+day*6,...dated.map(x=>Date.parse(x.i.due))),range=Math.max(day,end-start+day);
         view.append(make('p','os-v1-note',new Date(start).toISOString().slice(0,10)+' — '+new Date(end).toISOString().slice(0,10)));
         for(const {i} of dated){const row=make('div','os-v1-timeline-row');const track=make('div','os-v1-timeline-track'),bar=make('span','os-v1-'+statusClass(i.status));const from=Math.min(Date.parse(i.start||i.due),Date.parse(i.due)),to=Date.parse(i.due);bar.style.left=(100*(from-start)/range)+'%';bar.style.width=(100*(to-from+day)/range)+'%';bar.title=(i.start||i.due)+' – '+i.due;track.append(bar);row.append(button(i.name,'os-v1-itemlink',()=>{current=i;renderDetail();}),track);view.append(row);}
       }
       if(!dated.length)view.append(make('p','os-v1-note','No dated tasks.'));
       if(mode==='Calendar'&&dates.length&&!dates.some(d=>d.startsWith(calendarMonth)))view.append(make('p','os-v1-note','No deadlines in this month.'));if(rows.length!==dated.length)view.append(make('p','os-v1-note',(rows.length-dated.length)+' items without due dates'));
     }content.append(view);
   }else for(const g of groups){
     const original=selected.groups.find(x=>x.id===g.id),section=make('article','os-v1-group');const groupHead=make('div','os-v1-group-head');
     groupHead.append(button((closed.has(g.id)?'▸ ':'▾ ')+g.name,'os-v1-group-title',()=>{closed.has(g.id)?closed.delete(g.id):closed.add(g.id);render();}),make('span','os-v1-note',g.items.length+' items'),button('Rename','os-v1-secondary',()=>{const name=ask('Group name',original.name);if(name){original.name=name;render();}}),button('Remove empty','os-v1-secondary',()=>{if(original.items.length||selected.groups.length<2){window.alert('Group must be empty and at least one group must remain.');return;}if(window.confirm('Remove empty group?')){selected.groups.splice(selected.groups.indexOf(original),1);render();}}));section.append(groupHead);
     if(!closed.has(g.id)){
       const wrap=make('div','table-wrap'),table=make('table','os-v1-table'),thead=make('thead'),hr=make('tr');
       for(const name of ['Item','Owner','Status','Priority','Due date']){const th=make('th','',name);th.scope='col';hr.append(th);}for(const col of selected.columns){const th=make('th');th.scope='col';th.append(make('span','',col.name),button('⋯','os-v1-secondary',()=>{const op=ask('Column action: rename or remove','rename');if(op==='rename'){const name=ask('Column name',col.name);if(name){col.name=name;render();}}else if(op==='remove'){if(selected.groups.some(g=>g.items.some(i=>Object.hasOwn(i.values,col.id)&&i.values[col.id]!==null&&i.values[col.id]!==''))){window.alert('Clear column values before removal.');return;}if(window.confirm('Remove empty column?')){for(const g of selected.groups)for(const i of g.items)delete i.values[col.id];selected.columns.splice(selected.columns.indexOf(col),1);render();}}}));hr.append(th);}const updateTh=make('th','','Updates');updateTh.scope='col';hr.append(updateTh);thead.append(hr);table.append(thead);const tbody=make('tbody');
       for(const i of g.items){const row=make('tr');const cell=(child,cls)=>{const td=make('td',cls);td.append(child);row.append(td);};
         cell(button(i.name,'os-v1-itemlink',()=>{current=i;renderDetail();}));
         cell(field(i.owner,'Owner for '+i.name,'text',v=>{i.owner=v.trim()||'Unassigned';render();}));
         const s=options(statuses,i.status,'Status for '+i.name,v=>{i.status=v;render();});s.classList.add('os-v1-status','os-v1-'+statusClass(i.status));cell(s);
         cell(options(priorities,i.priority,'Priority for '+i.name,v=>{i.priority=v;render();}));
         cell(field(i.due,'Due date for '+i.name,'date',v=>{i.due=v;render();}));
         for(const col of selected.columns){
           const v=i.values[col.id];let editor;
           if(col.kind==='checkbox'){editor=make('input');editor.type='checkbox';editor.checked=v===true;editor.setAttribute('aria-label',col.name+' for '+i.name);editor.addEventListener('change',()=>{i.values[col.id]=editor.checked;persist();});}
           else if(col.kind==='status'){editor=options(['',...statuses],v??'',col.name+' for '+i.name,x=>{i.values[col.id]=x;persist();});}
           else editor=field(v??'',col.name+' for '+i.name,col.kind==='number'?'number':col.kind==='date'?'date':col.kind==='link'?'url':'text',x=>{const val=col.kind==='number'?(x===''?null:Number(x)):x;if(validPilotValue(col.kind,val)){i.values[col.id]=val;persist();}else{window.alert('Invalid column value');render();}});
           cell(editor);
         }
         cell(button('▤ '+i.updates.length,'os-v1-itemlink',()=>{current=i;renderDetail();}));
         tbody.append(row);
       }
       table.append(tbody);wrap.append(table);section.append(wrap,button('+ Add item','os-v1-add',()=>newTask(original)));
     }content.append(section);
   }
   renderDetail();persist();
 }
 const mobile=main.querySelector('.os-mobile-tabs');if(mobile){mobile.prepend(button('Boards','',e=>{e.stopPropagation();pick(selected);}));mobile.append(button('Archive','',e=>{e.stopPropagation();go(archiveView.id,'Archive vault');}));mobile.addEventListener('click',e=>{if(e.target.closest('[data-mobile-view]'))document.body.classList.remove('os-v1-board-mode');});}
 drawTree();pick(selected);
 const appearance=mountAppearance(main,make,button);
 cloudRestore=mountConnectedBoards({main,nav,tree,go,make,button,appearance,pilotWorkspace:workspace});
}

// OS-03 connected path. A scoped token is held only in the current document, never in
// localStorage, URLs or logs. No fallback to the pilot for failed authenticated requests.
// Same-origin cookies carry the hosting-layer session; the scoped token is still required.
// Never follow redirects, including a hosting sign-in redirect, with the scoped credential.
export async function boardFetch(path,options={},request=fetch){
 if(!['/api/v1/boards','/api/v1/board-health'].includes(path))throw Error('Invalid board endpoint');
 try{return await request(path,{...options,cache:'no-store',credentials:'same-origin',redirect:'error'});}
 catch{throw Error('Unable to reach the workspace service. Refresh this site and make sure your Vercel session is signed in, then retry.');}
}
export async function boardHealth(request=fetch){
 const res=await boardFetch('/api/v1/board-health',{},request);
 if(!res.ok)throw Error(res.status===401||res.status===403?'Hosting session expired. Refresh and sign in again.':res.status===503?'Workspace database is unavailable or not configured (503). No token sent.':'Workspace service unavailable ('+res.status+'). No token sent.');
 const info=await res.json().catch(()=>null);
 if(!info||info.service!=='omnidite-os-board-v1'||info.configured!==true)throw Error('Workspace service not configured. No token sent.');
 return info;
}
export function createBoardClient({workspaceId,datasetId,token,request=fetch}){
 const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
 if(!uuid.test(workspaceId)||!uuid.test(datasetId)||(token!=null&&!(/^[A-Za-z0-9_-]{43,128}$/).test(token)))throw Error('Valid scoped credentials required');
 return async(operation,boardId=null,payload={})=>{
  const res=await boardFetch('/api/v1/boards',{method:'POST',headers:{'Content-Type':'application/json','X-OS-Session':'1',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify({workspace_id:workspaceId,dataset_id:datasetId,board_id:boardId,operation,payload})},request);
  if(!res.ok)throw Error(res.status===401||res.status===403?res.status===401?'Sign-in required or expired. Sign in again to continue.':'Access denied: check your workspace permissions':res.status===404?'Connected service is not configured':res.status===503?'Workspace database is unavailable (503).':'Board request failed ('+res.status+')');
  const data=await res.json().catch(()=>null);if(!data||!Object.hasOwn(data,'result'))throw Error('Invalid workspace response. Refresh and retry.');return data.result;
 };
}
export const CONNECTED_COLUMN_TYPES=[['text','Text'],['number','Numbers'],['date','Date'],['checkbox','Checkbox'],['status','Status'],['person','People (text identity)'],['link','Link'],['long_text','Long text'],['email','Email'],['phone','Phone'],['hour','Hour'],['color','Color (hex)'],['rating','Rating (0–5)'],['country','Country (two-letter code)'],['dropdown','Dropdown (single choice)'],['timeline','Timeline (date range)'],['connect_board','Connect boards (one item)'],['mirror','Mirror (read-only)'],['formula','Formula (two number columns)'],['member','Workspace member (identity)'],['team','Workspace team (identity)'],['priority','Priority'],['tags','Tags (per item)'],['multi_dropdown','Dropdown (multiple choices)'],['progress','Progress (manual %)'],['week','ISO week'],['location','Location (address)'],['world_clock','World clock (timezone)'],['time_minutes','Time tracking (manual minutes)'],['item_id','Item ID (read-only)']];
export function validConnectedValue(kind,v){
 if(v===null)return true;
 if(kind==='rating')return Number.isInteger(v)&&v>=0&&v<=5;
 if(kind==='progress'||kind==='time_minutes')return Number.isInteger(v)&&v>=0&&v<=(kind==='progress'?100:525600);
 if(kind==='tags'||kind==='multi_dropdown')return Array.isArray(v)&&v.length<=20&&new Set(v).size===v.length&&v.every(t=>typeof t==='string'&&t.length>=1&&t.length<=80&&t===t.trim()&&!/[\u0000-\u001f\u007f]/.test(t));
 if(kind==='item_id')return false;
 if(kind==='priority')return typeof v==='string'&&['','Low','Medium','High','Urgent'].includes(v);
 if(kind==='location')return typeof v==='string'&&v.length<=500&&!/[\u0000-\u001f\u007f]/.test(v);
 if(kind==='week'){if(v==='')return true;if(typeof v!=='string'||!/^\d{4}-W\d{2}$/.test(v))return false;const y=Number(v.slice(0,4)),w=Number(v.slice(-2));if(!y||w<1)return false;const jan=new Date(0);jan.setUTCFullYear(y,0,1);jan.setUTCHours(0,0,0,0);const leap=y%4===0&&(y%100!==0||y%400===0);return w<=(jan.getUTCDay()===4||(jan.getUTCDay()===3&&leap)?53:52);}
 if(kind==='world_clock'){if(v==='')return true;if(typeof v!=='string'||v.length>100)return false;try{new Intl.DateTimeFormat('en',{timeZone:v});return true;}catch{return false;}}
 if(!validPilotValue(kind,v))return false;
 if(v==='')return true;
 if(kind==='email')return v.length<=254&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v);
 if(kind==='phone')return v.length<=40&&/^[+0-9() .-]+$/.test(v)&&/[0-9]/.test(v);
 if(kind==='hour')return /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(v);
 if(kind==='color')return /^#[0-9a-fA-F]{6}$/.test(v);
 if(kind==='country')return /^[A-Z]{2}$/.test(v);
 return true;
}
// Export only explicit selections. Prevent spreadsheet formula execution in copied text.
// Deliberately bounded plain TSV; quoted/multiline fields are not supported.
export function parseGridPaste(raw){
 if(typeof raw!=='string'||!raw.length||new TextEncoder().encode(raw).length>24000)throw Error('Paste 1–100 plain TSV cells (maximum 24 KB).');
 const text=raw.replace(/\r\n/g,'\n').replace(/\n$/,'');
 if(/[\r\u0000]/.test(text))throw Error('Unsupported clipboard characters.');
 const rows=text.split('\n').map(line=>line.split('\t')),width=rows[0].length;
 if(!width||rows.some(r=>r.length!==width)||rows.length*width>100)throw Error('Paste must be a rectangle of at most 100 cells.');
 if(rows.some(r=>r.some(v=>v.startsWith('"')||v.length>4000)))throw Error('Quoted fields and cells over 4,000 characters are not supported.');
 return rows;
}
// Invert only an already committed patch. The original proposed value is the
// expected value for undo, so later edits cannot be silently overwritten.
export function invertCellPatch(cells){
 return cells.map(({item_id,column_id,expected,value})=>({item_id,column_id,expected:value,value:expected}));
}
export const PATCH_FIELD_KINDS=['text','person','number','date','checkbox','link'];
export function parseGridPasteValue(kind,raw){
 if(!PATCH_FIELD_KINDS.includes(kind))throw Error('Unsupported field type: '+kind);
 if(raw==='')return null;
 let value=raw;
 if(kind==='number'){if(!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(raw.trim()))throw Error('Invalid number');value=Number(raw);}
 if(kind==='checkbox'){if(!/^(true|false|1|0)$/i.test(raw.trim()))throw Error('Use true, false, 1 or 0 for checkbox');value=/^(true|1)$/i.test(raw.trim());}
 if(!validConnectedValue(kind,value))throw Error('Invalid '+kind+' value');
 return value;
}

export function clipboardTsvCell(value){
 if(value===null||value===undefined)return '';
 if(typeof value==='number'&&Number.isFinite(value))return String(value);
 const text=(typeof value==='object'?JSON.stringify(value):String(value)).replace(/[\t\r\n]+/g,' ');
 return /^\s*[=+@-]/.test(text)?"'"+text:text;
}
export function connectedLabels(column){
 if(Array.isArray(column?.config?.labels))return column.config.labels;
 return column?.kind==='status'?[{name:'Not started',color:'#64748b'},{name:'Working on it',color:'#d97706'},{name:'Stuck',color:'#dc2626'},{name:'Done',color:'#16844b'}]:[];
}
export function statusLabelColor(column,value){return connectedLabels(column).find(l=>l.name===value)?.color||'#64748b';}

// Typed, presentation-only compound conditions. Missing values never match comparisons.
export function matchBoardConditions(row,rules,join='all'){
 const empty=v=>v===null||v===undefined||v===''||(Array.isArray(v)&&v.length===0);
 const date=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(Date.parse(v)).toISOString().slice(0,10)===v;
 if(!rules.length)return true;
 const matches=r=>{
  const v=row[r.field],wanted=r.value;
  if(r.op==='empty')return empty(v);if(r.op==='not_empty')return !empty(v);
  if(empty(v)||empty(wanted))return false;
  if(r.kind==='number'){if(typeof v!=='number'||!Number.isFinite(v)||typeof wanted!=='number'||!Number.isFinite(wanted))return false;}
  else if(r.kind==='date'){if(!date(v)||!date(wanted))return false;}
  else if(r.kind==='text'){if(typeof v!=='string'||typeof wanted!=='string')return false;const a=v.toLocaleLowerCase(),b=wanted.toLocaleLowerCase();return r.op==='contains'?a.includes(b):r.op==='eq'?a===b:r.op==='neq'?a!==b:false;}
  else if(r.kind==='identity'){return typeof v==='string'&&typeof wanted==='string'&&(r.op==='eq'?v===wanted:r.op==='neq'?v!==wanted:false);}
  else return false;
  return r.op==='eq'?v===wanted:r.op==='neq'?v!==wanted:r.op==='lt'?v<wanted:r.op==='lte'?v<=wanted:r.op==='gt'?v>wanted:r.op==='gte'?v>=wanted:false;
 };
 return join==='any'?rules.some(matches):rules.every(matches);
}
export function compareBoardValues(a,b,kind,direction='asc'){
 const absent=v=>v===null||v===undefined||v===''||(kind==='number'&&(typeof v!=='number'||!Number.isFinite(v)));
 if(absent(a)||absent(b))return absent(a)?(absent(b)?0:1):-1;
 const n=kind==='number'?a-b:String(a).localeCompare(String(b),undefined,{numeric:true,sensitivity:'base'});
 return direction==='desc'?-Math.sign(n):Math.sign(n);
}
const PLAN_DAY=86400000;
// Dependency-only CPM: all tasks use inclusive calendar-day durations. No release
// dates, calendars, resource constraints or implicit changes to stored dates.
export function analyzeCriticalPath(tasks,dependencies){
 const nodes=new Map(),successors=new Map(),indegree=new Map(),earliest=new Map(),latest=new Map(),order=[];
 let missing=0,undated=0;
 if(tasks.length>5000||dependencies.length>20000)return {ok:false,reason:'Board exceeds analysis limit'};
 for(const task of tasks){
  const duration=task.range?Math.round((Date.parse(task.range.end)-Date.parse(task.range.start))/PLAN_DAY)+1:0;
  if(!Number.isSafeInteger(duration)||duration<1||duration>366000){undated++;continue;}
  nodes.set(task.id,{duration});successors.set(task.id,new Set());indegree.set(task.id,0);earliest.set(task.id,0);
 }
 for(const dep of dependencies){
  const from=dep.predecessor_id,to=dep.item_id;
  if(!nodes.has(from)||!nodes.has(to)){missing++;continue;}
  if(!successors.get(from).has(to)){successors.get(from).add(to);indegree.set(to,indegree.get(to)+1);}
 }
 const queue=[...nodes.keys()].filter(id=>indegree.get(id)===0);let duration=0;
 for(let at=0;at<queue.length;at++){
  const id=queue[at],finish=earliest.get(id)+nodes.get(id).duration;order.push(id);duration=Math.max(duration,finish);
  for(const to of successors.get(id)){earliest.set(to,Math.max(earliest.get(to),finish));indegree.set(to,indegree.get(to)-1);if(indegree.get(to)===0)queue.push(to);}
 }
 if(order.length!==nodes.size)return {ok:false,reason:'Dependency cycle detected'};
 for(const id of order.slice().reverse()){
  let finish=duration;for(const to of successors.get(id))finish=Math.min(finish,latest.get(to));
  latest.set(id,finish-nodes.get(id).duration);
 }
 return {ok:true,duration,undated,missing,complete:undated===0&&missing===0,rows:order.map(id=>({id,duration:nodes.get(id).duration,earliest:earliest.get(id),latest:latest.get(id),slack:latest.get(id)-earliest.get(id)}))};
}
// Baselines are explicit, persisted date/timeline cells, not inferred or modified
// by analysis. Positive variance means the current finish is later than baseline.
export function scheduleVariance(current,baseline){
 const strict=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(Date.parse(v)).toISOString().slice(0,10)===v;
 const range=v=>typeof v==='string'?strict(v)?{start:v,end:v}:null:v&&strict(v.start)&&strict(v.end)&&v.start<=v.end?{start:v.start,end:v.end}:null;
 const a=range(current),b=range(baseline);
 if(!a||!b)return null;
 return {startDays:(Date.parse(a.start)-Date.parse(b.start))/PLAN_DAY,finishDays:(Date.parse(a.end)-Date.parse(b.end))/PLAN_DAY};
}
export function summarizeScheduleVariance(rows){
 const result={total:rows.length,compared:0,late:0,early:0,onBaseline:0,missing:0,maxLateDays:0};
 for(const row of rows){const v=scheduleVariance(row.current,row.baseline);if(!v){result.missing++;continue;}result.compared++;if(v.finishDays>0){result.late++;result.maxLateDays=Math.max(result.maxLateDays,v.finishDays);}else if(v.finishDays<0)result.early++;else result.onBaseline++;}
 return result;
}
// Roll up only items supplied by the scoped workspace work-items API.
// Board IDs, not names, are the grouping key. Completion/blocking labels
// are explicitly conventional, not inferred from unknown custom statuses.
export function workspaceWorkSummary(items,today,doneLabel='Done',blockedLabel='Stuck'){
 const validDate=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(Date.parse(v)).toISOString().slice(0,10)===v;
 if(!validDate(today))throw new Error('Invalid report date');
 const fresh=()=>({total:0,done:0,blocked:0,overdue:0,dueToday:0,undated:0});
 const totals=fresh(),boards=new Map(),seen=new Set();
 for(const i of items){
  if(!i||typeof i.board_id!=='string'||typeof i.id!=='string')continue;
  const key=JSON.stringify([i.board_id,i.id]);if(seen.has(key))continue;seen.add(key);
  const row=boards.get(i.board_id)||{board_id:i.board_id,board_name:String(i.board_name||'Unnamed board'),...fresh()};
  boards.set(i.board_id,row);
  for(const x of [row,totals]){x.total++;if(i.status===doneLabel){x.done++;continue;}if(i.status===blockedLabel)x.blocked++;
   if(!validDate(i.due_date))x.undated++;else if(i.due_date<today)x.overdue++;else if(i.due_date===today)x.dueToday++;
  }
 }
 return {totals,boards:[...boards.values()].sort((a,b)=>b.overdue-a.overdue||b.blocked-a.blocked||a.board_name.localeCompare(b.board_name)||a.board_id.localeCompare(b.board_id))};
}
// Allocate integer estimated minutes across explicitly available workdays.
export function resourceCapacityPlan(tasks,calendars,from,to){
 const date=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(Date.parse(v)).toISOString().slice(0,10)===v;
 const days=(a,b)=>{if(!date(a)||!date(b)||a>b||Date.parse(b)-Date.parse(a)>365*PLAN_DAY)return null;const out=[];for(let t=Date.parse(a);t<=Date.parse(b);t+=PLAN_DAY)out.push(new Date(t).toISOString().slice(0,10));return out;};
 const windowDays=days(from,to);if(!windowDays)throw Error('Invalid planning window');
 const calendarMap=new Map(calendars.map(c=>[c.principal_id,c]));
 const available=(c,d)=>Object.hasOwn(c.date_overrides||{},d)?c.date_overrides[d]:c.weekly_minutes[(new Date(Date.parse(d)).getUTCDay()+6)%7];
 const rows=new Map(calendars.map(c=>[c.principal_id,{principal_id:c.principal_id,capacity:windowDays.reduce((n,d)=>n+available(c,d),0),demand:0,overbookedDays:0,peakOverload:0,items:0,days:Object.fromEntries(windowDays.map(d=>[d,{available:available(c,d),demand:0}]))}]));
 const issues=[],seen=new Set();
 for(const t of tasks){const key=JSON.stringify([t.board_id,t.id]);if(seen.has(key))continue;seen.add(key);if(t.status==='Done')continue;
  const range=t.timeline&&date(t.timeline.start)&&date(t.timeline.end)&&t.timeline.start<=t.timeline.end?t.timeline:date(t.due_date)?{start:date(t.start_date)&&t.start_date<=t.due_date?t.start_date:t.due_date,end:t.due_date}:null;
  if(range&&(range.end<from||range.start>to))continue;
  const issue=reason=>issues.push({id:t.id,board_id:t.board_id,name:t.name,board_name:t.board_name,reason});
  if(!range||!days(range.start,range.end)){issue('Missing or invalid plan dates (maximum 366 days)');continue;}
  if(!Number.isInteger(t.effort)||t.effort<0||t.effort>525600){issue('Missing or invalid estimated effort');continue;}
  const calendar=calendarMap.get(t.member_id);if(!calendar){issue('No assigned member calendar');continue;}
  const work=days(range.start,range.end).filter(d=>available(calendar,d)>0);
  if(!work.length){if(t.effort>0)issue('No working day in scheduled interval');continue;}
  const row=rows.get(t.member_id);let contributes=false;
  for(const [index,d] of work.entries()){const allocation=Math.floor(t.effort/work.length)+(index<t.effort%work.length?1:0);if(!row.days[d])continue;row.days[d].demand+=allocation;row.demand+=allocation;contributes=true;}
  if(contributes)row.items++;
 }
 for(const r of rows.values())for(const day of Object.values(r.days)){const over=day.demand-day.available;if(over>0){r.overbookedDays++;r.peakOverload=Math.max(r.peakOverload,over);}}
 return {members:[...rows.values()].sort((a,b)=>b.overbookedDays-a.overbookedDays||b.demand-a.demand||a.principal_id.localeCompare(b.principal_id)),issues};
}
// Governance analysis is a planning projection of explicit typed cells, not a ledger.
export function governanceAnalysis(rows){
 const risks=[],goals=[],budgets=[],currencies=new Map();
 const rating=n=>Number.isInteger(n)&&n>=1&&n<=5;
 const amount=n=>typeof n==='number'&&Number.isFinite(n)&&n>=0&&n<=1e12;
 for(const r of rows){
  if(r.risk){const {probability,impact}=r.risk,score=rating(probability)&&rating(impact)?probability*impact:null;
   risks.push({id:r.id,score,severity:score===null?'Unassessed':score>=15?'High':score>=8?'Medium':'Low',closed:r.status==='Done'});}
  if(r.goal){const {target,current,unit}=r.goal;const progress=amount(target)&&target>0&&amount(current)&&typeof unit==='string'&&unit.trim()?current/target*100:null;goals.push({id:r.id,progress,unit});}
  if(r.budget){const {planned,actual,currency}=r.budget,code=typeof currency==='string'?currency.trim().toUpperCase():'',valid=/^[A-Z]{3}$/.test(code)&&amount(planned)&&amount(actual);
   budgets.push({id:r.id,currency:code,variance:valid?actual-planned:null});
   if(valid){const bucket=currencies.get(code)||{currency:code,planned:0,actual:0,count:0};bucket.planned+=planned;bucket.actual+=actual;bucket.count++;currencies.set(code,bucket);}
  }
 }
 return {risks,goals,budgets,currencies:[...currencies.values()].sort((a,b)=>a.currency.localeCompare(b.currency)).map(c=>({...c,variance:c.actual-c.planned}))};
}
export function weekdaysInRange(start,end){
 const a=Date.parse(start),b=Date.parse(end);
 if(!Number.isFinite(a)||!Number.isFinite(b)||a>b)return 0;
 const days=Math.round((b-a)/PLAN_DAY)+1;let total=Math.floor(days/7)*5;
 for(let i=0;i<days%7;i++){const weekday=new Date(a+i*PLAN_DAY).getUTCDay();if(weekday!==0&&weekday!==6)total++;}
 return total;
}
export function summarizeCapacity(rows,start,end,capacityPerDay){
 const result=new Map(),capacity=weekdaysInRange(start,end)*capacityPerDay;
 for(const row of rows){if(row.done||!row.range)continue;const from=row.range.start>start?row.range.start:start,to=row.range.end<end?row.range.end:end;if(from>to)continue;
 const effort=weekdaysInRange(from,to);if(!effort)continue;const key=row.assignee||'Unassigned',stat=result.get(key)||{items:0,effort:0};stat.items++;stat.effort+=effort;result.set(key,stat);}
 return [...result].map(([assignee,s])=>({assignee,...s,capacity,utilization:capacity?s.effort/capacity:null})).sort((a,b)=>b.effort-a.effort||a.assignee.localeCompare(b.assignee));
}
export function pivotSummary(rows){
 const result=new Map();
 for(const row of rows){const key=row.group||'Unassigned',bucket=result.get(key)||{group:key,total:0,done:0,sum:0,numeric:0};bucket.total++;if(row.done)bucket.done++;if(typeof row.value==='number'&&Number.isFinite(row.value)){bucket.sum+=row.value;bucket.numeric++;}result.set(key,bucket);}
 return [...result.values()].sort((a,b)=>b.total-a.total||a.group.localeCompare(b.group));
}
export function mountConnectedBoards({main,nav,tree,go,make,button,appearance,pilotWorkspace}){
 const view=make('section','view os-v1-work os-v1-modern');view.id='os-v1-connected';main.append(view);
 const header=make('header','os-v1-board-header');header.append(make('div','os-v1-kicker','CONNECTED WORK MANAGEMENT'),make('h2','','Connected boards'),make('p','os-v1-note','Sign in with your account, or use your existing recovery token to set up a password. Local pilot records are kept separate.'));
 const form=make('form','os-v1-connect-form');
 const input=(label,type)=>{const wrap=make('label','os-v1-connect-label',label),el=make('input','input');el.type=type;el.required=true;el.autocomplete='off';el.setAttribute('aria-label',label);wrap.append(el);form.append(wrap);return el;};
 const workspace=input('Workspace ID','text'),dataset=input('Active dataset ID','text'),credential=input('Scoped access token','password');
 const connect=make('button','os-v1-primary','Connect');connect.type='submit';
 const keep=make('input');keep.type='checkbox';keep.checked=true;keep.setAttribute('aria-label','Keep me signed in');const keepLabel=make('label','os-v1-connect-label','Keep me signed in');keepLabel.prepend(keep);form.append(keepLabel,connect);
 const switchLogin=make('button','os-v1-secondary','Use email and password');switchLogin.type='button';form.append(switchLogin);
 const loginForm=make('form','os-v1-connect-form');loginForm.hidden=true;
 const email=make('input','input'),password=make('input','input');email.type='email';email.required=true;email.autocomplete='username';email.maxLength=254;email.setAttribute('aria-label','Account email');email.placeholder='Email';
 password.type='password';password.required=true;password.autocomplete='current-password';password.setAttribute('aria-label','Account password');password.placeholder='Password';
 const signIn=make('button','os-v1-primary','Sign in');signIn.type='submit';const useToken=make('button','os-v1-secondary','Use recovery token');useToken.type='button';
 const emailLabel=make('label','os-v1-connect-label','Email address'),passwordLabel=make('label','os-v1-connect-label','Password');emailLabel.append(email);passwordLabel.append(password);loginForm.append(emailLabel,passwordLabel,signIn,useToken,make('p','os-v1-note','First time? Use your existing recovery token, then set up your account from My profile.'));
 function loginMode(usePassword){credential.parentElement.hidden=usePassword;keepLabel.hidden=usePassword;connect.hidden=usePassword;switchLogin.hidden=usePassword;credential.required=!usePassword;loginForm.hidden=!usePassword;}
 switchLogin.addEventListener('click',()=>{loginMode(true);email.focus();});useToken.addEventListener('click',()=>{loginMode(false);credential.focus();});
 const accountEntry=make('section','os-v1-settings-panel');accountEntry.hidden=true;
 const entryActions=make('div','os-v1-controls');const inviteEntry=button('Accept invitation','os-v1-secondary',()=>showEntry('invite_accept')),recoveryEntry=button('Recover account','os-v1-secondary',()=>showEntry('recover'));entryActions.append(inviteEntry,recoveryEntry);
 const notice=make('p','os-v1-note');notice.setAttribute('role','status');
 const body=make('div','os-v1-connected-content');view.append(header,form,loginForm,entryActions,accountEntry,notice,body);
 body.addEventListener('pointerdown',e=>{for(const menu of body.querySelectorAll('.os-v2-board-options[open]'))if(!menu.contains(e.target))menu.open=false;});
 let api=null,homeApi=null,workspaceCatalog=null,ctx=null,active=null,snapshot=null,busy=false,sessionActive=false,epoch=0,mode='Table',query='',filter='',sort='Position',month=new Date().toISOString().slice(0,7);let drag=null,workRows=[],workMore=false;const chosen=new Set();let advancedBoard=null,advancedRules=[],advancedJoin='all',advancedSort=[];const resetAdvanced=()=>{advancedBoard=null;advancedRules=[];advancedJoin='all';advancedSort=[];};
 let panelMode='boards',profile=null,teams=[],templates=[],inbox=[],dashboards=[],dashboardData=null,directory=null,recycleRows=[],recycleMore=false,navData={favorites:[],recent:[]},searchTerm='',searchResults=null,pendingItem=null;const closedGroups=new Set(),closedItems=new Set();let selectedView=null,hiddenColumns=new Set(),pivotGroup='status',pivotNumeric='',capacityStart='',capacityEnd='',capacityPerDay=1,onlyMine=false,baselineColumnId='';let baselineHistory=null,selectedBaseline=null;let overviewFilter='all',overviewMine=false,overviewQuery='',programData=null,resourceData=null,dependencyData=null;
 const cloudMenu=make('div','os-v1-cloud-menu');cloudMenu.hidden=true;
 const localSandbox=make('details','os-v1-local-sandbox');localSandbox.hidden=true;localSandbox.append(make('summary','','Local sandbox · not synced'));
 const legacyGroup=make('details','os-v1-legacy-nav');legacyGroup.append(make('summary','','Local reference · not synced'));
 const legacyLabel=nav.querySelector('.os-v1-navlabel:last-of-type');if(legacyLabel){legacyLabel.after(legacyGroup);for(const b of [...nav.children].filter(x=>x.matches('button[data-view]')))legacyGroup.append(b);legacyLabel.hidden=true;}
 legacyGroup.open=true;
 const link=button('◈  Connected boards','nav',e=>{e.stopPropagation();panelMode='boards';go(view.id,'Connected boards');if(ctx)draw();});link.dataset.view=view.id;tree.append(link,cloudMenu,localSandbox);
 const openPanel=(mode)=>{go(view.id,mode==='my-work'?'My Work':mode==='programs'?'Programs and portfolios':mode==='resources'?'Resource planning':mode==='dependencies'?'Dependency planning':mode==='profile'?'My profile':mode==='teams'?'Teams':mode==='admin'?'Administration':mode==='home'?'Workspace home':mode==='favorites'?'Favorites':mode==='recent'?'Recent boards':mode==='search'?'Search workspace':mode==='templates'?'Templates':mode==='inbox'?'Inbox':mode==='dashboards'?'Dashboards':mode==='recycle'?'Recycle bin':'Connected boards');if(!api)return;run(async e=>{
   if(mode==='profile'){const p=await api('profile_read');if(e!==epoch)return;profile=p;}
   if(mode==='teams'){const rows=await api('team_list');const members=ctx.role==='owner'?await api('directory'):null;if(e!==epoch)return;teams=rows;directory=members;}
   if(mode==='admin'){if(ctx.role!=='owner')return;const members=await api('directory');if(e!==epoch)return;directory=members;}
   if(mode==='my-work'){panelMode='work-overview';overviewFilter='all';overviewMine=true;overviewQuery='';await loadWork(e);return;}
   if(mode==='dependencies'){if(ctx.role!=='owner')return;const result=await api('dependency_plan');if(e!==epoch)return;dependencyData=result;}
   if(mode==='resources'){if(ctx.role!=='owner')return;const result=await api('resource_plan_read');if(e!==epoch)return;resourceData=result;}
   if(mode==='programs'){if(ctx.role!=='owner')return;const result=await api('program_list');if(e!==epoch)return;programData=result;}
   if(mode==='dashboards'){const rows=await api('dashboard_list');if(e!==epoch)return;dashboards=rows;dashboardData=null;}
   if(mode==='recycle'){if(ctx.role!=='owner')return;const result=await api('recycle_list');if(e!==epoch)return;recycleRows=result.entries;recycleMore=result.has_more;}
   if(mode==='inbox'){const rows=await api('inbox_list');if(e!==epoch)return;inbox=rows;}
   if(mode==='templates'){if(ctx.role!=='owner')return;const rows=await api('template_list');if(e!==epoch)return;templates=rows;}
   if(['home','favorites','recent'].includes(mode)){const n=await api('navigation');if(e!==epoch)return;navData=n;}panelMode=mode;draw();
 });};
 function profilePayload(p,theme){return {display_name:p.display_name,job_title:p.job_title||'',theme:theme||p.theme||'system',avatar_jpeg:p.avatar_jpeg||null};}
 function setProfile(p){profile=p;if(p.saved)appearance.apply(p.theme);appearance.setProfile(p);}
 function enterCloud(){document.body.classList.add('os-v1-authenticated');legacyGroup.open=false;entryActions.hidden=true;accountEntry.hidden=true;accountEntry.replaceChildren();pilotWorkspace.hidden=false;localSandbox.hidden=false;localSandbox.append(pilotWorkspace);cloudMenu.hidden=false;header.hidden=true;
   appearance.setCallbacks({profile:()=>openPanel('profile'),theme:theme=>{if(!api||!profile)return;run(async e=>{await api('profile_save',null,profilePayload(profile,theme));if(e!==epoch)return;setProfile(await api('profile_read'));if(panelMode==='profile')draw();});}});
 }
 function leaveCloud(){clearPatchHistory();resetAdvanced();document.body.classList.remove('os-v1-authenticated');legacyGroup.open=true;localSandbox.before(pilotWorkspace);localSandbox.hidden=true;cloudMenu.hidden=true;cloudMenu.replaceChildren();header.hidden=false;appearance.setCallbacks();appearance.setProfile(null);profile=null;teams=[];templates=[];inbox=[];dashboards=[];dashboardData=null;directory=null;recycleRows=[];recycleMore=false;panelMode='boards';navData={favorites:[],recent:[]};searchTerm='';searchResults=null;pendingItem=null;overviewFilter='all';overviewMine=false;overviewQuery='';programData=null;resourceData=null;dependencyData=null;baselineHistory=null;selectedBaseline=null;closedFolders.clear();boardTreeQuery='';closedGroups.clear();closedItems.clear();selectedView=null;hiddenColumns.clear();}
 const closedFolders=new Set();let boardTreeQuery='';
 // History is deliberately transient and scoped to the current authenticated
 // board. It never stores cell values in localStorage or another workspace.
 let patchHistory={board:null,undo:[],redo:[]};
 function clearPatchHistory(){patchHistory={board:null,undo:[],redo:[]};}
 function commitPatch(cells,direction='new'){
  if(busy||!active||!snapshot?.editable)return;
  if(patchHistory.board!==active){clearPatchHistory();patchHistory.board=active;}
  const boardId=active,history=patchHistory,patch=cells.map(c=>({...c}));
  return run(async e=>{
   await api('patch_cells',boardId,{cells:patch});
   if(e!==epoch||active!==boardId||history!==patchHistory)return;
   if(direction==='undo'){history.undo.pop();history.redo.push(invertCellPatch(patch));}
   else if(direction==='redo'){history.redo.pop();history.undo.push(invertCellPatch(patch));}
   else{history.undo.push(invertCellPatch(patch));history.redo.length=0;}
   if(history.undo.length>10)history.undo.shift();
   if(history.redo.length>10)history.redo.shift();
   await refresh(e);
  });
 }
 const ask=(label,initial='')=>window.prompt(label,initial)?.trim()||null;
 function resetLocal(){leaveCloud();entryActions.hidden=false;accountEntry.hidden=true;accountEntry.replaceChildren();sessionActive=false;onlyMine=false;workRows=[];workMore=false;chosen.clear();mode='Table';query='';filter='';epoch++;api=null;homeApi=null;workspaceCatalog=null;ctx=null;active=null;snapshot=null;body.replaceChildren();form.hidden=false;credential.value='';password.value='';loginMode(false);notice.textContent='Disconnected.';}
 async function reset(){if(busy)return;if(sessionActive){try{await (homeApi||api)('auth_logout');}catch(err){notice.textContent='Could not sign out securely. Reconnect to the service and retry.';return;}}resetLocal();}
 async function run(fn){if(busy)return;const e=epoch;busy=true;appearance.setBusy(true);notice.textContent='Working…';try{await fn(e);if(e===epoch)notice.textContent='Connected · database-backed records';}catch(err){if(e===epoch)notice.textContent=err.message;}finally{busy=false;appearance.setBusy(false);}}
 async function loadWork(e,append=false){const after=append?workRows.at(-1):null;const page=await api('work_items',null,after?{after_board:after.board_id,after_item:after.id}:{});if(e!==epoch)return;workRows=append?[...workRows,...page.items]:page.items;workMore=page.has_more===true;mode='My Work';draw();}
 async function load(id,e,record=false){const s=await api('read',id);if(record){await api('record_open',null,{board_id:id});const n=await api('navigation');if(e!==epoch)return;navData=n;}if(e!==epoch)return;if(active!==id){clearPatchHistory();chosen.clear();query='';filter='';selectedView=null;hiddenColumns.clear();sort='Position';}active=id;snapshot=s;draw();}
 function openBoard(id,item=null){resetAdvanced();go(view.id,'Connected boards');run(async e=>{panelMode='boards';mode='Table';query='';filter='';selectedView=null;hiddenColumns.clear();sort='Position';pendingItem=item;await load(id,e,true);});}
 function favoriteBoard(id){run(async e=>{await api('set_favorite',null,{board_id:id,favorite:!navData.favorites.some(x=>x.id===id)});const n=await api('navigation');if(e!==epoch)return;navData=n;draw();});}
 async function refresh(e){const rows=await api('list');if(e!==epoch)return;ctx.boards=rows;const n=await api('navigation');if(e!==epoch)return;navData=n;if(active&&!rows.some(x=>x.id===active)){active=null;snapshot=null;}if(active)await load(active,e);else draw();if(mode==='My Work')await loadWork(e);}
 function mutate(op,payload={},id=active){return run(async e=>{await api(op,id,payload);if(e===epoch)await refresh(e);});}
 function renderNavigation(){
  const panel=make('section','os-v1-settings-panel os-v1-navigation-panel');
  const labels={home:'Workspace home',favorites:'Favorites',recent:'Recent boards',search:'Search workspace'};
  panel.append(make('h2','',labels[panelMode]));
  function links(title,rows){const section=make('section','os-v1-navigation-list');section.append(make('h3','',title));if(!rows.length)section.append(make('p','os-v1-note','No boards to display.'));for(const b of rows){const line=make('div','os-v1-navigation-row');line.append(button('▤ '+b.name,'os-v1-itemlink',()=>openBoard(b.id)),button(navData.favorites.some(x=>x.id===b.id)?'★':'☆','os-v1-favorite',()=>favoriteBoard(b.id)));section.append(line);}panel.append(section);}
  if(panelMode==='home'){panel.append(make('p','os-v1-note',ctx.workspace.name+' · '+ctx.boards.length+' accessible boards'));const shortcuts=make('div','os-v1-home-shortcuts');for(const [title,desc,key] of [['My Work','Items assigned to you','my-work'],['Inbox','Assignment notifications','inbox'],['Search workspace','Find boards and tasks','search'],['Dashboards','Shared reports','dashboards'],...(ctx.role==='owner'?[['Programs and portfolios','Program health and weekly reviews','programs'],['Resource planning','Availability and workload','resources']]:[])]){const tile=button(title,'os-v1-home-shortcut',()=>openPanel(key));tile.append(make('span','',desc));shortcuts.append(tile);}panel.append(shortcuts);links('Recently opened',navData.recent);links('Starred boards',navData.favorites);links('All accessible boards',ctx.boards);}
  if(panelMode==='favorites')links('Your starred boards',navData.favorites);
  if(panelMode==='recent')links('Your last 20 boards',navData.recent);
  if(panelMode==='search'){
   panel.append(make('p','os-v1-note','Search board and item names in your current active workspace. Only accessible records are returned.'));
   const form=make('form','os-v1-controls'),input=make('input','input os-v1-search');input.type='search';input.maxLength=120;input.required=true;input.value=searchTerm;input.setAttribute('aria-label','Workspace search query');
   const submit=make('button','os-v1-primary','Search');submit.type='submit';form.append(input,submit);panel.append(form);
   form.addEventListener('submit',ev=>{ev.preventDefault();const q=input.value.trim();if(!q)return;run(async e=>{const result=await api('workspace_search',null,{query:q});if(e!==epoch)return;searchTerm=q;searchResults=result;draw();});});
   if(searchResults){panel.append(make('p','os-v1-note',searchResults.results.length+' matching records'+(searchResults.has_more?' · refine query to see additional results':'')+'.'));for(const hit of searchResults.results){const row=make('div','os-v1-navigation-row');row.append(button(hit.title,'os-v1-itemlink',()=>openBoard(hit.board_id,hit.item_id)),make('span','os-v1-note',hit.kind==='board'?'Board':'Item · '+hit.board_name));panel.append(row);}}
  }body.append(panel);
 }
 function showAccount(panel){
  run(async e=>{const account=await (homeApi||api)('auth_account');if(e!==epoch)return;panel.querySelector('.os-v1-account-setup')?.remove();const setup=make('section','os-v1-account-setup');setup.append(make('h3','','Account sign-in'));
   if(account.email){setup.append(make('p','',account.email),make('p','os-v1-note','Your email and password are registered. Use them to sign in again when a session expires. Keep your original recovery token safe. You can also create a one-time offline recovery code below.'),button('Recovery settings','os-v1-secondary',()=>showRecovery(setup)));panel.append(setup);return;}
   setup.append(make('p','os-v1-note','Choose an email and a unique password of at least 12 characters (maximum 72 UTF-8 bytes). Your email is a login identifier, not yet a verified email address. Keep your recovery token safe.'));
   const form=make('form','os-v1-settings-form'),address=make('input','input'),secret=make('input','input'),confirm=make('input','input');address.type='email';address.required=true;address.maxLength=254;address.autocomplete='username';address.setAttribute('aria-label','New account email');for(const [el,label] of [[secret,'New account password'],[confirm,'Confirm new account password']]){el.type='password';el.required=true;el.minLength=12;el.autocomplete='new-password';el.setAttribute('aria-label',label);}
   const save=make('button','os-v1-primary','Set up account');save.type='submit';address.placeholder='Email address';secret.placeholder='At least 12 characters';confirm.placeholder='Repeat password';for(const [name,el] of [['Email address',address],['New password',secret],['Confirm password',confirm]]){const field=make('label','',name);field.append(el);form.append(field);}const show=make('input');show.type='checkbox';const showLabel=make('label','os-v1-controls','Show passwords');showLabel.prepend(show);show.addEventListener('change',()=>{secret.type=confirm.type=show.checked?'text':'password';});form.append(showLabel,save);form.addEventListener('submit',ev=>{ev.preventDefault();if(secret.value!==confirm.value||new TextEncoder().encode(secret.value).length>72){notice.textContent='Passwords must match and be no longer than 72 UTF-8 bytes.';return;}const p={email:address.value.trim(),password:secret.value};run(async e=>{await (homeApi||api)('auth_enroll',null,p);if(e!==epoch)return;secret.value=confirm.value='';const login=createBoardClient({workspaceId:workspace.value.trim(),datasetId:dataset.value.trim()});await login('auth_login',null,p);await enterAuthenticated(login,e,true);panelMode='profile';draw();});});setup.append(form);panel.append(setup);
  });
 }
 function renderProfile(){
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','My profile'),make('p','os-v1-note','Your workspace profile is private to your authenticated identity. Display name and title are visible in the authorized member directory.'));
  const avatarRow=make('div','os-v1-profile-photo'),photoPreview=make('div');let photo=profile?.avatar_jpeg||null;let reading=false;
  const updatePhoto=()=>{photoPreview.replaceChildren(makeProfileAvatar({...profile,avatar_jpeg:photo},make));};updatePhoto();avatarRow.append(photoPreview);
  const photoInput=make('input','input');photoInput.type='file';photoInput.accept='image/jpeg,image/png,image/webp';photoInput.setAttribute('aria-label','Profile picture');
  const imageNotice=make('span','os-v1-note','JPEG, PNG or WebP · resized locally to 128 × 128.');
  photoInput.addEventListener('change',async()=>{if(reading)return;reading=true;try{photo=await compressProfilePhoto(photoInput.files?.[0]);updatePhoto();imageNotice.textContent='Photo ready. Save profile to keep it.';}catch(err){imageNotice.textContent=err.message;}finally{reading=false;photoInput.value='';}});
  avatarRow.append(photoInput,button('Remove picture','os-v1-secondary',()=>{photo=null;updatePhoto();}));panel.append(avatarRow,imageNotice);
  const profileForm=make('form','os-v1-settings-form');
  function field(label,value,max){const wrap=make('label','',label),input=make('input','input');input.value=value;input.maxLength=max;input.setAttribute('aria-label',label);wrap.append(input);profileForm.append(wrap);return input;}
  const name=field('Display name',profile?.display_name||'',100),title=field('Job title',profile?.job_title||'',120);name.required=true;
  const label=make('label','','Theme preference');const theme=make('select','os-v1-select');theme.setAttribute('aria-label','Profile theme');
  for(const [v,n] of [['system','Follow system'],['light','Light'],['dark','Dark']]){const o=make('option','',n);o.value=v;theme.append(o);}theme.value=appearance.value;label.append(theme);profileForm.append(label);
  const save=make('button','os-v1-primary','Save profile');save.type='submit';profileForm.append(save);
  profileForm.addEventListener('submit',ev=>{ev.preventDefault();if(reading||!name.value.trim())return;const payload={display_name:name.value.trim(),job_title:title.value.trim(),theme:theme.value,avatar_jpeg:photo};
   run(async e=>{await api('profile_save',null,payload);const p=await api('profile_read');if(e!==epoch)return;setProfile(p);draw();});
  });panel.append(profileForm,button('Account sign-in settings','os-v1-secondary',()=>showAccount(panel)));body.append(panel);
 }
 function teamMutation(op,p){run(async e=>{await api(op,null,p);const result=await api('team_list');if(e!==epoch)return;teams=result;draw();});}
 function renderTeams(){
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Teams'),make('p','os-v1-note',ctx.role==='owner'?'Manage existing workspace members in organizational teams. Team membership does not grant additional data access.':'Teams you belong to.'));
  if(ctx.role==='owner')panel.append(button('+ New team','os-v1-primary',()=>{const name=ask('Team name');if(!name)return;const description=window.prompt('Team description','');if(description!==null)teamMutation('team_create',{name,description});}));
  if(!teams.length)panel.append(make('p','os-v1-note','No teams yet.'));
  for(const team of teams){
   const card=make('article','os-v1-team-card');const header=make('div','os-v1-controls');header.append(make('h3','',team.name),make('span','os-v1-note',team.members.length+' members'));card.append(header,make('p','',team.description||'No description'));
   for(const member of team.members){const row=make('div','os-v1-team-member');row.append(makeProfileAvatar(member,make),make('span','',member.display_name));
    if(ctx.role==='owner')row.append(button('Remove '+member.display_name,'os-v1-secondary',()=>{if(window.confirm('Remove this person from the team? Their workspace role remains unchanged.'))teamMutation('team_remove_member',{team_id:team.id,principal_id:member.principal_id});}));card.append(row);}
   if(ctx.role==='owner'){
    const available=(directory?.members||[]).filter(m=>!team.members.some(x=>x.principal_id===m.principal_id));const select=make('select','os-v1-select');select.setAttribute('aria-label','Add member to '+team.name);const empty=make('option','','Choose existing member');empty.value='';select.append(empty);for(const m of available){const o=make('option','',m.display_name+' · '+m.role);o.value=m.principal_id;select.append(o);}
    const tools=make('div','os-v1-controls');tools.append(select,button('Add member','os-v1-primary',()=>{if(select.value)teamMutation('team_add_member',{team_id:team.id,principal_id:select.value});}),button('Edit team','os-v1-secondary',()=>{const name=ask('Team name',team.name);if(!name)return;const description=window.prompt('Team description',team.description);if(description!==null)teamMutation('team_update',{team_id:team.id,name,description});}),button('Archive team','os-v1-secondary',()=>{if(window.confirm('Archive this team? Membership and access roles are preserved.'))teamMutation('team_archive',{team_id:team.id});}));card.append(tools);
   }panel.append(card);
  }body.append(panel);
 }
 function renderRecycle(){
  if(ctx.role!=='owner')return;
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Recycle bin'),make('p','os-v1-note','Recover boards and removed items from this active workspace. No permanent deletion. Entries recorded before this feature are not included. Restore a parent board or item first when required.'));
  if(!recycleRows.length)panel.append(make('p','os-v1-note','Recycle bin is empty.'));
  for(const row of recycleRows){const line=make('div','os-v1-navigation-row'),info=make('div');info.append(make('strong','',row.kind==='board'?row.board_name:row.item_name+' · '+row.board_name),make('p','os-v1-note',(row.kind==='board'?'Board':'Item')+' · '+new Date(row.archived_at).toLocaleString()+' · '+row.archived_by));line.append(info);
   if(row.restorable)line.append(button('Restore '+(row.kind==='board'?row.board_name:row.item_name),'os-v1-primary',()=>{if(!window.confirm('Restore this record to its original location and visibility?'))return;run(async e=>{await api('recycle_restore',null,{recycle_id:row.id});const result=await api('recycle_list');if(e!==epoch)return;recycleRows=result.entries;recycleMore=result.has_more;await refresh(e);});}));
   else line.append(make('span','os-v1-note','Restore parent first or record unavailable'));panel.append(line);}
  if(recycleMore)panel.append(button('Load more','os-v1-secondary',()=>run(async e=>{const last=recycleRows.at(-1),result=await api('recycle_list',null,{after_time:last.archived_at,after_id:last.id});if(e!==epoch)return;recycleRows.push(...result.entries);recycleMore=result.has_more;draw();})));body.append(panel);
 }
 function renderAdmin(){
  if(ctx.role!=='owner')return;
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Administration'),make('p','os-v1-note','Workspace administration · owner access'),make('h3','','Member directory'),make('p','os-v1-note',(directory?.total||0)+' existing members. Existing editor and viewer roles can be changed. Owner roles are protected. Invitations are managed from your organization’s home workspace.'));
  const wrap=make('div','table-wrap');const table=make('table','os-v1-table');const th=make('thead'),tr=make('tr');for(const n of ['Name','Job title','Workspace role'])tr.append(make('th','',n));th.append(tr);table.append(th);const tb=make('tbody');for(const m of directory?.members||[]){const row=make('tr');row.append(make('td','',m.display_name),make('td','',m.job_title||'—'));const roleCell=make('td');if(m.role==='owner')roleCell.textContent='owner · protected';else{const chooser=make('select','os-v1-select');chooser.setAttribute('aria-label','Workspace role for '+m.display_name);for(const role of ['editor','viewer']){const o=make('option','',role);o.value=role;chooser.append(o);}chooser.value=m.role;roleCell.append(chooser,button('Save role','os-v1-secondary',()=>{if(chooser.value===m.role)return;if(!window.confirm('Change workspace role for '+m.display_name+'? Board-level permissions still apply.'))return;run(async e=>{await api('set_member_role',null,{principal_id:m.principal_id,role:chooser.value});const next=await api('directory');if(e!==epoch)return;directory=next;draw();});}));}row.append(roleCell);tb.append(row);}table.append(tb);wrap.append(table);panel.append(wrap,button('Manage teams','os-v1-primary',()=>openPanel('teams')));
  if(workspaceCatalog?.workspaces?.some(s=>s.home&&s.id===ctx.workspace.id&&s.role==='owner'))panel.append(button('Manage invitations','os-v1-secondary',()=>showInvitations(panel)),button('Manage linked workspace access','os-v1-secondary',()=>showWorkspaceGrants(panel)));
  body.append(panel);
 }
 function showWorkspaceGrants(panel){
  panel.querySelector('.os-v1-grant-panel')?.remove();const section=make('section','os-v1-settings-panel os-v1-grant-panel');section.append(make('h3','','Linked workspace access'),make('p','os-v1-note','Grant an existing home member viewer/editor access to a linked workspace you own. Home viewers cannot be granted editor access here. Private board access remains separate. Existing owner roles are protected. Suspend or resume existing linked access with an audited reason; historical records remain stored. No new accounts, invitations or credentials are created.'));
  const target=make('select','os-v1-select');target.setAttribute('aria-label','Grant access to workspace');const spaces=workspaceCatalog.workspaces.filter(x=>!x.home&&x.role==='owner');for(const x of spaces){const o=make('option','',x.name);o.value=x.id;target.append(o);}section.append(target);
  const results=make('div');section.append(results);
  const load=()=>run(async e=>{const workspace_id=target.value;const data=await homeApi('workspace_grant_candidates',null,{workspace_id});if(e!==epoch||!section.isConnected||target.value!==workspace_id)return;paint(data,workspace_id);});
  function paint(data,workspace_id){results.replaceChildren();if(data.truncated)results.append(make('p','os-v1-note','Showing the first 250 home members.'));
   for(const m of data.members){const row=make('div','os-v1-navigation-row');row.append(make('span','',m.name+' · home '+m.home_role));if(m.workspace_role){row.append(make('span','os-v1-note',m.suspended?'Suspended access: '+m.workspace_role:'Existing access: '+m.workspace_role));if(m.workspace_role!=='owner')row.append(button((m.suspended?'Resume':'Suspend')+' access for '+m.name,'os-v1-secondary',()=>{const reason=ask((m.suspended?'Resume':'Suspend')+' workspace access: reason');if(!reason||!window.confirm('Change access for '+m.name+'? Historical assignments remain stored.'))return;run(async e=>{await homeApi('workspace_member_suspend',null,{workspace_id,principal_id:m.principal_id,suspended:!m.suspended,reason});const next=await homeApi('workspace_grant_candidates',null,{workspace_id});if(e===epoch&&section.isConnected&&target.value===workspace_id)paint(next,workspace_id);});}));}else{const role=make('select','os-v1-select');role.setAttribute('aria-label','Linked role for '+m.name);for(const r of (m.home_role==='viewer'?['viewer']:['viewer','editor'])){const o=make('option','',r);o.value=r;role.append(o);}row.append(role,button('Grant access to '+m.name,'os-v1-secondary',()=>{if(!window.confirm('Grant '+m.name+' '+role.value+' access to this linked workspace? Workspace-visible boards will become accessible.'))return;run(async e=>{await homeApi('workspace_member_grant',null,{workspace_id,principal_id:m.principal_id,role:role.value});const data=await homeApi('workspace_grant_candidates',null,{workspace_id});if(e===epoch&&section.isConnected&&target.value===workspace_id)paint(data,workspace_id);});}));}results.append(row);}
  }
  if(!spaces.length){section.append(make('p','os-v1-note','No linked workspaces you own.'));target.disabled=true;}else{section.append(button('Load workspace members','os-v1-secondary',load));target.addEventListener('change',()=>{results.replaceChildren();load();});}
  panel.append(section);
 }
 function displayOneTimeCode(panel,title,value,description){
  panel.querySelector('.os-v1-code-once')?.remove();const box=make('section','os-v1-code-once os-v1-settings-panel');box.append(make('h3','',title),make('p','os-v1-note',description));const field=make('input','input');field.type='text';field.readOnly=true;field.value=value;field.setAttribute('aria-label',title);box.append(field,button('Copy code','os-v1-secondary',async()=>{try{await navigator.clipboard.writeText(field.value);notice.textContent='Code copied. Store or share securely.';}catch{field.select();notice.textContent='Copy the selected code manually.';}}),button('Close code','os-v1-secondary',()=>{field.value='';box.remove();}));panel.append(box);
 }
 function labeledField(form,title,type,auto,max=254){const label=make('label','',title),el=make('input','input');el.type=type;el.required=true;el.maxLength=max;el.autocomplete=auto;el.setAttribute('aria-label',title);label.append(el);form.append(label);return el;}
 function passwordPair(form){const p=labeledField(form,'New password','password','new-password',72),q=labeledField(form,'Confirm password','password','new-password',72);p.minLength=q.minLength=12;return [p,q];}
 function validPair(p,q){if(p.value!==q.value||new TextEncoder().encode(p.value).length>72||new TextEncoder().encode(p.value).length<12){notice.textContent='Passwords must match and contain 12–72 UTF-8 bytes.';return false;}return true;}
 function showInvitations(panel){
  run(async e=>{const state=await homeApi('account_invite_list');if(e!==epoch)return;
   panel.querySelector('.os-v1-invite-panel')?.remove();const section=make('section','os-v1-invite-panel');section.append(make('h3','','Invitations'),make('p','os-v1-note','Create a one-time invitation valid for 48 hours. Share it directly with the intended recipient through a secure channel. Invited members can access workspace-visible home boards according to their role; private boards remain restricted. No email is sent automatically.'));
   const form=make('form','os-v1-settings-form'),address=labeledField(form,'Invite email','email','off'),role=make('select','os-v1-select');role.setAttribute('aria-label','Invitation role');for(const r of ['viewer','editor']){const o=make('option','',r);o.value=r;role.append(o);}const roleLabel=make('label','','Workspace role');roleLabel.append(role);form.append(roleLabel);const submit=make('button','os-v1-primary','Create invitation');submit.type='submit';form.append(submit);
   const listing=make('div');function paint(rows){listing.replaceChildren();if(!rows.length)listing.append(make('p','os-v1-note','No invitations.'));for(const row of rows){const line=make('div','os-v1-navigation-row');line.append(make('span','',row.email+' · '+row.role),make('span','os-v1-note',row.status+' · '+new Date(row.expires_at).toLocaleString()));if(row.status==='pending')line.append(button('Revoke invitation','os-v1-secondary',()=>{if(!window.confirm('Revoke this unaccepted invitation?'))return;run(async e=>{await homeApi('account_invite_revoke',null,{id:row.id});const next=await homeApi('account_invite_list');if(e===epoch)paint(next.invitations);});}));listing.append(line);}}
   paint(state.invitations);form.addEventListener('submit',ev=>{ev.preventDefault();if(!window.confirm('Allow this recipient to join the home workspace as '+role.value+'?'))return;run(async e=>{const result=await homeApi('account_invite_create',null,{email:address.value.trim(),role:role.value});if(e!==epoch)return;address.value='';displayOneTimeCode(section,'Invitation code',result.code,'This code is displayed once. Send it privately with the OS website address and the invited email.');const next=await homeApi('account_invite_list');if(e===epoch)paint(next.invitations);});});section.append(form,listing);panel.append(section);
  });
 }
 function showEntry(action){
  accountEntry.hidden=false;accountEntry.replaceChildren();const invite=action==='invite_accept';accountEntry.append(make('h3','',invite?'Accept invitation':'Recover account'),make('p','os-v1-note',invite?'Use the invited email address and the one-time code provided by your administrator.':'Use your saved one-time recovery code. This resets the password and signs out other sessions.'));
  const form=make('form','os-v1-settings-form'),address=labeledField(form,'Account email for '+(invite?'invitation':'recovery'),'email','username'),code=labeledField(form,invite?'Invitation code':'Recovery code','password','off',43);code.minLength=43;
  const name=invite?labeledField(form,'Display name','text','name',100):null;const [p,q]=passwordPair(form);const submit=make('button','os-v1-primary',invite?'Join workspace':'Reset password');submit.type='submit';form.append(submit,button('Cancel','os-v1-secondary',()=>{accountEntry.hidden=true;accountEntry.replaceChildren();}));form.addEventListener('submit',ev=>{ev.preventDefault();if(!validPair(p,q))return;run(async e=>{await configureScope();const candidate=createBoardClient({workspaceId:workspace.value.trim(),datasetId:dataset.value.trim()});const details={email:address.value.trim(),code:code.value.trim(),password:p.value,...(name?{name:name.value.trim()}:{})};await candidate('account_'+action,null,details);if(e!==epoch)return;code.value=p.value=q.value='';await candidate('auth_login',null,{email:details.email,password:details.password});await enterAuthenticated(candidate,e,true);});});accountEntry.append(form);
 }
 function showRecovery(setup){
  run(async e=>{const state=await (homeApi||api)('account_recovery_status');if(e!==epoch)return;setup.querySelector('.os-v1-recovery-panel')?.remove();const panel=make('section','os-v1-recovery-panel');panel.append(make('h3','','Offline recovery'),make('p','os-v1-note',state.active?'A recovery code is active. Creating a new one invalidates the previous code.':'No active recovery code. Generate one and store it securely offline. It is single-use and expires after 365 days.'));const form=make('form','os-v1-settings-form'),p=labeledField(form,'Current password','password','current-password',72);const save=make('button','os-v1-primary','Generate recovery code');save.type='submit';form.append(save);form.addEventListener('submit',ev=>{ev.preventDefault();if(!window.confirm('Generate a new recovery code and invalidate any previous code?'))return;run(async e=>{const result=await (homeApi||api)('account_recovery_create',null,{password:p.value});p.value='';if(e!==epoch)return;displayOneTimeCode(panel,'Recovery code',result.code,'Save this once in your password manager or offline. Do not send it to anyone.');});});panel.append(form,button('Revoke recovery code','os-v1-secondary',()=>{if(!window.confirm('Invalidate your existing recovery code?'))return;run(async e=>{await (homeApi||api)('account_recovery_revoke');if(e===epoch){panel.querySelector('.os-v1-code-once')?.remove();panel.append(make('p','','Recovery code revoked.'));}});}));setup.append(panel);});
 }
 function renderDependencyPlanner(){
  const data=dependencyData,panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Dependency planning'),make('p','os-v1-note','Workspace owner planning across project boards. Finish-to-start, calendar-day forward shifts, preserving saved Timeline duration. Preview before applying; no resource leveling or automatic background edits. Completed tasks and missing timelines block conflicting changes. Limits: 500 tasks, 2,000 edges, 100 shifts.'));
  panel.append(button('Refresh schedule preview','os-v1-secondary',()=>openPanel('dependencies')));
  if(!data){body.append(panel);return;}
  const tasks=data.tasks||[],edges=data.edges||[],key=t=>t.board_id+':'+t.id,byId=new Map(tasks.map(t=>[key(t),t])),label=t=>t?t.board_name+' / '+t.name:'Inactive endpoint';
  const reload=async(e,op,payload)=>{await api(op,null,payload);const result=await api('dependency_plan');if(e!==epoch)return;dependencyData=result;draw();};
  const form=make('form','os-v1-settings-form'),target=make('select','os-v1-select'),pred=make('select','os-v1-select');target.setAttribute('aria-label','Dependent task');pred.setAttribute('aria-label','Predecessor task');for(const f of [target,pred]){for(const t of tasks){const o=make('option','',label(t));o.value=key(t);f.append(o);}}form.append(make('p','','Dependent task'),target,make('p','','Must finish after'),pred);const add=make('button','os-v1-primary','Add cross-project dependency');add.type='submit';add.disabled=tasks.length<2;form.append(add);form.addEventListener('submit',ev=>{ev.preventDefault();const t=byId.get(target.value),p=byId.get(pred.value);if(!t||!p||t.board_id===p.board_id){notice.textContent='Select tasks on different boards.';return;}run(e=>reload(e,'cross_dependency_add',{board_id:t.board_id,item_id:t.id,predecessor_board_id:p.board_id,predecessor_id:p.id}));});panel.append(form,make('h3','','Cross-project dependencies'));
  for(const x of edges.filter(x=>x.board_id!==x.predecessor_board_id)){const row=make('div','os-v1-navigation-row');row.append(make('span','',label(byId.get(x.predecessor_board_id+':'+x.predecessor_id))+' → '+label(byId.get(x.board_id+':'+x.item_id))),button('Remove dependency','os-v1-secondary',()=>{if(window.confirm('Remove this dependency?'))run(e=>reload(e,'cross_dependency_remove',x));}));panel.append(row);}
  if(!data.ok){panel.append(make('p','os-v1-schedule-conflict',data.reason));for(const x of data.issues||[])panel.append(make('p','os-v1-note',label(byId.get(x.edge.board_id+':'+x.edge.item_id))+' · '+x.reason));}
  else{panel.append(make('h3','','Rescheduling preview'),make('p','os-v1-note',data.changes.length+' tasks would move forward. No dates have changed.'));for(const x of data.changes){const row=make('div','os-v1-navigation-row');row.append(button(x.board_name+' / '+x.name,'os-v1-itemlink',()=>openBoard(x.board_id,x.item_id)),make('span','',x.before.start+'–'+x.before.end+' → '+x.after.start+'–'+x.after.end));panel.append(row);}if(data.changes.length)panel.append(button('Apply reviewed shifts','os-v1-primary',()=>{if(window.confirm('Apply all previewed date shifts atomically? A changed plan will be rejected.'))run(e=>reload(e,'dependency_apply',{fingerprint:data.fingerprint}));}));}
  body.append(panel);
 }
 function renderResourcePlanner(){
  const data=resourceData,panel=make('section','os-v1-settings-panel os-v1-resource-planner');panel.append(make('h2','','Resource calendars and capacity'),make('p','os-v1-note','Owner-only workspace-wide forecast. Set actual available minutes by weekday and date exceptions. Tasks use a Member column (Assigned member preferred), a planned Timeline or Start date/Due date, and a Time tracking column named Estimated effort. Done is excluded. Team/free-text assignments are not allocated. Estimates are spread evenly over available workdays in the task’s full interval, not inferred from time logged. No automatic rescheduling.'));
  if(!data){body.append(panel);return;}if(data.has_more||data.members_truncated)panel.append(make('p','os-v1-schedule-conflict','Partial coverage: endpoint limit is 1,000 tasks and 250 member names. Do not treat this as a complete capacity report.'));
  const form=make('form','os-v1-settings-form'),member=make('select','os-v1-select');member.setAttribute('aria-label','Resource calendar member');for(const m of data.members){const o=make('option','',m.name);o.value=m.principal_id;member.append(o);}form.append(member);
  const fields=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'].map(day=>{const el=labeledField(form,day+' available minutes','number','off',4);el.min=0;el.max=1440;el.step=1;el.required=true;return el;});
  const overrides=make('textarea','input');overrides.setAttribute('aria-label','Date availability overrides');overrides.placeholder='YYYY-MM-DD, minutes (one per line)';form.append(make('p','os-v1-note','Enter dates and available minutes, e.g. 2026-12-25, 0 for a day off.'),overrides);
  const save=make('button','os-v1-primary','Save resource calendar');save.type='submit';form.append(save);
  let revision=0;function populate(){const c=data.calendars.find(x=>x.principal_id===member.value);revision=c?.revision||0;fields.forEach((el,i)=>el.value=c?String(c.weekly_minutes[i]):'');overrides.value=c?Object.entries(c.date_overrides).map(([d,m])=>d+', '+m).join('\n'):'';}
  member.addEventListener('change',populate);populate();form.addEventListener('submit',ev=>{ev.preventDefault();const weekly_minutes=fields.map(f=>Number(f.value)),date_overrides={};
   if(fields.some(f=>f.value==='')||weekly_minutes.some(n=>!Number.isInteger(n)||n<0||n>1440)){notice.textContent='Enter all seven weekday capacities (0–1440 minutes).';return;}
   for(const line of overrides.value.split(/\n/).filter(x=>x.trim())){const m=/^\s*(\d{4}-\d{2}-\d{2})\s*,\s*(\d{1,4})\s*$/.exec(line);if(!m||Number(m[2])>1440||Object.hasOwn(date_overrides,m[1])){notice.textContent='Invalid or duplicate date override.';return;}date_overrides[m[1]]=Number(m[2]);}
   run(async e=>{await api('resource_calendar_save',null,{principal_id:member.value,weekly_minutes,date_overrides,revision});const result=await api('resource_plan_read');if(e!==epoch)return;resourceData=result;draw();});});
  panel.append(make('h3','','Individual calendars'),form,button('Refresh resource data','os-v1-secondary',()=>openPanel('resources')));
  const plan=make('form','os-v1-controls'),start=make('input','input'),end=make('input','input');start.type=end.type='date';start.required=end.required=true;start.setAttribute('aria-label','Resource forecast start');end.setAttribute('aria-label','Resource forecast end');start.value=new Date().toISOString().slice(0,10);end.value=new Date(Date.parse(start.value)+6*PLAN_DAY).toISOString().slice(0,10);const apply=make('button','os-v1-primary','Calculate resource forecast');apply.type='submit';plan.append(start,end,apply);const report=make('div');panel.append(make('h3','','Capacity forecast'),plan,report);
  const names=new Map(data.members.map(m=>[m.principal_id,m.name]));
  function calculate(){let result;try{result=resourceCapacityPlan(data.tasks,data.calendars,start.value,end.value);}catch(err){notice.textContent=err.message;return;}report.replaceChildren();
   const hrs=n=>(n/60).toLocaleString(undefined,{maximumFractionDigits:2})+' h';
   for(const r of result.members){const card=make('div','os-v1-team-card');card.append(make('h4','',names.get(r.principal_id)||r.principal_id),make('p','',r.items+' scheduled tasks · '+hrs(r.demand)+' / '+hrs(r.capacity)+' available'),make('p',r.overbookedDays?'os-v1-schedule-conflict':'os-v1-note',r.overbookedDays+' overbooked days · peak overload '+hrs(r.peakOverload)));const detail=make('details');detail.append(make('summary','','Daily load'));for(const [d,x] of Object.entries(r.days))detail.append(make('p',x.demand>x.available?'os-v1-schedule-conflict':'os-v1-note',d+' · '+hrs(x.demand)+' / '+hrs(x.available)));card.append(detail);report.append(card);}
   report.append(make('h4','','Unplanned work · '+result.issues.length));for(const i of result.issues.slice(0,200)){const line=make('div','os-v1-navigation-row');line.append(button(i.name,'os-v1-itemlink',()=>openBoard(i.board_id,i.id)),make('span','',i.board_name+' · '+i.reason));report.append(line);}if(result.issues.length>200)report.append(make('p','os-v1-note','Showing the first 200 issues.'));if(!result.members.length)report.append(make('p','os-v1-note','No saved resource calendars. Missing availability is not zero capacity.'));}
  plan.addEventListener('submit',ev=>{ev.preventDefault();calculate();});calculate();body.append(panel);
 }
 function renderPrograms(){
  const data=programData,panel=make('section','os-v1-settings-panel os-v1-programs');panel.append(make('h2','','Programs and portfolios'),make('p','os-v1-note','Owner-only workspace planning. Existing boards are project records; each belongs to at most one program. Rollups count live items, not weighted progress or verified milestone completion. Archived boards excluded. Weekly reviews are append-only.'));
  if(!data){body.append(panel);return;}
  const reload=async(e,op,payload)=>{await api(op,null,payload);const result=await api('program_list');if(e!==epoch)return;programData=result;draw();};
  const formPanel=make('div');panel.append(formPanel);
  const editPortfolio=p=>{formPanel.replaceChildren();const form=make('form','os-v1-settings-form');const name=labeledField(form,'Portfolio name','text','off',120);name.value=p?.name||'';name.required=true;const save=make('button','os-v1-primary','Save portfolio');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>formPanel.replaceChildren()));form.addEventListener('submit',ev=>{ev.preventDefault();run(e=>reload(e,'portfolio_save',{name:name.value.trim(),...(p?{id:p.id,revision:p.revision}:{})}));});formPanel.append(form);};
  const editProgram=(portfolio,p)=>{formPanel.replaceChildren();const form=make('form','os-v1-settings-form'),name=labeledField(form,'Program name','text','off',120),objective=labeledField(form,'Program objective','text','off',2000);name.required=true;name.value=p?.name||'';objective.value=p?.objective||'';
   const priority=make('select','os-v1-select');priority.setAttribute('aria-label','Program priority');for(const v of ['P0','P1','P2','P3']){const opt=make('option','',v);opt.value=v;priority.append(opt);}priority.value=p?.priority||'P1';form.append(priority);
   const portfolioField=make('select','os-v1-select');portfolioField.setAttribute('aria-label','Program portfolio');for(const x of data.portfolios){const opt=make('option','',x.name);opt.value=x.id;portfolioField.append(opt);}portfolioField.value=portfolio.id;form.append(portfolioField,make('p','os-v1-note','Select active project boards. Unchecking a board detaches its association only. Archived links are removed on save.'));
   const used=new Set(data.programs.filter(x=>x.id!==p?.id).flatMap(x=>x.projects.map(b=>b.board_id))),selected=new Set(p?.projects.map(b=>b.board_id)||[]),choices=[];
   for(const b of data.available_boards){const check=make('input');check.type='checkbox';check.checked=selected.has(b.id);check.disabled=used.has(b.id);check.setAttribute('aria-label','Program project '+b.name);const label=make('label','os-v1-controls',b.name+(check.disabled?' (another program)':''));label.prepend(check);choices.push({check,id:b.id});form.append(label);}
   const save=make('button','os-v1-primary','Save program');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>formPanel.replaceChildren()));form.addEventListener('submit',ev=>{ev.preventDefault();const board_ids=choices.filter(x=>x.check.checked&&!x.check.disabled).map(x=>x.id);run(e=>reload(e,'program_save',{portfolio_id:portfolioField.value,name:name.value.trim(),objective:objective.value.trim(),priority:priority.value,board_ids,...(p?{id:p.id,revision:p.revision}:{})}));});formPanel.append(form);};
  const review=p=>{formPanel.replaceChildren();const form=make('form','os-v1-settings-form'),week=labeledField(form,'Week ending (Sunday)','date','off',10),health=make('select','os-v1-select');week.required=true;health.setAttribute('aria-label','Reviewed program health');for(const v of ['not_assessed','on_track','at_risk','off_track']){const opt=make('option','',v.replaceAll('_',' '));opt.value=v;health.append(opt);}form.append(health);
   const field=label=>{const f=make('textarea','input');f.setAttribute('aria-label',label);f.placeholder=label;f.maxLength=3000;f.required=true;form.append(f);return f;};const summary=field('Weekly review summary'),slippage=field('Schedule slippage'),commitments=field('Next commitments');
   const save=make('button','os-v1-primary','Record weekly review');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>formPanel.replaceChildren()));form.addEventListener('submit',ev=>{ev.preventDefault();run(e=>reload(e,'program_review_add',{id:p.id,week_ending:week.value,health:health.value,summary:summary.value,slippage:slippage.value,commitments:commitments.value}));});formPanel.append(form);};
  panel.append(button('+ Portfolio','os-v1-primary',()=>editPortfolio(null)),button('Refresh programs','os-v1-secondary',()=>openPanel('programs')));
  if(!data.portfolios.length)panel.append(make('p','os-v1-note','No portfolios yet.'));
  for(const portfolio of data.portfolios){const section=make('section','os-v1-settings-panel'),children=data.programs.filter(p=>p.portfolio_id===portfolio.id),totals=children.reduce((a,p)=>({total:a.total+Number(p.total),done:a.done+Number(p.done),blocked:a.blocked+Number(p.blocked)}),{total:0,done:0,blocked:0});section.append(make('h3','',portfolio.name),make('p','os-v1-note',children.length+' programs · '+totals.total+' items · '+totals.done+' Done · '+totals.blocked+' Stuck'),button('+ Program','os-v1-primary',()=>editProgram(portfolio,null)),button('Edit portfolio','os-v1-secondary',()=>editPortfolio(portfolio)));
   if(!children.length)section.append(button('Archive portfolio','os-v1-secondary',()=>{if(window.confirm('Archive empty portfolio?'))run(e=>reload(e,'portfolio_archive',{id:portfolio.id,revision:portfolio.revision}));}));
   for(const p of children){const card=make('article','os-v1-team-card');card.append(make('h4','',p.priority+' · '+p.name),make('p','',p.objective||'No objective recorded'),make('p','os-v1-note',p.total+' items · '+p.done+' Done · '+p.blocked+' Stuck · '+(Number(p.total)?Math.round(Number(p.done)/Number(p.total)*100)+'% done':'No items')),button('Edit program','os-v1-secondary',()=>editProgram(portfolio,p)),button('+ Weekly review','os-v1-secondary',()=>review(p)),button('Archive program','os-v1-secondary',()=>{if(window.confirm('Archive program and release board associations? Board data and review history remain stored.'))run(e=>reload(e,'program_archive',{id:p.id,revision:p.revision}));}));
    for(const b of p.projects){const row=make('div','os-v1-navigation-row');row.append(b.archived?make('span','',b.name+' (archived)'):button(b.name,'os-v1-itemlink',()=>openBoard(b.board_id)),make('span','os-v1-note',b.total+' items · '+b.done+' Done · '+b.blocked+' Stuck'));card.append(row);}
    const history=make('details');history.append(make('summary','','Weekly reviews · latest '+p.reviews.length));for(const r of p.reviews){const row=make('div','os-v1-team-card');row.append(make('strong','',r.week_ending+' · '+r.health.replaceAll('_',' ')),make('p','',r.summary),make('p','','Slippage: '+r.slippage),make('p','','Commitments: '+r.commitments),make('p','os-v1-note',r.recorded_by+' · '+new Date(r.recorded_at).toLocaleString()));history.append(row);}card.append(history);section.append(card);
   }panel.append(section);
  }body.append(panel);
 }
 function renderDashboards(){
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Shared dashboards'),make('p','os-v1-note','Live counts from selected boards. A dashboard is visible only if you can read every selected board. Completion and blocked counts use the primary Status column’s Done and Stuck labels.'));
  if(ctx.role==='owner')panel.append(button('+ Dashboard','os-v1-primary',()=>{
   panel.querySelector('.os-v1-dashboard-builder')?.remove();const form=make('form','os-v1-settings-form os-v1-dashboard-builder'),title=make('input','input');title.required=true;title.maxLength=100;title.placeholder='Dashboard name';title.setAttribute('aria-label','Dashboard name');form.append(title);
   const choices=[];for(const b of ctx.boards||[]){const check=make('input');check.type='checkbox';check.setAttribute('aria-label','Include board '+b.name);const label=make('label','',b.name);label.prepend(check);form.append(label);choices.push({check,id:b.id});}
   const save=make('button','os-v1-primary','Create dashboard');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>form.remove()));form.addEventListener('submit',ev=>{ev.preventDefault();const board_ids=choices.filter(x=>x.check.checked).map(x=>x.id);if(!board_ids.length||board_ids.length>20){notice.textContent='Select 1–20 boards';return;}if(!window.confirm('Share this dashboard with members who can access every selected board?'))return;run(async e=>{const result=await api('dashboard_create',null,{name:title.value.trim(),board_ids});const rows=await api('dashboard_list');const data=await api('dashboard_read',null,{dashboard_id:result.id});if(e!==epoch)return;dashboards=rows;dashboardData=data;draw();});});panel.append(form);
  }));
  if(!dashboards.length)panel.append(make('p','os-v1-note','No accessible dashboards.'));
  for(const dash of dashboards){const row=make('div','os-v1-navigation-row');row.append(button(dash.name,'os-v1-itemlink',()=>run(async e=>{const data=await api('dashboard_read',null,{dashboard_id:dash.id});if(e!==epoch)return;dashboardData=data;draw();})),make('span','os-v1-note',dash.board_count+' boards'));if(ctx.role==='owner')row.append(button('Archive dashboard','os-v1-secondary',()=>{if(!window.confirm('Archive this dashboard? Board data remains unchanged.'))return;run(async e=>{await api('dashboard_archive',null,{dashboard_id:dash.id});const rows=await api('dashboard_list');if(e!==epoch)return;dashboards=rows;dashboardData=null;draw();});}));panel.append(row);}
  if(dashboardData){const data=dashboardData,section=make('section','os-v1-dashboard-summary');section.append(make('h3','',data.name),make('p','os-v1-note','Live totals at last refresh'),button('Refresh dashboard','os-v1-secondary',()=>run(async e=>{const value=await api('dashboard_read',null,{dashboard_id:data.id});if(e!==epoch)return;dashboardData=value;draw();})));
   const labels={total:'Total items',done:'Done',stuck:'Stuck',completion:'Completion',remaining:'Remaining',boards:'Board breakdown',progress:'Completion by board'},defaults=['total','done','stuck','completion','boards'],widgets=Array.isArray(data.widgets)?data.widgets:defaults;
   if(ctx.role==='owner')section.append(button('Customize dashboard','os-v1-secondary',()=>{
    section.querySelector('.os-v1-layout-editor')?.remove();const form=make('form','os-v1-settings-form os-v1-layout-editor');let order=[...widgets];const list=make('div');
    function redraw(){list.replaceChildren();for(const [id,label] of Object.entries(labels)){const row=make('div','os-v1-controls'),check=make('input');check.type='checkbox';check.checked=order.includes(id);check.setAttribute('aria-label','Show widget '+label);check.addEventListener('change',()=>{order=check.checked?[...order,id]:order.filter(x=>x!==id);redraw();});row.append(check,make('span','',label));list.append(row);}const sequence=make('div');for(const [index,id] of order.entries()){const row=make('div','os-v1-controls');row.append(make('span','',(index+1)+'. '+labels[id]));const move=delta=>{const j=index+delta;if(j<0||j>=order.length)return;[order[index],order[j]]=[order[j],order[index]];redraw();};const up=button('↑','os-v1-secondary',()=>move(-1)),down=button('↓','os-v1-secondary',()=>move(1));up.setAttribute('aria-label','Move widget '+labels[id]+' up');down.setAttribute('aria-label','Move widget '+labels[id]+' down');up.disabled=index===0;down.disabled=index===order.length-1;row.append(up,down);sequence.append(row);}list.append(make('h4','','Display order'),sequence);}
    redraw();const save=make('button','os-v1-primary','Save dashboard layout');save.type='submit';form.append(make('p','os-v1-note','Choose and order widgets. Board access and source records remain unchanged.'),list,save,button('Cancel','os-v1-secondary',()=>form.remove()));form.addEventListener('submit',ev=>{ev.preventDefault();if(!order.length){notice.textContent='Select at least one widget';return;}run(async e=>{await api('dashboard_layout_save',null,{dashboard_id:data.id,revision:data.revision,widgets:order});const next=await api('dashboard_read',null,{dashboard_id:data.id});if(e!==epoch)return;dashboardData=next;draw();});});section.append(form);
   }));
   const metrics=make('div','os-v1-dashboard-metrics'),counts={total:data.total,done:data.done,stuck:data.stuck,completion:data.total?Math.round(data.done/data.total*100)+'%':'—',remaining:data.total-data.done};
   for(const id of widgets){const card=make('article','os-v1-team-card');card.dataset.widget=id;if(id==='boards'||id==='progress'){card.classList.add('os-v1-widget-wide');card.append(make('h4','',labels[id]));for(const row of data.boards){const line=make('div','os-v1-navigation-row');line.append(button(row.name,'os-v1-itemlink',()=>openBoard(row.id)));if(id==='boards')line.append(make('span','',row.total+' items · '+row.done+' done · '+row.stuck+' stuck'));else{const pct=row.total?Math.round(row.done/row.total*100):0,bar=make('progress');bar.max=100;bar.value=pct;bar.setAttribute('aria-label',row.name+' completion');line.append(bar,make('span','',row.total?pct+'%':'No items'));}card.append(line);}}else card.append(make('div','os-v1-note',labels[id]),make('h3','',String(counts[id])));metrics.append(card);}section.append(metrics);panel.append(section);
  }body.append(panel);
 }
 function renderInbox(){
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Inbox'),make('p','os-v1-note','Latest 100 assignment notifications from boards you can currently access. No email or push delivery.'));
  const unread=inbox.filter(x=>!x.read_at).length;panel.append(make('strong','',unread+' unread'));
  if(!inbox.length)panel.append(make('p','os-v1-note','No assignment notifications.'));
  for(const item of inbox){const row=make('div','os-v1-navigation-row'),info=make('div');info.append(make('strong','',item.read_at?'Assignment':'New assignment'),make('p','',item.item_name+' · '+item.board_name),make('span','os-v1-note',new Date(item.created_at).toLocaleString()));row.append(info,button('Open task','os-v1-secondary',()=>openBoard(item.board_id,item.item_id)));
   if(!item.read_at)row.append(button('Mark read','os-v1-secondary',()=>run(async e=>{await api('inbox_read',null,{event_id:item.id});const rows=await api('inbox_list');if(e!==epoch)return;inbox=rows;draw();})));panel.append(row);
  }body.append(panel);
 }
 function renderTemplates(){
  if(ctx.role!=='owner')return;
  const panel=make('section','os-v1-settings-panel');panel.append(make('h2','','Board templates'),make('p','os-v1-note','Owner-only reusable board structures. Groups, colors and columns are retained; formulas and mirror references are remapped. No tasks, files, updates, access grants or personal views are included.'));
  const starters=make('section','os-v1-settings-panel');starters.append(make('h3','','Project governance starters'),make('p','os-v1-note','Create an empty private board with purpose-built columns. No sample records or permissions are added. These are planning registers, not enforced approval or accounting workflows.'));
  for(const [kind,title,description] of [["risk","Risk register","Identify and track risks, exposure, mitigation and ownership."],["decision","Decision log","Record alternatives, decisions and rationale. Not an enforced approval workflow."],["milestone","Milestone tracker","Track deliverables, exit criteria, evidence and dates."],["goal","Objectives and key results","Track measurable objectives, targets, current values and units."],["budget","Project budget planning","Track planning estimates and actuals manually. Not an accounting ledger; never sum different currencies."]]){const row=make('div','os-v1-team-card');row.append(make('h3','',title),make('p','os-v1-note',description),button('Create '+title,'os-v1-primary',()=>{const name=ask('New private board name',title);if(!name||!window.confirm('Create a new empty private board with this structure?'))return;run(async e=>{const result=await api('governance_board_create',null,{name,kind});if(e!==epoch)return;active=result.id;panelMode='boards';mode='Table';snapshot=null;selectedView=null;hiddenColumns.clear();query='';filter='';await refresh(e);});}));starters.append(row);}panel.append(starters);
  if(!templates.length)panel.append(make('p','os-v1-note','No saved custom templates yet. Open a board and select Save as template.'));
  for(const t of templates){const row=make('div','os-v1-team-card');row.append(make('h3','',t.name),make('p','os-v1-note',t.groups+' groups · '+t.columns+' columns'),button('Create board from '+t.name,'os-v1-primary',()=>{const name=ask('New private board name',t.name);if(!name)return;run(async e=>{const result=await api('template_create_board',null,{name,template_id:t.id});if(e!==epoch)return;active=result.id;panelMode='boards';mode='Table';selectedView=null;hiddenColumns.clear();query='';filter='';await refresh(e);});}),button('Archive template','os-v1-secondary',()=>{if(!window.confirm('Archive this reusable template? Existing boards will not change.'))return;run(async e=>{await api('template_archive',null,{template_id:t.id});const rows=await api('template_list');if(e!==epoch)return;templates=rows;draw();});}));panel.append(row);}
  body.append(panel);
 }
 async function switchWorkspace(target,e){
  const candidate=target.home?homeApi:createBoardClient({workspaceId:target.id,datasetId:target.dataset_id});
  const context=await candidate('context'),rows=await candidate('list'),p=await candidate('profile_read'),n=await candidate('navigation');
  if(e!==epoch)return;
  leaveCloud();active=null;snapshot=null;workRows=[];workMore=false;chosen.clear();mode='Table';query='';filter='';sort='Position';onlyMine=false;pivotGroup='status';pivotNumeric='';capacityStart='';capacityEnd='';capacityPerDay=1;
  api=candidate;ctx={...context,boards:rows};setProfile(p);navData=n;enterCloud();if(rows.length)await load(n.recent.find(z=>rows.some(b=>b.id===z.id))?.id||rows[0].id,e,true);else draw();
 }
 function renderWorkOverview(){
  const today=new Date().toISOString().slice(0,10),panel=make('section','os-v1-settings-panel os-v1-work-overview');
  panel.append(make('h2','','Workspace work overview'),make('p','os-v1-note','Read-only rollup of items loaded from boards you can access in this workspace. Report date '+today+' (UTC). Done and Stuck use those exact status labels; custom labels are not automatically treated as complete or blocked.'));
  const coverage=make('p',workMore?'os-v1-schedule-conflict':'os-v1-note',workMore?'Partial coverage · more authorized items are available. Counts are only for loaded pages.':'All pages returned by the authorized work-items endpoint are loaded. Counts are not a cross-workspace portfolio or a transactional snapshot.');
  coverage.setAttribute('role','status');panel.append(coverage);
  const controls=make('div','os-v1-controls'),search=make('input','input'),mine=make('input'),bucket=make('select','os-v1-select');
  search.type='search';search.value=overviewQuery;search.placeholder='Find board, task or assignee';search.setAttribute('aria-label','Search workspace work overview');mine.type='checkbox';mine.checked=overviewMine;mine.setAttribute('aria-label','Only my workspace work');
  const mineLabel=make('label','os-v1-controls','Only my work');mineLabel.prepend(mine);
  for(const [id,label] of [['all','All items'],['overdue','Overdue (not Done)'],['today','Due today (not Done)'],['blocked','Stuck'],['undated','No valid deadline (not Done)'],['done','Done']]){const o=make('option','',label);o.value=id;bucket.append(o);}
  bucket.value=overviewFilter;bucket.setAttribute('aria-label','Workspace deadline filter');
  controls.append(search,mineLabel,bucket,button('Refresh workspace work','os-v1-secondary',()=>run(e=>loadWork(e))));if(workMore)controls.append(button('Load more workspace items','os-v1-secondary',()=>run(e=>loadWork(e,true))));panel.append(controls);
  const report=make('div');panel.append(report);body.append(panel);
  function render(){
   report.replaceChildren();const term=overviewQuery.trim().toLowerCase();
   const unique=new Map();for(const i of workRows)unique.set(JSON.stringify([i.board_id,i.id]),i);
   const selected=[...unique.values()].filter(i=>(!overviewMine||i.assigned_to_me===true)&&(!term||[i.name,i.board_name,i.owner].some(v=>String(v||'').toLowerCase().includes(term))));
   const {totals,boards}=workspaceWorkSummary(selected,today);
   const stats=make('div','os-v1-stats');for(const label of [totals.total+' items',totals.done+' Done',totals.blocked+' Stuck',totals.overdue+' overdue',totals.dueToday+' due today',totals.undated+' without valid deadline'])stats.append(make('span','',label));report.append(stats);
   const rollup=make('div','table-wrap'),table=make('table','os-v1-table'),head=make('thead'),tr=make('tr');
   for(const label of ['Board','Items','Done','Stuck','Overdue','Due today','No deadline']){const th=make('th','',label);th.scope='col';tr.append(th);}head.append(tr);table.append(head);const tbody=make('tbody');
   for(const b of boards){const row=make('tr'),name=make('td');name.append(button(b.board_name,'os-v1-itemlink',()=>openBoard(b.board_id)));row.append(name);for(const n of [b.total,b.done,b.blocked,b.overdue,b.dueToday,b.undated])row.append(make('td','',String(n)));tbody.append(row);}
   table.append(tbody);rollup.append(table);report.append(make('h3','','Board rollup'),make('p','os-v1-note','Board totals respond to search and Only my work; the deadline filter below changes the item list only.'),rollup);
   const match=selected.filter(i=>{const s=workspaceWorkSummary([i],today).totals;return overviewFilter==='all'||overviewFilter==='overdue'&&s.overdue||overviewFilter==='today'&&s.dueToday||overviewFilter==='blocked'&&s.blocked||overviewFilter==='undated'&&s.undated||overviewFilter==='done'&&s.done;});
   match.sort((a,b)=>String(a.due_date||'9999').localeCompare(String(b.due_date||'9999'))||String(a.name||'').localeCompare(String(b.name||'')));
   report.append(make('h3','','Matching work · '+match.length+' items'));
   if(!match.length)report.append(make('p','os-v1-note','No loaded items match these filters.'));
   for(const i of match.slice(0,500)){const row=make('div','os-v1-schedule-row');row.append(button(i.name,'os-v1-itemlink',()=>openBoard(i.board_id,i.id)),make('span','',i.board_name),make('span','',i.owner||'Unassigned'),make('span','',String(i.status||'Not started')+' · '+String(i.due_date||'No deadline')));report.append(row);}
   if(match.length>500)report.append(make('p','os-v1-note','Showing the first 500 matching items. Narrow the filters to see other items.'));
  }
  search.addEventListener('input',()=>{overviewQuery=search.value;render();});mine.addEventListener('change',()=>{overviewMine=mine.checked;render();});bucket.addEventListener('change',()=>{overviewFilter=bucket.value;render();});render();
 }
 function draw(){
  body.replaceChildren();if(!ctx)return;cloudMenu.replaceChildren();
  const top=make('div','os-v1-controls os-v2-workspace-toolbar');top.append(button(sessionActive?'Sign out':'Disconnect','os-v1-secondary',reset),make('strong','',ctx.workspace.name+' · '+ctx.role));
  if(ctx.role==='owner'&&panelMode==='boards'){
   top.append(button('+ Folder','os-v1-secondary',()=>{const name=ask('Folder name');if(name)run(async e=>{await api('create_folder',null,{name});const next=await api('context');if(e!==epoch)return;ctx=next;await refresh(e);});}),button('+ Board','os-v1-primary',()=>{const name=ask('Board name');if(name)run(async e=>{const v=await api('create_board',null,{name});active=v.id;panelMode='boards';await refresh(e);});}));
  }body.append(top);
  const chooser=make('div','os-v1-connected-tree');const root=make('div','os-v1-folder-section');chooser.append(root);
  cloudMenu.append(make('div','os-v1-navlabel',ctx.workspace.name+' WORKSPACE'));
  if(workspaceCatalog&&sessionActive){
   const picker=make('select','os-v1-select');picker.setAttribute('aria-label','Switch workspace');for(const space of workspaceCatalog.workspaces){const option=make('option','',space.name+(space.home?' · Home':''));option.value=space.id;picker.append(option);}picker.value=ctx.workspace.id;
   picker.addEventListener('change',()=>{const target=workspaceCatalog.workspaces.find(w=>w.id===picker.value);picker.value=ctx.workspace.id;if(target&&target.id!==ctx.workspace.id)run(e=>switchWorkspace(target,e));});cloudMenu.append(picker);
   if(workspaceCatalog.can_create){cloudMenu.append(button('+ Workspace','nav',()=>{const name=ask('New isolated workspace name');if(!name)return;if(!window.confirm('Create a separate empty workspace? Existing boards stay in their current workspace.'))return;run(async e=>{const created=await homeApi('workspace_create',null,{name});workspaceCatalog=await homeApi('workspace_list');if(e===epoch)await switchWorkspace(created,e);});}),button('Rename workspace','nav',()=>{const target=workspaceCatalog.workspaces.find(w=>w.id===ctx.workspace.id);if(!target||target.role!=='owner')return;const name=ask('Workspace name',target.name);if(!name||name===target.name)return;run(async e=>{await homeApi('workspace_rename',null,{workspace_id:target.id,name});workspaceCatalog=await homeApi('workspace_list');if(e!==epoch)return;ctx.workspace={...ctx.workspace,name};draw();});}));}
  }
  const sectionNav=(label,entries)=>{const section=make('div','os-v1-nav-section');section.append(make('div','os-v1-nav-section-label',label));for(const [title,key,handler] of entries){const selected=key==='my-work'?panelMode==='work-overview'&&overviewMine:key==='work-overview'?panelMode==='work-overview'&&!overviewMine:panelMode===key;const entry=button(title,'nav os-v1-section-link'+(selected?' active':''),e=>{e.stopPropagation();handler?handler():openPanel(key);});if(selected)entry.setAttribute('aria-current','page');section.append(entry);}cloudMenu.append(section);};
  sectionNav('MY WORK',[['Home','home'],['My Work','my-work'],['Inbox','inbox'],['Search workspace','search'],['Favorites','favorites'],['Recent boards','recent']]);
  cloudMenu.append(make('div','os-v1-nav-section-label','PROJECT BOARDS'));
  const boardSearch=make('input','os-v2-board-search');boardSearch.type='search';boardSearch.placeholder='Find a board';boardSearch.setAttribute('aria-label','Filter workspace boards');boardSearch.maxLength=120;boardSearch.value=boardTreeQuery;
  const matchingBoards=make('div','os-v2-board-results');
  function renderBoardMatches(){const q=boardSearch.value.trim().toLowerCase();boardTreeQuery=boardSearch.value;matchingBoards.replaceChildren();matchingBoards.hidden=!q;chooser.hidden=!!q;if(!q)return;
   const hits=(ctx.boards||[]).filter(b=>b.name.toLowerCase().includes(q)||((ctx.folders||[]).find(f=>f.id===b.folder_id)?.name||'').toLowerCase().includes(q));
   if(!hits.length)matchingBoards.append(make('p','os-v2-nav-muted','No matching boards.'));
   for(const b of hits){const link=button('▤ '+b.name,'nav os-v1-cloud-board',()=>{boardTreeQuery='';openBoard(b.id);});const folder=(ctx.folders||[]).find(f=>f.id===b.folder_id);if(folder)link.append(make('small','os-v2-nav-muted',folder.name));matchingBoards.append(link);}
  }
  boardSearch.addEventListener('input',renderBoardMatches);cloudMenu.append(boardSearch,matchingBoards);
  function branch(parent,container,seen=new Set()){
   for(const b of (ctx.boards||[]).filter(b=>(b.folder_id||null)===parent||parent===null&&!ctx.folders?.some(f=>f.id===b.folder_id))){const bLink=button('▤ '+b.name,'nav os-v1-cloud-board'+(active===b.id&&panelMode==='boards'?' active':''),e=>{e.stopPropagation();openBoard(b.id);});container.append(bLink);}
   for(const f of (ctx.folders||[]).filter(f=>(f.parent_id||null)===parent&&!seen.has(f.id))){
    const group=make('details','os-v1-folder-section');group.open=!closedFolders.has(f.id);group.addEventListener('toggle',()=>{if(group.open)closedFolders.delete(f.id);else closedFolders.add(f.id);});group.append(make('summary','',f.name));
    if(ctx.role==='owner'){
     const folderTools=make('details','os-v2-folder-options');folderTools.append(make('summary','os-v2-nav-muted','Folder options'));const actions=make('div','os-v1-controls');
     actions.append(button('+ Subfolder','os-v1-secondary',()=>{const name=ask('Folder name');if(name)run(async e=>{await api('create_folder',null,{name,parent_id:f.id});const next=await api('context');if(e!==epoch)return;ctx=next;await refresh(e);});}),button('+ Board here','os-v1-secondary',()=>{const name=ask('Board name');if(name)run(async e=>{const v=await api('create_board',null,{name,folder_id:f.id});active=v.id;panelMode='boards';mode='Table';await refresh(e);});}),button('Rename folder','os-v1-secondary',()=>{const name=ask('Folder name',f.name);if(name)run(async e=>{await api('rename_folder',null,{folder_id:f.id,name});const next=await api('context');if(e!==epoch)return;ctx=next;await refresh(e);});}));
     const move=make('select','os-v1-select');move.setAttribute('aria-label','Move folder '+f.name);const rootOption=make('option','','Workspace root');rootOption.value='';move.append(rootOption);for(const target of ctx.folders.filter(x=>x.id!==f.id)){const option=make('option','',target.name);option.value=target.id;move.append(option);}move.value=f.parent_id||'';move.addEventListener('change',()=>run(async e=>{await api('move_folder',null,{folder_id:f.id,parent_id:move.value||null});const next=await api('context');if(e!==epoch)return;ctx=next;await refresh(e);}));actions.append(move);folderTools.append(actions);group.append(folderTools);
    }
    branch(f.id,group,new Set([...seen,f.id]));container.append(group);
   }
  }
  branch(null,root);cloudMenu.append(chooser);renderBoardMatches();
  sectionNav('PLANNING',[...(ctx.role==='owner'?[['Programs and portfolios','programs'],['Resource planning','resources'],['Dependency planning','dependencies']]:[]),['Dashboards','dashboards'],['Workspace work overview','work-overview',()=>{go(view.id,'Workspace work overview');run(async ticket=>{overviewFilter='all';overviewMine=false;overviewQuery='';panelMode='work-overview';await loadWork(ticket);});}]]);
  sectionNav('SETTINGS',[['My profile','profile'],['Teams','teams'],...(ctx.role==='owner'?[['Administration','admin'],['Templates','templates'],['Recycle bin','recycle']]:[])]);
  if(['home','favorites','recent','search'].includes(panelMode)){renderNavigation();return;}if(panelMode==='profile'){renderProfile();return;}if(panelMode==='teams'){renderTeams();return;}if(panelMode==='admin'){renderAdmin();return;}if(panelMode==='templates'){renderTemplates();return;}if(panelMode==='inbox'){renderInbox();return;}if(panelMode==='dashboards'){renderDashboards();return;}if(panelMode==='recycle'){renderRecycle();return;}
  if(panelMode==='work-overview'){renderWorkOverview();return;}if(panelMode==='programs'){renderPrograms();return;}if(panelMode==='resources'){renderResourcePlanner();return;}if(panelMode==='dependencies'){renderDependencyPlanner();return;}
  if(!snapshot||!active){body.append(make('h2','','Your workspace'),make('p','os-v1-note',ctx.boards?.length?'Select a board in the workspace sidebar.':'No boards yet. Create your first board to begin.'));return;}
  const s=snapshot,edit=s.editable===true;const actions=make('div','os-v1-controls os-v1-board-title');const heading=make('div','os-v1-board-heading');heading.append(make('p','os-v1-note os-v1-breadcrumb',ctx.workspace.name+' / '+((ctx.folders||[]).find(f=>f.id===s.board.folder_id)?.name||'Boards')),make('h2','',s.board.name));actions.append(heading);const fav=navData.favorites.some(x=>x.id===s.board.id);const star=button(fav?'★':'☆','os-v1-favorite',()=>favoriteBoard(s.board.id));star.setAttribute('aria-label',fav?'Remove board from favorites':'Add board to favorites');star.setAttribute('aria-pressed',String(fav));actions.append(star);
  if(edit){
    const options=make('details','os-v2-board-options'),summary=make('summary','os-v1-secondary','Board options'),menu=make('div','os-v2-board-menu');options.append(summary,menu);options.addEventListener('keydown',e=>{if(e.key==='Escape'){options.open=false;summary.focus();}});menu.addEventListener('click',e=>{if(e.target.closest('button'))options.open=false;});
    if(ctx.role==='owner')menu.append(button('Board settings','os-v1-secondary',()=>showBoardSettings()),button('Board access','os-v1-secondary',()=>showBoardAccess()),button('Save as template','os-v1-secondary',()=>{const name=ask('Structure template name',s.board.name);if(name)mutate('template_save',{name});}),
     button('Duplicate board','os-v1-secondary',()=>{const name=ask('New private board name',s.board.name+' (copy)');if(!name)return;if(!window.confirm('Copy structure, active items, basic cell values and internal dependencies? History, files, direct member/team assignments, connections, automations, views and access grants will not be copied.'))return;run(async e=>{const result=await api('duplicate_board',active,{name});if(e!==epoch)return;active=result.id;snapshot=null;panelMode='boards';mode='Table';await refresh(e);});}),
     button('Archive board','os-v1-secondary',()=>{if(!window.confirm('Archive this board and hide it from all normal views? Its records and permissions are preserved in the owner’s recycle bin.'))return;mutate('archive_board',{});}));
    menu.append(button('Rename board','os-v1-secondary',()=>{const name=ask('Board name',s.board.name);if(name)mutate('rename_board',{name});}));
    const quick=button('+ New item','os-v1-primary',()=>showQuickItem());quick.disabled=!s.groups.length;actions.append(quick,button('+ Group','os-v1-secondary',()=>{const name=ask('Group name');if(name)mutate('create_group',{name});}),button('+ Column','os-v1-secondary',()=>showColumnCenter()),options);
    if(ctx.role==='owner'){const folder=make('select','os-v1-select');folder.setAttribute('aria-label','Move board to folder');for(const f of [{id:'',name:'No folder'},...(ctx.folders||[])]){const o=make('option','',f.name);o.value=f.id;folder.append(o);}folder.value=s.board.folder_id||'';folder.addEventListener('change',()=>{options.open=false;mutate('move_board',{folder_id:folder.value||null});});menu.append(make('label','os-v1-note','Move to folder'),folder);}
  }
  actions.append(button('Workdocs','os-v1-secondary',()=>showWorkdocs()),button('Forms','os-v1-secondary',()=>showForms()));if(ctx.role==='owner')actions.append(button('Automations','os-v1-secondary',()=>showAutomations()));
  body.append(actions);
  if(s.board.description)body.append(make('p','os-v1-board-description',s.board.description));
  function editorPanel(title){body.querySelector('.os-v1-config-panel')?.remove();const panel=make('section','os-v1-settings-panel os-v1-config-panel');panel.append(make('h3','',title));actions.after(panel);return panel;}
  function showQuickItem(){
   const panel=editorPanel('New item'),form=make('form','os-v1-settings-form'),name=make('input','input');name.required=true;name.maxLength=180;name.placeholder='Enter item name';name.setAttribute('aria-label','Quick item name');
   const group=select('Quick item group',s.groups.map(g=>[g.id,g.name]),s.groups[0].id,()=>{});const save=make('button','os-v1-primary','Create item');save.type='submit';form.append(make('label','','Item name'),name,make('label','','Group'),group,save,button('Cancel','os-v1-secondary',()=>panel.remove()));form.addEventListener('submit',e=>{e.preventDefault();const value=name.value.trim();if(value&&s.groups.some(g=>g.id===group.value))mutate('create_item',{name:value,group_id:group.value});});panel.append(form);name.focus();
  }
  function showAutomations(){
   run(async e=>{const state=await api('automation_list',active),dateState=await api('date_automation_list',active);if(e!==epoch)return;const panel=editorPanel('Automations');panel.append(make('p','os-v1-note','When a status changes to a selected label, post an item update. Runs inside the original save transaction, without external calls or recursive actions. Only owners configure rules.'));
    const reload=async(op,payload)=>{let saved=false;const boardAtStart=active;await run(async epochAtStart=>{await api(op,boardAtStart,payload);if(epochAtStart!==epoch)return;await refresh(epochAtStart);saved=true;});if(saved&&active===boardAtStart&&panelMode==='boards')Array.from(body.querySelectorAll('.os-v1-board-title button')).find(el=>el.textContent==='Automations')?.click();};
    panel.append(button('+ Automation','os-v1-primary',()=>{
     panel.querySelector('.os-v1-automation-form')?.remove();const form=make('form','os-v1-settings-form os-v1-automation-form'),name=make('input','input'),status=make('select','os-v1-select'),label=make('select','os-v1-select'),message=make('textarea','input');name.required=true;name.maxLength=100;name.setAttribute('aria-label','Automation name');status.setAttribute('aria-label','Trigger column');label.setAttribute('aria-label','Trigger label');message.required=true;message.maxLength=2000;message.setAttribute('aria-label','Update message');
     const cols=s.columns.filter(c=>c.kind==='status');for(const c of cols){const option=make('option','',c.name);option.value=c.id;status.append(option);}function labels(){label.replaceChildren();for(const l of connectedLabels(cols.find(c=>c.id===status.value))){const o=make('option','',l.name);o.value=l.name;label.append(o);}}status.addEventListener('change',labels);labels();form.append(name,status,label,message);const save=make('button','os-v1-primary','Create automation');save.type='submit';save.disabled=!cols.length;form.append(save,button('Cancel','os-v1-secondary',()=>form.remove()));
     form.addEventListener('submit',ev=>{ev.preventDefault();if(!name.value.trim()||!message.value.trim())return;if(!window.confirm('Enable this rule for future matching status transitions on this board?'))return;reload('automation_create',{name:name.value.trim(),status_column:status.value,match_label:label.value,message:message.value.trim()});});panel.append(form);
    }));
    for(const rule of state.rules){const row=make('div','os-v1-team-card');row.append(make('h3','',rule.name),make('p','', (s.columns.find(c=>c.id===rule.status_column)?.name||'Status')+' becomes '+rule.match_label+' → '+rule.message),make('p','os-v1-note',rule.enabled?'Enabled':'Disabled'),button(rule.enabled?'Disable rule':'Enable rule','os-v1-secondary',()=>reload('automation_toggle',{rule_id:rule.id,enabled:!rule.enabled})),button('Archive rule','os-v1-secondary',()=>{if(window.confirm('Archive this rule? Existing updates remain.'))reload('automation_archive',{rule_id:rule.id});}));panel.append(row);}
    panel.append(make('h3','','Date-based recipes'),make('p','os-v1-note','Run due-date checks explicitly (UTC calendar date). Each matching task/date/rule posts at most one internal update. No background scheduler or external messages. Excluded status and empty status values do not run. Up to 100 matches per execution.'));
    panel.append(button('+ Date recipe','os-v1-primary',()=>{const form=make('form','os-v1-settings-form'),name=make('input','input'),dc=make('select','os-v1-select'),sc=make('select','os-v1-select'),excluded=make('select','os-v1-select'),kind=make('select','os-v1-select'),days=make('input','input'),message=make('textarea','input');name.required=true;name.maxLength=100;message.required=true;message.maxLength=1800;days.type='number';days.min=0;days.max=30;days.value='0';for(const [el,title] of [[name,'Date recipe name'],[dc,'Date trigger column'],[sc,'Condition status column'],[excluded,'Excluded status'],[kind,'Date trigger kind'],[days,'Days ahead'],[message,'Date update message']]){el.setAttribute('aria-label',title);form.append(make('label','',title),el);}for(const c of s.columns.filter(c=>c.kind==='date')){const o=make('option','',c.name);o.value=c.id;dc.append(o);}for(const c of s.columns.filter(c=>c.kind==='status')){const o=make('option','',c.name);o.value=c.id;sc.append(o);}function labels(){excluded.replaceChildren();for(const l of connectedLabels(s.columns.find(c=>c.id===sc.value))){const o=make('option','',l.name);o.value=l.name;excluded.append(o);}if([...excluded.options].some(o=>o.value==='Done'))excluded.value='Done';}sc.addEventListener('change',labels);labels();for(const [v,n] of [['overdue','Overdue'],['due_soon','Due within days']]){const o=make('option','',n);o.value=v;kind.append(o);}const save=make('button','os-v1-primary','Create date recipe');save.type='submit';save.disabled=!dc.options.length||!sc.options.length;form.append(save,button('Cancel','os-v1-secondary',()=>form.remove()));form.addEventListener('submit',ev=>{ev.preventDefault();reload('date_automation_create',{name:name.value.trim(),date_column:dc.value,status_column:sc.value,exclude_label:excluded.value,trigger_kind:kind.value,days_ahead:kind.value==='overdue'?0:Number(days.value),message:message.value.trim()});});panel.append(form);}));
    for(const rule of dateState.rules){const row=make('div','os-v1-team-card');row.append(make('h3','',rule.name),make('p','',rule.trigger_kind==='overdue'?'Overdue (before UTC today)':'Due within '+rule.days_ahead+' days'),make('p','os-v1-note','Exclude '+rule.exclude_label+' · '+(rule.enabled?'Enabled':'Disabled')),make('p','',rule.message),button(rule.enabled?'Disable date recipe':'Enable date recipe','os-v1-secondary',()=>reload('date_automation_toggle',{rule_id:rule.id,enabled:!rule.enabled})),button('Archive date recipe','os-v1-secondary',()=>{if(window.confirm('Archive date recipe? History remains.'))reload('date_automation_archive',{rule_id:rule.id});}));panel.append(row);}
    if(dateState.rules.some(r=>r.enabled))panel.append(button('Run due-date checks','os-v1-primary',()=>{if(window.confirm('Run enabled date recipes for '+dateState.today+' UTC? Matching tasks receive internal updates.'))reload('date_automation_run',{});}));
    panel.append(make('h3','','Date recipe history'));for(const r of dateState.runs)panel.append(make('p','os-v1-note',r.rule_name+' · '+r.item_name+' · due '+r.due_date+' · '+new Date(r.run_at).toLocaleString()));
    panel.append(make('h3','','Execution history'));if(!state.runs.length)panel.append(make('p','os-v1-note','No runs yet.'));for(const event of state.runs){const line=make('div','os-v1-navigation-row');line.append(make('span','',event.rule_name+' · '+event.item_name),make('span','os-v1-note',new Date(event.created_at).toLocaleString()));panel.append(line);}
   });
  }
  function showWorkdocs(selectedId=null){
   const panel=editorPanel('Workdocs');panel.append(make('p','os-v1-note','Board-scoped plain-text documents. Edits use a revision check to prevent overwriting newer changes.'));
   function editDocument(doc){
    panel.querySelector('.os-v1-doc-editor')?.remove();const form=make('form','os-v1-settings-form os-v1-doc-editor'),title=make('input','input'),content=make('textarea','input');title.setAttribute('aria-label','Document title');title.required=true;title.maxLength=180;title.value=doc?.title||'';content.setAttribute('aria-label','Document body');content.maxLength=20000;content.rows=12;content.value=doc?.body||'';title.readOnly=content.readOnly=!edit;form.append(title,content);
    if(doc)form.append(make('p','os-v1-note','Revision '+doc.revision));if(edit){const save=make('button','os-v1-primary','Save document');save.type='submit';form.append(save);form.addEventListener('submit',ev=>{ev.preventDefault();if(!title.value.trim()||busy)return;save.disabled=true;const boardId=active;run(async e=>{try{const result=await api('doc_save',boardId,{doc_id:doc?.id||null,revision:doc?.revision||null,title:title.value.trim(),body:content.value});if(e!==epoch||active!==boardId)return;await refresh(e);if(e!==epoch||active!==boardId)return;showWorkdocsCurrent(result.id);}finally{if(save.isConnected)save.disabled=false;}});});if(doc)form.append(button('Archive document','os-v1-secondary',()=>{if(window.confirm('Archive this document? Board items remain unchanged.'))mutate('doc_archive',{doc_id:doc.id,revision:doc.revision});}));}
    form.append(button('Close document','os-v1-secondary',()=>form.remove()));panel.append(form);
   }
   if(edit)panel.append(button('+ Document','os-v1-primary',()=>editDocument(null)));for(const doc of s.workdocs||[]){const entry=button(doc.title,'os-v1-itemlink',()=>editDocument(doc));entry.dataset.docId=doc.id;panel.append(entry);}
   if(!(s.workdocs||[]).length)panel.append(make('p','os-v1-note','No documents yet.'));
   const selected=(s.workdocs||[]).find(d=>d.id===selectedId);if(selected)editDocument(selected);
  }
  function showWorkdocsCurrent(selectedId){const btn=Array.from(body.querySelectorAll('.os-v1-board-title button')).find(b=>b.textContent==='Workdocs');if(btn){btn.click();if(selectedId){const panel=body.querySelector('.os-v1-config-panel');const saved=(snapshot?.workdocs||[]).find(d=>d.id===selectedId);const entry=Array.from(panel?.querySelectorAll('button.os-v1-itemlink')||[]).find(b=>b.dataset.docId===selectedId);if(saved&&entry)entry.click();}}}
  function showForms(){
   const panel=editorPanel('Forms');panel.append(make('p','os-v1-note','Internal intake forms create tasks in a selected group. Only authenticated board editors and owners may submit. Public links are not enabled.'));
   const create=()=>{panel.querySelector('.os-v1-form-editor')?.remove();const form=make('form','os-v1-settings-form os-v1-form-editor'),title=make('input','input'),group=make('select','os-v1-select');title.required=true;title.maxLength=180;title.setAttribute('aria-label','Form title');group.setAttribute('aria-label','Destination group');group.required=true;for(const g of s.groups){const o=make('option','',g.name);o.value=g.id;group.append(o);}form.append(title,group,make('p','os-v1-note','Select up to 12 text fields. Item name is always required.'));
    const choices=[];for(const col of s.columns.filter(c=>['text','long_text'].includes(c.kind))){const row=make('div','os-v1-controls'),use=make('input'),required=make('input');use.type=required.type='checkbox';use.setAttribute('aria-label','Include '+col.name);required.setAttribute('aria-label','Require '+col.name);const label=make('label','',col.name);label.prepend(use);const req=make('label','','Required');req.prepend(required);row.append(label,req);form.append(row);choices.push({col,use,required});}
    const save=make('button','os-v1-primary','Create form');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>form.remove()));form.addEventListener('submit',e=>{e.preventDefault();const fields=choices.filter(x=>x.use.checked).map(x=>({column_id:x.col.id,required:x.required.checked}));if(fields.length>12){notice.textContent='Choose up to 12 fields';return;}mutate('form_create',{title:title.value.trim(),group_id:group.value,fields});});panel.append(form);
   };
   function submitForm(spec){panel.querySelector('.os-v1-form-editor')?.remove();const form=make('form','os-v1-settings-form os-v1-form-editor'),name=make('input','input');name.required=true;name.maxLength=180;name.setAttribute('aria-label','Request name');name.placeholder='Item name';form.append(make('h3','',spec.title),name);
    const fields=[];for(const field of spec.fields){const col=s.columns.find(c=>c.id===field.column_id);if(!col)continue;const label=make('label','',col.name),input=make(col.kind==='long_text'?'textarea':'input','input');input.required=field.required;input.maxLength=4000;input.setAttribute('aria-label','Answer '+col.name);label.append(input);form.append(label);fields.push({field,input});}
    const submit=make('button','os-v1-primary','Submit request');submit.type='submit';form.append(submit,button('Cancel','os-v1-secondary',()=>form.remove()));const request_id=crypto.randomUUID();form.addEventListener('submit',ev=>{ev.preventDefault();const answers=Object.fromEntries(fields.map(x=>[x.field.column_id,x.input.value]));mutate('form_submit',{form_id:spec.id,request_id,name:name.value.trim(),answers});});panel.append(form);
   }
   if(edit)panel.append(button('+ Form','os-v1-primary',create));for(const spec of s.forms||[]){const row=make('div','os-v1-navigation-row');row.append(make('strong','',spec.title),make('span','os-v1-note',spec.fields.length+' fields'));if(edit)row.append(button('Open '+spec.title,'os-v1-secondary',()=>submitForm(spec)),button('Archive form','os-v1-secondary',()=>{if(window.confirm('Archive this form? Submitted items remain.'))mutate('form_archive',{form_id:spec.id});}));panel.append(row);}if(!(s.forms||[]).length)panel.append(make('p','os-v1-note','No forms yet.'));
  }
  function showBoardAccess(){
   run(async e=>{const roster=await api('board_access',active);if(e!==epoch)return;const panel=editorPanel('Board access');panel.append(make('p','os-v1-note',s.board.visibility==='workspace'?'Workspace boards are readable by all members. Explicit viewer access can restrict an editor; removing an explicit role returns to workspace defaults.':'Private boards require an explicit role except for workspace owners. Removing access does not delete their profile or tasks.'));
   for(const m of roster){const row=make('div','os-v1-navigation-row');row.append(make('span','',m.name+' · '+m.workspace_role));if(m.workspace_role==='owner'){row.append(make('span','os-v1-note','Owner access'));panel.append(row);continue;}const sel=make('select','os-v1-select');sel.setAttribute('aria-label','Board access for '+m.name);
    for(const [v,label] of [['',s.board.visibility==='workspace'?'Workspace default':'No access'],['viewer','Viewer'],...(m.workspace_role==='editor'?[['editor','Editor']]:[])]){const o=make('option','',label);o.value=v;sel.append(o);}sel.value=m.board_role==='owner'?'editor':m.board_role||'';if(!sel.value&&m.board_role)sel.value='viewer';
    row.append(sel,button('Apply access','os-v1-secondary',()=>{if(!window.confirm('Change board access for '+m.name+'?'))return;mutate('set_board_access',{principal_id:m.principal_id,role:sel.value||null});}));panel.append(row);
   }panel.append(button('Close access settings','os-v1-secondary',()=>panel.remove()));
   });
  }
  function showBoardSettings(){
   const panel=editorPanel('Board settings');const name=make('input','input');name.value=s.board.name;name.maxLength=180;name.setAttribute('aria-label','Board name');
   const description=make('textarea','input');description.value=s.board.description||'';description.maxLength=4000;description.setAttribute('aria-label','Board description');
   const visibility=make('select','os-v1-select');visibility.setAttribute('aria-label','Board visibility');for(const [v,n] of [['private','Private · explicit access'],['workspace','Workspace · all members can view']]){const o=make('option','',n);o.value=v;visibility.append(o);}visibility.value=s.board.visibility==='workspace'?'workspace':'private';
   const form=make('form','os-v1-settings-form');for(const [label,el] of [['Name',name],['Description',description],['Visibility',visibility]]){const wrap=make('label','',label);wrap.append(el);form.append(wrap);}const save=make('button','os-v1-primary','Save board settings');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>panel.remove()));
   form.addEventListener('submit',e=>{e.preventDefault();if(!name.value.trim())return;if(visibility.value!==s.board.visibility&&!window.confirm('Change who can access this board?'))return;mutate('board_settings',{name:name.value.trim(),description:description.value,visibility:visibility.value});});panel.append(form);name.focus();
  }
  function showLabelSettings(c){
   const panel=editorPanel('Configure '+c.name),labels=connectedLabels(c).map(l=>({...l}));panel.append(make('p','os-v1-note','Add or recolor labels. Existing assigned labels cannot be removed or renamed until their values are reassigned. The four standard status labels are retained for reporting.'));
   const list=make('div');panel.append(list);function render(){list.replaceChildren();labels.forEach((l,i)=>{const row=make('div','os-v1-controls'),name=make('input','input'),color=make('input');name.value=l.name;name.maxLength=80;name.setAttribute('aria-label','Label '+(i+1));name.addEventListener('input',()=>l.name=name.value);color.type='color';color.value=l.color;color.setAttribute('aria-label','Label color '+(i+1));color.addEventListener('input',()=>l.color=color.value);row.append(name,color,button('Remove label','os-v1-secondary',()=>{labels.splice(i,1);render();}));list.append(row);});}render();panel.append(button('+ Label','os-v1-secondary',()=>{if(labels.length<40){labels.push({name:'',color:'#64748b'});render();}}),button('Save labels','os-v1-primary',()=>{const next=labels.map(l=>({name:l.name.trim(),color:l.color}));if(next.some(l=>!l.name)||!next.length||new Set(next.map(l=>l.name)).size!==next.length){notice.textContent='Enter unique non-empty labels';return;}mutate('configure_labels',{column_id:c.id,labels:next});}),button('Cancel','os-v1-secondary',()=>panel.remove()));
  }
  function showColumnPresentation(c){
   const panel=editorPanel('Column settings: '+c.name),current=c.config?.presentation??null,form=make('form','os-v1-settings-form');
   const description=make('textarea','input');description.setAttribute('aria-label','Column description');description.maxLength=500;description.value=current?.description||'';
   const width=make('input','input');width.type='number';width.min=120;width.max=600;width.step=1;width.required=true;width.value=String(current?.width||180);width.setAttribute('aria-label','Column width (pixels)');
   const align=make('select','os-v1-select');align.setAttribute('aria-label','Column alignment');for(const name of ['left','center','right']){const o=make('option','',name);o.value=name;align.append(o);}align.value=current?.alignment||'left';
   const save=make('button','os-v1-primary','Save column settings');save.type='submit';form.append(make('p','','Description'),description,make('p','','Minimum width (120–600 pixels)'),width,make('p','','Text alignment'),align,save,button('Cancel','os-v1-secondary',()=>panel.remove()));
   form.addEventListener('submit',e=>{e.preventDefault();mutate('column_presentation_save',{column_id:c.id,description:description.value,width:Number(width.value),alignment:align.value,expected:current});});panel.append(form);
  }
  function attachColumnResize(th,c){
   const previous=c.config?.presentation??null,initial=previous?.width||180;
   const handle=button('↔','os-v2-column-resize',()=>{});handle.setAttribute('aria-label','Resize column '+c.name);handle.title='Drag to resize minimum width; arrow keys adjust by 20 pixels';
   let dragState=null;const clamp=n=>Math.min(600,Math.max(120,Math.round(n)));
   function saveWidth(value){const width=clamp(value);if(width===initial)return;mutate('column_presentation_save',{column_id:c.id,description:previous?.description||'',width,alignment:previous?.alignment||'left',expected:previous});}
   handle.addEventListener('pointerdown',e=>{if(e.button!==0||busy)return;e.preventDefault();dragState={id:e.pointerId,x:e.clientX,old:th.style.minWidth,width:initial};handle.setPointerCapture(e.pointerId);});
   handle.addEventListener('pointermove',e=>{if(dragState?.id!==e.pointerId)return;dragState.width=clamp(initial+e.clientX-dragState.x);th.style.minWidth=dragState.width+'px';});
   handle.addEventListener('pointerup',e=>{if(dragState?.id!==e.pointerId)return;const {old,width}=dragState;dragState=null;th.style.minWidth=old;saveWidth(width);});
   handle.addEventListener('pointercancel',e=>{if(dragState?.id!==e.pointerId)return;th.style.minWidth=dragState.old;dragState=null;});
   handle.addEventListener('keydown',e=>{if(!['ArrowLeft','ArrowRight','Home','End'].includes(e.key))return;e.preventDefault();if(!busy)saveWidth(e.key==='Home'?120:e.key==='End'?600:initial+(e.key==='ArrowLeft'?-20:20));});
   th.append(handle);
  }
  function showColumnCenter(){
   const panel=editorPanel('Column center');panel.append(make('p','os-v1-note','Choose a supported native type. Connect boards supports one linked item per cell. Formula supports two number columns. Mirror is permission-aware. General files remain deferred.'));
   const form=make('form','os-v1-settings-form'),name=make('input','input');name.required=true;name.maxLength=180;name.placeholder='Column name';name.setAttribute('aria-label','New column name');
   const typeSearch=make('input','input');typeSearch.type='search';typeSearch.placeholder='Find a column type';typeSearch.setAttribute('aria-label','Search column types');
   const kind=make('select','os-v1-select');kind.setAttribute('aria-label','Column type');kind.required=true;
   const available=make('p','os-v1-note');const save=make('button','os-v1-primary','Create column');save.type='submit';
   function showTypes(){const previous=kind.value,q=typeSearch.value.trim().toLowerCase(),matches=CONNECTED_COLUMN_TYPES.filter(([v,label])=>(v+' '+label).toLowerCase().includes(q));kind.replaceChildren();for(const [v,label] of matches){const o=make('option','',label);o.value=v;kind.append(o);}if(matches.some(([v])=>v===previous))kind.value=previous;save.disabled=!matches.length;available.textContent=matches.length+' supported column types'+(q?' match your search':'');}
   typeSearch.addEventListener('input',showTypes);showTypes();form.append(name,typeSearch,kind,available,save,button('Cancel','os-v1-secondary',()=>panel.remove()));form.addEventListener('submit',e=>{e.preventDefault();if(name.value.trim()&&CONNECTED_COLUMN_TYPES.some(([v])=>v===kind.value))mutate('create_column',{name:name.value.trim(),kind:kind.value});});panel.append(form);name.focus();
  }
  const values=new Map([...s.values,...(s.computed||[])].map(v=>[v.item_id+':'+v.column_id,v.typed_value]));
  const connections=new Map((s.connections||[]).map(v=>[v.item_id+':'+v.column_id,v]));
  function formatValue(v){return v===null||v===undefined?'—':Array.isArray(v)?v.join(', '):typeof v==='object'?(v.start&&v.end?v.start+' – '+v.end:JSON.stringify(v)):String(v);}
  function configureDerived(c){
   const panel=editorPanel('Configure '+c.name),form=make('form','os-v1-settings-form');
   function chooser(label,cols,value){const wrap=make('label','',label),input=make('select','os-v1-select');input.required=true;input.setAttribute('aria-label',label);const empty=make('option','','Choose column');empty.value='';input.append(empty);for(const z of cols){const o=make('option','',z.name);o.value=z.id;input.append(o);}input.value=value||'';wrap.append(input);form.append(wrap);return input;}
   let payload;
   if(c.kind==='formula'){const cols=s.columns.filter(z=>z.kind==='number');panel.append(make('p','os-v1-note','Select two numeric columns. Blank inputs and division by zero display no result. Formulas do not execute arbitrary code.'));const left=chooser('Left operand',cols,c.config?.left),right=chooser('Right operand',cols,c.config?.right);const operator=chooser('Operator',['+','-','*','/'].map(id=>({id,name:id})),c.config?.operator||'+');payload=()=>({left:left.value,right:right.value,operator:operator.value});}
   else{panel.append(make('p','os-v1-note','Mirror a supported scalar column with this exact name in the connected item’s board. If that item is inaccessible or removed, its value is hidden.'));const relation=chooser('Connection column',s.columns.filter(z=>z.kind==='connect_board'),c.config?.relation);const target=make('input','input');target.required=true;target.maxLength=180;target.value=c.config?.target_name||'';target.setAttribute('aria-label','Target column name');form.append(target);payload=()=>({relation:relation.value,target_name:target.value.trim()});}
   const save=make('button','os-v1-primary','Save configuration');save.type='submit';form.append(save,button('Cancel','os-v1-secondary',()=>panel.remove()));form.addEventListener('submit',e=>{e.preventDefault();mutate(c.kind==='formula'?'configure_formula':'configure_mirror',{column_id:c.id,...payload()});});panel.append(form);
  }
  function chooseConnection(i,c){
   const panel=editorPanel('Connect '+i.name),form=make('form','os-v1-settings-form');const existing=connections.get(i.id+':'+c.id);
   const boardSelect=make('select','os-v1-select'),itemSelect=make('select','os-v1-select');boardSelect.setAttribute('aria-label','Target board');itemSelect.setAttribute('aria-label','Target item');boardSelect.required=true;itemSelect.required=true;
   const blank=make('option','','Choose target board');blank.value='';boardSelect.append(blank);for(const br of ctx.boards){const option=make('option','',br.name);option.value=br.id;boardSelect.append(option);}
   const save=make('button','os-v1-primary','Save connection');save.type='submit';save.disabled=true;
   let loadedBoard=null,sequence=0;
   async function loadTargets(){const ticket=++sequence,bid=boardSelect.value;loadedBoard=null;save.disabled=true;itemSelect.replaceChildren();if(!bid)return;try{const target=await api('read',bid);if(ticket!==sequence||!panel.isConnected)return;const empty=make('option','','Choose target item');empty.value='';itemSelect.append(empty);for(const t of target.items.filter(t=>bid!==active||t.id!==i.id)){const option=make('option','',t.name);option.value=t.id;itemSelect.append(option);}if(existing?.target_board_id===bid)itemSelect.value=existing.target_item_id;loadedBoard=bid;save.disabled=false;}catch{if(ticket===sequence)notice.textContent='Unable to read target board.';}}
   boardSelect.addEventListener('change',loadTargets);form.append(boardSelect,itemSelect,save,button('Clear connection','os-v1-secondary',()=>mutate('set_connection',{column_id:c.id,item_id:i.id,target_board_id:null,target_item_id:null})),button('Cancel','os-v1-secondary',()=>panel.remove()));form.addEventListener('submit',e=>{e.preventDefault();if(loadedBoard===boardSelect.value&&itemSelect.value)mutate('set_connection',{column_id:c.id,item_id:i.id,target_board_id:loadedBoard,target_item_id:itemSelect.value});});panel.append(form);if(existing){boardSelect.value=existing.target_board_id;loadTargets();}
  }

  const col=(name,kind)=>s.columns.find(c=>c.name.toLowerCase()===name&&c.kind===kind)||s.columns.find(c=>c.kind===kind);
  const statusCol=col('status','status'),memberCol=s.columns.find(c=>c.kind==='member'),teamCol=s.columns.find(c=>c.kind==='team'),ownerCol=col('owner','person'),dueCol=s.columns.find(c=>c.kind==='date'&&c.name.toLowerCase()==='due date')||s.columns.find(c=>c.kind==='date'&&!/baseline|^start date$/i.test(c.name)),startCol=s.columns.find(c=>c.kind==='date'&&c.name.toLowerCase()==='start date');
  const val=(i,c)=>c?values.get(i.id+':'+c.id)??'':'';
  const identityOptions=c=>c.kind==='member'?(s.assignment_options?.members||[]).map(m=>[m.principal_id,m.name]):(s.assignment_options?.teams||[]).map(t=>[t.id,t.name]);
  const assignmentName=(c,v)=>identityOptions(c).find(([id])=>id===v)?.[1]||'—';
  const assignee=i=>memberCol&&val(i,memberCol)?assignmentName(memberCol,val(i,memberCol)):teamCol&&val(i,teamCol)?assignmentName(teamCol,val(i,teamCol)):String(val(i,ownerCol)||'Unassigned');
  const timelineCol=s.columns.find(c=>c.kind==='timeline'&&/^(planned timeline|timeline)$/i.test(c.name))||s.columns.find(c=>c.kind==='timeline'&&!/baseline/i.test(c.name));const dateRange=i=>{const r=val(i,timelineCol);if(r&&typeof r==='object'&&validPilotValue('date',r.start)&&validPilotValue('date',r.end)&&r.start&&r.end&&r.start<=r.end)return r;const due=val(i,dueCol),start=val(i,startCol);return due&&validPilotValue('date',due)?{start:start&&validPilotValue('date',start)&&start<=due?start:due,end:due}:null;};
  const statuses=statusCol?connectedLabels(statusCol).map(l=>l.name):['Not started','Working on it','Stuck','Done'];
  const stateOf=i=>val(i,statusCol)||'Not started';
  if(advancedBoard!==active){resetAdvanced();advancedBoard=active;}
  const numericKinds=new Set(['number','rating','progress','time_minutes']);const textKinds=new Set(['text','long_text','status','priority','dropdown','person','email','phone','link','country','location']);
  const advancedFields=[{id:'name',name:'Item name',kind:'text'},...s.columns.flatMap(c=>{const kind=numericKinds.has(c.kind)?'number':c.kind==='date'?'date':['member','team'].includes(c.kind)?'identity':textKinds.has(c.kind)?'text':null;return kind?[{id:c.id,name:c.name,kind,column:c}]:[];})];const fieldMap=new Map(advancedFields.map(f=>[f.id,f]));advancedRules=advancedRules.filter(r=>fieldMap.get(r.field)?.kind===r.kind);advancedSort=advancedSort.filter(r=>fieldMap.get(r.field)?.kind===r.kind);
  const advancedRow=i=>Object.fromEntries(advancedFields.map(f=>[f.id,f.id==='name'?i.name:val(i,f.column)]));
  const filtered=i=>matchBoardConditions(advancedRow(i),advancedRules,advancedJoin)&&(!filter||stateOf(i)===filter)&&(!query||[i.name,...s.columns.map(c=>['member','team'].includes(c.kind)?assignmentName(c,val(i,c)):formatValue(val(i,c))),...[...(s.connections||[])].filter(z=>z.item_id===i.id).map(z=>z.target_name)].some(v=>String(v).toLowerCase().includes(query.toLowerCase())));
  const order=(a,b)=>{if(advancedSort.length){const ar=advancedRow(a),br=advancedRow(b);for(const r of advancedSort){const f=fieldMap.get(r.field);const av=f.kind==='identity'&&ar[r.field]?assignmentName(f.column,ar[r.field]):ar[r.field],bv=f.kind==='identity'&&br[r.field]?assignmentName(f.column,br[r.field]):br[r.field];const n=compareBoardValues(av,bv,r.kind,r.direction);if(n)return n;}}return (sort==='Name'?a.name.localeCompare(b.name):sort==='Due date'?String(val(a,dueCol)||'9999').localeCompare(String(val(b,dueCol)||'9999')):(a.position??0)-(b.position??0))||a.id.localeCompare(b.id);};
  const visible=s.items.filter(filtered).sort(order);
  const exactCol=(name,kind)=>s.columns.find(c=>c.name.toLowerCase()===name&&c.kind===kind);
  const governanceColumns={probability:exactCol('probability','rating'),impact:exactCol('impact','rating'),target:exactCol('target','number'),current:exactCol('current value','number'),unit:exactCol('unit','text'),planned:exactCol('planned amount','number'),actual:exactCol('actual amount','number'),currency:exactCol('currency','text')};
  const riskReady=!!(governanceColumns.probability&&governanceColumns.impact),goalReady=!!(governanceColumns.target&&governanceColumns.current&&governanceColumns.unit),budgetReady=!!(governanceColumns.planned&&governanceColumns.actual&&governanceColumns.currency);
  const visibleIds=new Set(visible.map(i=>i.id));for(const i of visible){let p=i.parent_id;const seen=new Set();while(p&&!seen.has(p)){seen.add(p);visibleIds.add(p);p=s.items.find(x=>x.id===p)?.parent_id;}}
  const tabs=make('div','os-v1-views');for(const m of ['Table','Kanban','Timeline','Calendar','Cards','Chart','Gantt','Workload','Pivot','My Work',...((riskReady||goalReady||budgetReady||mode==='Governance')?['Governance']:[])]){const tab=button(m,'os-v1-tab'+(m===mode?' active':''),()=>{chosen.clear();selectedView=null;hiddenColumns.clear();if(m==='My Work')run(e=>loadWork(e));else{mode=m;draw();}});tab.setAttribute('aria-pressed',String(m===mode&&!selectedView));tabs.append(tab);}body.append(tabs);
  const saved=s.saved_views||[],shared=s.shared_views||[],viewBar=make('div','os-v1-controls os-v1-saved-views');viewBar.append(make('span','os-v1-note','Personal views'));
  function openSaved(v){resetAdvanced();advancedBoard=active;advancedRules=Array.isArray(v.settings.advanced_rules)?v.settings.advanced_rules.map(r=>({...r})):[];advancedSort=Array.isArray(v.settings.advanced_sort)?v.settings.advanced_sort.map(r=>({...r})):[];advancedJoin=v.settings.advanced_join==='any'?'any':'all';selectedView=v.id;mode=v.kind;query=v.settings.query;filter=v.settings.filter;sort=v.settings.sort;hiddenColumns=new Set(v.settings.hidden);if(mode==='Pivot'){pivotGroup=v.settings.pivot_group||'status';pivotNumeric=v.settings.pivot_numeric||'';}if(mode==='Workload'){capacityStart=v.settings.capacity_start||'';capacityEnd=v.settings.capacity_end||'';capacityPerDay=v.settings.capacity_per_day||1;}chosen.clear();draw();}
  for(const savedView of saved){const tab=button(savedView.name,'os-v1-tab'+(selectedView===savedView.id?' active':''),()=>openSaved(savedView));tab.setAttribute('aria-pressed',String(selectedView===savedView.id));viewBar.append(tab);}
  viewBar.append(make('span','os-v1-note','Shared views'));
  for(const v of shared){const tab=button(v.name,'os-v1-tab'+(selectedView===v.id?' active':''),()=>openSaved(v));tab.setAttribute('aria-pressed',String(selectedView===v.id));viewBar.append(tab);}
  if(mode!=='My Work'&&mode!=='Governance'){
   const settings=()=>({query:query.slice(0,120),filter,sort,hidden:[...hiddenColumns].filter(id=>s.columns.some(c=>c.id===id)),advanced_rules:advancedRules.map(r=>({...r,value:['empty','not_empty'].includes(r.op)?'':r.value})),advanced_sort:advancedSort,advanced_join:advancedJoin});
   const sharedSettings=()=>({...settings(),...(mode==='Pivot'?{pivot_group:pivotGroup,pivot_numeric:pivotNumeric}:{}),...(mode==='Workload'&&capacityStart&&capacityEnd?{capacity_start:capacityStart,capacity_end:capacityEnd,capacity_per_day:capacityPerDay}:{})});
   if(!['Gantt','Workload','Pivot'].includes(mode))viewBar.append(button('Save as view','os-v1-secondary',()=>{const name=ask('Personal view name');if(!name)return;run(async e=>{const v=await api('save_view',active,{name,kind:mode,settings:settings()});if(e!==epoch)return;selectedView=v.id;await refresh(e);});}));
   if(ctx.role==='owner')viewBar.append(button('Save shared view','os-v1-secondary',()=>{const name=ask('Shared view name');if(!name||!window.confirm('Share these view settings with everyone who has access to this board?'))return;run(async e=>{const v=await api('shared_view_save',active,{name,kind:mode,settings:sharedSettings()});if(e!==epoch)return;selectedView=v.id;await refresh(e);});}));
   if(selectedView){const current=saved.find(v=>v.id===selectedView)||shared.find(v=>v.id===selectedView);if(current){const isShared=shared.some(v=>v.id===current.id),canChange=!isShared||ctx.role==='owner',op=isShared?'shared_view_save':'save_view',archive=isShared?'shared_view_archive':'archive_view',config=isShared?sharedSettings:settings;if(canChange)viewBar.append(button('Update view','os-v1-secondary',()=>mutate(op,{view_id:current.id,name:current.name,kind:mode,settings:config()})),button('Rename view','os-v1-secondary',()=>{const name=ask('View name',current.name);if(name)mutate(op,{view_id:current.id,name,kind:mode,settings:config()});}),button('Archive view','os-v1-secondary',()=>{if(window.confirm('Archive this '+(isShared?'shared':'personal')+' view? Board records will not change.')){selectedView=null;mutate(archive,{view_id:current.id});}}));}}
   if(mode==='Table')viewBar.append(button('Choose columns','os-v1-secondary',()=>{const panel=editorPanel('Visible columns');panel.append(make('p','os-v1-note','Presentation only. Hiding columns is not an access restriction. Save your personal view to keep these choices.'));for(const c of s.columns){const label=make('label','os-v1-controls'),check=make('input');check.type='checkbox';check.checked=!hiddenColumns.has(c.id);check.setAttribute('aria-label','Show '+c.name);check.addEventListener('change',()=>{if(check.checked)hiddenColumns.delete(c.id);else hiddenColumns.add(c.id);});label.append(check,make('span','',c.name));panel.append(label);}panel.append(button('Apply columns','os-v1-primary',()=>draw()));}));
  }body.append(viewBar);
  const toolbar=make('div','os-v1-controls');
  const search=make('input','input os-v1-search');search.type='search';search.maxLength=120;search.placeholder='Search connected items';search.value=query;search.setAttribute('aria-label','Search connected items');search.addEventListener('change',()=>{query=search.value;chosen.clear();draw();});search.addEventListener('keydown',e=>{if(e.key==='Enter'){query=search.value;chosen.clear();draw();}});toolbar.append(search);
  function select(label,options,value,onchange){const f=make('select','os-v1-select');f.setAttribute('aria-label',label);for(const [v,n] of options){const o=make('option','',n);o.value=v;f.append(o);}f.value=value;f.addEventListener('change',()=>onchange(f.value));return f;}
  toolbar.append(select('Connected status filter',[['','All statuses'],...statuses.map(v=>[v,v])],filter,v=>{filter=v;chosen.clear();draw();}),select('Connected sort',['Position','Name','Due date'].map(v=>[v,v]),sort,v=>{sort=v;draw();}));
  function showAdvancedFilters(){
   const panel=editorPanel('Advanced filters and sorting');panel.append(make('p','os-v1-note','Combine up to five conditions and two sort fields. Conditions are applied in addition to search and the quick status filter. Save or update a personal/shared view to retain these conditions and sorts. They do not alter records or permissions.'));
   const form=make('form','os-v1-settings-form'),ruleBox=make('div'),sortBox=make('div');const join=select('Match conditions',[['all','Match all (AND)'],['any','Match any (OR)']],advancedJoin,()=>{});form.append(join,ruleBox);
   let rules=advancedRules.map(r=>({...r})),sorts=advancedSort.map(r=>({...r})),ruleEditors=[],sortEditors=[];
   const fields=advancedFields.map(f=>[f.id,f.name]);
   function drawRules(){ruleBox.replaceChildren();ruleEditors=[];rules.forEach((r,index)=>{
    const row=make('div','os-v1-controls'),field=select('Condition '+(index+1)+' column',fields,r.field,v=>{rules[index]={field:v,kind:fieldMap.get(v).kind,op:'empty',value:''};drawRules();});const f=fieldMap.get(r.field)||advancedFields[0],ops=[['empty','Is empty'],['not_empty','Is not empty'],['eq','Equals'],['neq','Does not equal'],...(f.kind==='text'?[['contains','Contains']]:['number','date'].includes(f.kind)?[['lt','Less than / before'],['lte','At most / on or before'],['gt','Greater than / after'],['gte','At least / on or after']]:[])];
    const op=select('Condition '+(index+1)+' operator',ops,r.op,v=>{r.op=v;drawRules();});let value;if(f.kind==='identity'){value=select('Condition '+(index+1)+' value',[['','Choose assignment'],...identityOptions(f.column)],String(r.value??''),v=>{r.value=v;});}else{value=make('input','input');value.type=f.kind==='number'?'number':f.kind==='date'?'date':'text';if(f.kind==='number')value.step='any';value.maxLength=120;value.setAttribute('aria-label','Condition '+(index+1)+' value');value.value=String(r.value??'');value.addEventListener('input',()=>{r.value=value.value;});}
    value.disabled=['empty','not_empty'].includes(r.op);row.append(field,op,value,button('Remove condition '+(index+1),'os-v1-secondary',()=>{rules.splice(index,1);drawRules();}));ruleBox.append(row);ruleEditors.push({field,op,value});
   });}
   function drawSorts(){sortBox.replaceChildren();sortEditors=[];sorts.forEach((r,index)=>{const row=make('div','os-v1-controls'),field=select('Sort '+(index+1)+' column',fields,r.field,v=>{r.field=v;r.kind=fieldMap.get(v).kind;}),direction=select('Sort '+(index+1)+' direction',[['asc','Ascending'],['desc','Descending']],r.direction,v=>{r.direction=v;});row.append(field,direction,button('Remove sort '+(index+1),'os-v1-secondary',()=>{sorts.splice(index,1);drawSorts();}));sortBox.append(row);sortEditors.push({field,direction});});}
   form.append(button('+ Condition','os-v1-secondary',()=>{if(rules.length>=5)return;rules.push({field:'name',kind:'text',op:'contains',value:''});drawRules();}),make('h4','','Sort priority'),sortBox,button('+ Sort field','os-v1-secondary',()=>{if(sorts.length>=2)return;sorts.push({field:'name',kind:'text',direction:'asc'});drawSorts();}));drawRules();drawSorts();
   const apply=make('button','os-v1-primary','Apply advanced filters');apply.type='submit';form.append(apply,button('Cancel','os-v1-secondary',()=>panel.remove()));form.addEventListener('submit',ev=>{ev.preventDefault();const next=[];for(const r of ruleEditors){const f=fieldMap.get(r.field.value),op=r.op.value,raw=r.value.value;let value=raw;if(!['empty','not_empty'].includes(op)){if(!raw.trim()){notice.textContent='Enter a condition value.';return;}if(f.kind==='number'){value=Number(raw);if(!Number.isFinite(value)){notice.textContent='Enter a valid number.';return;}}}next.push({field:f.id,kind:f.kind,op,value});}const order=sortEditors.map(r=>({field:r.field.value,kind:fieldMap.get(r.field.value).kind,direction:r.direction.value}));if(new Set(order.map(r=>r.field)).size!==order.length){notice.textContent='Choose different sort columns.';return;}advancedRules=next;advancedJoin=join.value;advancedSort=order;chosen.clear();draw();});panel.append(form);
  }
  toolbar.append(button('Advanced filters'+(advancedRules.length?' ('+advancedRules.length+')':''),'os-v1-secondary',showAdvancedFilters));if(advancedRules.length||advancedSort.length)toolbar.append(button('Clear advanced filters','os-v1-secondary',()=>{resetAdvanced();chosen.clear();draw();}));
  toolbar.append(make('span','os-v1-note',visible.length+' of '+s.items.length+' items'));body.append(toolbar);
  const stats=make('div','os-v1-stats');for(const t of [s.items.length+' items',s.items.filter(i=>stateOf(i)==='Done').length+' completed',s.items.filter(i=>stateOf(i)==='Stuck').length+' blocked'])stats.append(make('span','',t));body.append(stats);
  if(edit&&mode==='Table'){
   const bulk=make('div','os-v1-controls os-v2-bulk-toolbar');const count=make('span','os-v1-note',chosen.size+' selected');
   bulk.append(count,button('Select visible','os-v1-secondary',()=>{for(const i of visible.slice(0,100))chosen.add(i.id);draw();}),button('Clear selection','os-v1-secondary',()=>{chosen.clear();draw();}));
   if(statusCol){const apply=select('Bulk status',[['','Set selected status…'],...statuses.map(v=>[v,v])],'',v=>{if(!v)return;if(!chosen.size){notice.textContent='Select items first';return;}if(chosen.size>100){notice.textContent='Select at most 100 items';return;}const item_ids=[...chosen];mutate('bulk_set_cell',{item_ids,column_id:statusCol.id,value:v});});bulk.append(apply);}
   function selectedRows(){const rows=visible.filter(i=>chosen.has(i.id));if(!rows.length||rows.length>100||rows.length!==chosen.size){notice.textContent='Select 1–100 items matching the current filters.';return null;}return rows;}
   const fill=button('Edit selected field','os-v1-secondary',()=>{
    const rows=selectedRows();if(!rows)return;
    const columns=s.columns.filter(c=>!hiddenColumns.has(c.id)&&['text','person','number','date','checkbox','link'].includes(c.kind));
    const panel=editorPanel('Edit selected field');panel.append(make('p','os-v1-note','Set one supported field on '+rows.length+' selected items in one transaction. This overwrites the existing value; completion gates and permissions still apply.'));
    if(!columns.length){panel.append(make('p','','No supported visible fields on this board.'),button('Close','os-v1-secondary',()=>panel.remove()));return;}
    const form=make('form','os-v1-settings-form'),col=select('Bulk field',columns.map(c=>[c.id,c.name]),columns[0].id,renderValue),holder=make('div'),clear=make('input');clear.type='checkbox';clear.setAttribute('aria-label','Clear selected field values');const clearLabel=make('label','os-v1-controls','Clear selected field values');clearLabel.prepend(clear);
    let field=null;
    function renderValue(){const c=columns.find(c=>c.id===col.value);holder.replaceChildren();if(c.kind==='checkbox'){field=select('Bulk field value',[['true','Checked'],['false','Unchecked']],'true',()=>{});}else{field=make('input','input');field.type=c.kind==='number'?'number':c.kind==='date'?'date':c.kind==='link'?'url':'text';field.maxLength=4000;if(c.kind==='number')field.step='any';field.setAttribute('aria-label','Bulk field value');}field.required=!clear.checked;field.disabled=clear.checked;holder.append(field);}
    clear.addEventListener('change',()=>{field.disabled=clear.checked;field.required=!clear.checked;});renderValue();
    const save=make('button','os-v1-primary','Apply selected field');save.type='submit';form.append(make('label','','Field'),col,make('label','','New value'),holder,clearLabel,save,button('Cancel','os-v1-secondary',()=>panel.remove()));
    form.addEventListener('submit',e=>{e.preventDefault();const c=columns.find(c=>c.id===col.value);if(!c||busy)return;let v=null;if(!clear.checked){v=c.kind==='checkbox'?field.value==='true':c.kind==='number'?Number(field.value):field.value;if(field.value===''||!validConnectedValue(c.kind,v)){notice.textContent='Enter a valid field value or select clear.';return;}}if(!window.confirm((clear.checked?'Clear ':'Set ')+c.name+' for '+rows.length+' selected items?'))return;mutate('bulk_set_cell',{item_ids:rows.map(i=>i.id),column_id:c.id,value:v});});panel.append(form);col.focus();
   });
   const copy=button('Copy selected rows','os-v1-secondary',()=>{
    const rows=selectedRows();if(!rows)return;
    const columns=s.columns.filter(c=>!hiddenColumns.has(c.id));
    const cell=(i,c)=>{const raw=values.get(i.id+':'+c.id);if(c.kind==='connect_board')return connections.get(i.id+':'+c.id)?.target_name||'';if(['member','team'].includes(c.kind))return raw?assignmentName(c,raw):'';if(raw===null||raw===undefined)return '';return typeof raw==='number'?raw:formatValue(raw);};
    const tsv=[['Item',...columns.map(c=>c.name)],...rows.map(i=>[i.name,...columns.map(c=>cell(i,c))])].map(row=>row.map(clipboardTsvCell).join('\t')).join('\n');
    const panel=editorPanel('Copy selected rows');panel.append(make('p','os-v1-note',rows.length+' selected rows and '+columns.length+' visible columns. Spreadsheet-safe text; formulas are not executed. Nothing is sent to another service.'));
    const data=make('textarea','input');data.value=tsv;data.readOnly=true;data.rows=Math.min(12,rows.length+2);data.setAttribute('aria-label','Selected rows TSV');const result=make('p','os-v1-note');result.setAttribute('aria-live','polite');panel.append(data,button('Copy to clipboard','os-v1-primary',async()=>{try{await navigator.clipboard.writeText(tsv);result.textContent='Copied to clipboard.';}catch{data.focus();data.select();result.textContent='Clipboard unavailable. Press Ctrl+C or Cmd+C to copy the selected text.';}}),button('Close copy panel','os-v1-secondary',()=>panel.remove()),result);data.focus();data.select();
   });
   const paste=button('Paste cells','os-v1-secondary',()=>{
    if(busy)return;
    const columns=s.columns.filter(c=>!hiddenColumns.has(c.id)),tables=[...body.querySelectorAll('.os-v1-board-content .os-v1-group tbody')],rowGroups=tables.map(t=>[...t.rows].map(r=>s.items.find(i=>i.id===r.querySelector('[data-connected-item]')?.dataset.connectedItem)).filter(Boolean)).filter(r=>r.length);
    const rows=rowGroups.flat(),panel=editorPanel('Paste spreadsheet cells');
    panel.append(make('p','os-v1-note','Choose the first visible item and column. Paste tab-separated cells without headers; blanks clear values. Up to 100 cells within one displayed group. Text, people (text), numbers, dates, checkboxes and links only. Review before applying.'));
    if(!rows.length||!columns.length){panel.append(make('p','','No visible cells to edit.'),button('Close','os-v1-secondary',()=>panel.remove()));return;}
    const start=select('Paste starting item',rows.map(i=>[i.id,i.name]),rows[0].id,resetPreview),column=select('Paste starting column',columns.map(c=>[c.id,c.name]),columns[0].id,resetPreview),input=make('textarea','input');input.rows=5;input.setAttribute('aria-label','Spreadsheet TSV to paste');input.placeholder='Paste cells here';
    const result=make('div'),apply=button('Apply cell patch','os-v1-primary',()=>{if(!patch||busy)return;commitPatch(patch);});apply.disabled=true;
    let patch=null;function resetPreview(){patch=null;apply.disabled=true;result.replaceChildren();}
    input.addEventListener('input',resetPreview);
    const preview=button('Preview cell patch','os-v1-secondary',()=>{resetPreview();try{const matrix=parseGridPaste(input.value),group=rowGroups.find(g=>g.some(i=>i.id===start.value)),rowIndex=group.findIndex(i=>i.id===start.value),colIndex=columns.findIndex(c=>c.id===column.value);
     if(rowIndex+matrix.length>group.length||colIndex+matrix[0].length>columns.length)throw Error('Paste exceeds visible rows or columns in this group.');
     const next=[],list=make('div');for(let y=0;y<matrix.length;y++)for(let x=0;x<matrix[y].length;x++){const i=group[rowIndex+y],c=columns[colIndex+x],value=parseGridPasteValue(c.kind,matrix[y][x]),expected=values.get(i.id+':'+c.id)??null;next.push({item_id:i.id,column_id:c.id,expected,value});list.append(make('p','os-v1-note',i.name+' / '+c.name+': '+formatValue(expected)+' → '+formatValue(value)));}
     if(new TextEncoder().encode(JSON.stringify({cells:next})).length>30000)throw Error('Patch payload too large; paste fewer cells.');patch=next;result.append(make('strong','',next.length+' cells to update'),list);apply.disabled=false;
    }catch(e){result.append(make('p','os-v1-save-error',e.message));}});
    panel.append(start,column,input,preview,result,apply,button('Cancel paste','os-v1-secondary',()=>panel.remove()));input.focus();
   });
   if(patchHistory.board!==active){clearPatchHistory();patchHistory.board=active;}
   const undo=button('Undo paste','os-v1-secondary',()=>{const patch=patchHistory.undo.at(-1);if(patch&&!busy)commitPatch(patch,'undo');});
   const redo=button('Redo paste','os-v1-secondary',()=>{const patch=patchHistory.redo.at(-1);if(patch&&!busy)commitPatch(patch,'redo');});
   undo.disabled=!patchHistory.undo.length;redo.disabled=!patchHistory.redo.length;
   undo.title='Undo last committed spreadsheet paste (current board session only)';redo.title='Redo last undone spreadsheet paste (current board session only)';
   fill.disabled=copy.disabled=!chosen.size;bulk.append(fill,copy,paste,undo,redo,button('Duplicate selected','os-v1-secondary',()=>{const item_ids=[...chosen];if(!item_ids.length||item_ids.length>100){notice.textContent='Select 1–100 leaf items';return;}if(s.items.some(i=>item_ids.includes(i.parent_id))){notice.textContent='Only leaf items can be duplicated in this release';return;}if(window.confirm('Copy selected items and cell values? Updates, files and dependencies are not copied.')){chosen.clear();mutate('duplicate_items',{item_ids});}}));body.append(bulk);
  }
  const boardArea=make('div','os-v1-board-content');body.append(boardArea);
  // Native table semantics remain intact. Arrow keys move only from a focused
  // cell, never from a text editor or select where they have native meaning.
  if(mode==='Table'){
   boardArea.append(make('p','os-v1-note os-v2-grid-hint','Keyboard: focus a cell, use arrow keys to move, Enter to open its first control. Tab follows normal form navigation.'));
   boardArea.addEventListener('focusin',e=>{const cell=e.target.closest('td[data-os-grid-cell]');if(!cell)return;const group=cell.closest('tbody');for(const td of group.querySelectorAll('td[data-os-grid-cell][tabindex="0"]'))td.tabIndex=-1;cell.tabIndex=0;});
   boardArea.addEventListener('keydown',e=>{const cell=e.target;if(!cell.matches?.('td[data-os-grid-cell]'))return;const row=cell.parentElement,group=row.parentElement;let target=null;
    if(e.key==='ArrowLeft')target=row.cells[cell.cellIndex-1];else if(e.key==='ArrowRight')target=row.cells[cell.cellIndex+1];else if(e.key==='ArrowUp')target=group.rows[row.sectionRowIndex-1]?.cells[cell.cellIndex];else if(e.key==='ArrowDown')target=group.rows[row.sectionRowIndex+1]?.cells[cell.cellIndex];else if(e.key==='Home')target=row.cells[0];else if(e.key==='End')target=row.cells[row.cells.length-1];else if(e.key==='Enter')target=cell.querySelector('button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled])');else return;
    e.preventDefault();target?.focus();
   });
  }
  const statusCss=v=>({'Not started':'idle','Working on it':'working','Stuck':'stuck','Done':'done'}[v]||'idle');

  function itemDetails(i){
   const section=make('section','os-v1-connected-details');section.append(make('h3','',i.name));
   const updates=s.updates.filter(x=>x.item_id===i.id);section.append(make('h4','','Updates'));if(!updates.length)section.append(make('p','os-v1-note','No updates yet.'));
   function thread(parent,level=0){for(const u of updates.filter(x=>(x.parent_id||null)===parent)){
    const entry=make('div','os-v1-update');entry.style.marginLeft=Math.min(level,5)*16+'px';entry.append(make('p','',u.source_author+': '+u.body));
    if(edit)entry.append(button('Reply','os-v1-secondary',()=>{entry.querySelector('.os-v2-reply-form')?.remove();const form=make('form','os-v2-reply-form'),reply=make('textarea','input');reply.required=true;reply.maxLength=4000;reply.setAttribute('aria-label','Reply to update');const send=make('button','os-v1-primary','Post reply');send.type='submit';form.append(reply,send,button('Cancel reply','os-v1-secondary',()=>form.remove()));form.addEventListener('submit',ev=>{ev.preventDefault();const value=reply.value.trim();if(value)mutate('post_update',{item_id:i.id,parent_id:u.id,body:value});});entry.append(form);reply.focus();}));
    section.append(entry);if(level<15)thread(u.id,level+1);
   }}thread(null);
   section.append(make('h4','','Approvals'),make('p','os-v1-note','A different workspace owner must approve or reject; requesters may withdraw. An optional completion gate requires fresh approval of the saved item evidence before Done and blocks edits to completed item cells, title, attachments and dependencies until reopened.'));
   const approvalPanel=make('div','os-v1-settings-panel');
   const boardId=active,itemId=i.id;
   async function loadApprovals(e){const data=await api('approval_list',boardId,{item_id:itemId});if(e!==epoch||!section.isConnected||active!==boardId)return;
    approvalPanel.replaceChildren();
    approvalPanel.append(button('Refresh approval history','os-v1-secondary',()=>run(loadApprovals)));
    async function send(ticket,operation,payload){await api(operation,boardId,{item_id:itemId,...payload});await loadApprovals(ticket);}
    if(data.gate){const g=data.gate;approvalPanel.append(make('strong',g.required&&!g.satisfied?'os-v1-schedule-conflict':'os-v1-note',g.required?(g.satisfied?'Completion gate: current approval verified':'Completion gate: independent approval required'):'Completion gate: not required'));
     if(g.recorded_at)approvalPanel.append(make('p','os-v1-note',g.reason+' · '+g.recorded_by+' · '+new Date(g.recorded_at).toLocaleString()));
     if(g.can_manage)approvalPanel.append(button(g.required?'Disable completion gate':'Require approval before Done','os-v1-secondary',()=>{const reason=ask(g.required?'Reason to waive gate':'Reason to require approval');if(reason)run(e=>send(e,'approval_gate_set',{required:!g.required,reason}));}));
    }
    if(data.can_request)approvalPanel.append(button('Request approval','os-v1-primary',()=>{const note=ask('What should the reviewer approve?');if(note)run(e=>send(e,'approval_request',{note}));}));
    if(!data.requests.length)approvalPanel.append(make('p','os-v1-note','No approval requests recorded.'));
    for(const r of data.requests){const row=make('div','os-v1-team-card');row.append(make('strong','',r.decision.toUpperCase()),make('p','',r.request_note),make('p','os-v1-note','Requested by '+r.requested_by+' · '+new Date(r.requested_at).toLocaleString()));
     if(r.decision!=='pending')row.append(make('p','',r.decision_note),make('p','os-v1-note','Decided by '+r.decided_by+' · '+new Date(r.decided_at).toLocaleString()));
     const act=(decision,label)=>button(label,'os-v1-secondary',()=>{const note=ask('Reason for '+label.toLowerCase());if(note)run(e=>send(e,'approval_decide',{request_id:r.id,decision,note}));});
     if(r.can_decide)row.append(act('approved','Approve request'),act('rejected','Reject request'));
     if(r.can_withdraw)row.append(act('withdrawn','Withdraw request'));
     approvalPanel.append(row);
    }
   }
   approvalPanel.append(button('Load approval history','os-v1-secondary',()=>run(loadApprovals)));section.append(approvalPanel);
   section.append(make('h4','','Attachments'));
   for(const a of s.attachments.filter(x=>x.item_id===i.id)){
    const line=make('div','os-v1-controls');line.append(make('span','',a.filename+' · '+(a.bytes??0)+' bytes'));
    if(a.state==='available')line.append(button('Download '+a.filename,'os-v1-secondary',()=>run(async e=>{
     const result=await api('download_attachment',active,{attachment_id:a.id});if(e!==epoch)return;
     const bytes=Uint8Array.from(atob(result.base64),v=>v.charCodeAt(0));const hash=await crypto.subtle.digest('SHA-256',bytes);const hex=Array.from(new Uint8Array(hash),x=>x.toString(16).padStart(2,'0')).join('');
     if(hex!==result.sha256||bytes.length!==Number(result.bytes))throw Error('File integrity check failed');
     const url=URL.createObjectURL(new Blob([bytes],{type:'application/octet-stream'}));const anchor=document.createElement('a');anchor.href=url;anchor.download=result.filename;document.body.append(anchor);anchor.click();anchor.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
    })));section.append(line);
   }
   if(edit){const file=make('input','input');file.type='file';file.setAttribute('aria-label','Upload attachment');section.append(file,make('p','os-v1-note','Maximum 256 KiB per active attachment; 10 MiB per active dataset.'),button('Upload file','os-v1-secondary',()=>{const f=file.files?.[0];if(!f||f.size<1||f.size>262144){notice.textContent='Choose a file between 1 byte and 256 KiB';return;}run(async e=>{const bytes=new Uint8Array(await f.arrayBuffer());let raw='';for(let n=0;n<bytes.length;n+=8192)raw+=String.fromCharCode(...bytes.subarray(n,n+8192));await api('upload_attachment',active,{item_id:i.id,filename:f.name,base64:btoa(raw)});if(e===epoch){await refresh(e);for(const target of body.querySelectorAll('[data-connected-item]'))if(target.dataset.connectedItem===i.id){target.click();break;}}});}));}
   section.append(make('h4','','Dependencies'));
   for(const d of (s.dependencies||[]).filter(d=>d.item_id===i.id)){const pred=s.items.find(x=>x.id===d.predecessor_id);const line=make('div','os-v1-controls');line.append(make('span','','Depends on: '+(pred?.name||'Unavailable')));if(edit)line.append(button('Remove dependency','os-v1-secondary',()=>mutate('remove_dependency',{item_id:i.id,predecessor_id:d.predecessor_id})));section.append(line);}
   if(edit){const available=s.items.filter(x=>x.id!==i.id&&!(s.dependencies||[]).some(d=>d.item_id===i.id&&d.predecessor_id===x.id));section.append(select('Add predecessor',[['','Choose predecessor…'],...available.map(x=>[x.id,x.name])],'',v=>{if(v)mutate('add_dependency',{item_id:i.id,predecessor_id:v});}));}
   if(edit){const comment=make('textarea','input');comment.setAttribute('aria-label','Connected update');section.append(comment,button('Post update','os-v1-primary',()=>{if(comment.value.trim())mutate('post_update',{item_id:i.id,body:comment.value.trim()});}),button('+ Subitem','os-v1-secondary',()=>{const name=ask('Subitem name');if(name)mutate('create_item',{name,group_id:i.group_id,parent_id:i.id});}),button('Rename item','os-v1-secondary',()=>{const name=ask('Item name',i.name);if(name)mutate('rename_item',{item_id:i.id,name});}),button('Remove item','os-v1-secondary',()=>{if(window.confirm('Remove this item from active views? An owner can restore it from the recycle bin. Remove active subitems first.'))mutate('soft_delete_item',{item_id:i.id});}));}
   const detailClose=button('Close details','os-v1-secondary',()=>{section.remove();detailOrigin?.focus();});const detailOrigin=document.activeElement;const detailHeader=make('div','os-v1-detail-sticky');detailHeader.append(make('span','os-v1-note','TASK DETAILS'),detailClose);section.prepend(detailHeader);section.setAttribute('aria-label','Task details: '+i.name);section.addEventListener('keydown',e=>{if(e.key==='Escape'){e.stopPropagation();detailClose.click();}});if(edit&&!i.parent_id&&!s.items.some(x=>x.parent_id===i.id))section.append(select('Move connected item',s.groups.map(g=>[g.id,g.name]),i.group_id,v=>mutate('move_item',{item_id:i.id,group_id:v})));body.querySelector('.os-v1-connected-details')?.remove();body.append(section);detailClose.focus({preventScroll:true});
  }
  if(mode==='Cards'){
   const cards=make('div','os-v1-kanban');for(const i of visible){const card=make('article','os-v1-task-card');card.append(button(i.name,'os-v1-itemlink',()=>itemDetails(i)),make('p','',assignee(i)),make('p','',String(val(i,dueCol)||'No deadline')));const label=make('span','os-v1-status',stateOf(i));label.style.borderLeft='4px solid '+statusLabelColor(statusCol,stateOf(i));card.append(label);cards.append(card);}if(!visible.length)cards.append(make('p','os-v1-note','No matching items'));boardArea.append(cards);return;
  }
  if(mode==='Chart'){
   const chart=make('section','os-v1-settings-panel');chart.append(make('h3','','Items by status'),make('p','os-v1-note','Counts for the currently filtered board records.'));for(const status of statuses){const n=visible.filter(i=>stateOf(i)===status).length,row=make('div','os-v1-chart-row'),track=make('div','os-v1-chart-track'),bar=make('div','os-v1-chart-bar');bar.style.width=(visible.length?n/visible.length*100:0)+'%';bar.style.backgroundColor=statusLabelColor(statusCol,status);track.append(bar);row.append(make('span','',status),track,make('strong','',String(n)));chart.append(row);}boardArea.append(chart);return;
  }
  if(mode==='Kanban'){
   if(!statusCol){boardArea.append(make('p','os-v1-note','Add a status column to enable Kanban.'));return;}
   const lanes=make('div','os-v1-kanban');for(const status of statuses){const lane=make('section','os-v1-lane');const laneTitle=make('h3','os-v1-'+statusCss(status),status);laneTitle.style.borderLeft='4px solid '+statusLabelColor(statusCol,status);lane.append(laneTitle);lane.addEventListener('dragover',e=>{if(edit&&drag)e.preventDefault();});lane.addEventListener('drop',e=>{e.preventDefault();if(edit&&drag){const id=drag;drag=null;mutate('set_cell',{item_id:id,column_id:statusCol.id,value:status});}});
   for(const i of visible.filter(i=>stateOf(i)===status)){const card=make('article','os-v1-task-card');card.draggable=edit;card.addEventListener('dragstart',e=>{drag=i.id;e.dataTransfer?.setData('text/plain',i.id);});card.addEventListener('dragend',()=>{drag=null;});card.append(button(i.name,'os-v1-itemlink',()=>itemDetails(i)),make('p','',assignee(i)),make('p','',String(val(i,dueCol)||'No deadline')));if(edit)card.append(select('Connected Kanban status for '+i.name,statuses.map(v=>[v,v]),status,v=>mutate('set_cell',{item_id:i.id,column_id:statusCol.id,value:v})));lane.append(card);}lanes.append(lane);}boardArea.append(lanes);return;
  }
  if(mode==='Governance'){
   const panel=make('section','os-v1-settings-panel');panel.append(make('h3','','Governance insights'),make('p','os-v1-note','Calculated from visible items and the exact starter-column names and types. Missing data is not assumed to be zero. Planning estimates only; no exchange rates, ledger entries or automated escalation.'));
   const gc=governanceColumns,result=governanceAnalysis(visible.map(i=>({id:i.id,status:stateOf(i),...(riskReady?{risk:{probability:val(i,gc.probability),impact:val(i,gc.impact)}}:{}),...(goalReady?{goal:{target:val(i,gc.target),current:val(i,gc.current),unit:val(i,gc.unit)}}:{}),...(budgetReady?{budget:{planned:val(i,gc.planned),actual:val(i,gc.actual),currency:val(i,gc.currency)}}:{})})));
   const fmt=n=>Number(n).toLocaleString(undefined,{maximumFractionDigits:4});
   const add=(id,detail,warn=false)=>{const i=s.items.find(x=>x.id===id);if(!i)return;const row=make('div','os-v1-navigation-row');row.append(button(i.name,'os-v1-itemlink',()=>itemDetails(i)),make('span',warn?'os-v1-schedule-conflict':'os-v1-note',detail));panel.append(row);};
   if(riskReady){const open=result.risks.filter(r=>!r.closed);panel.append(make('h4','','Risk exposure'),make('p','os-v1-note','Probability × impact, each 1–5; High ≥ 15, Medium 8–14, Low 1–7. Done marks closed, not proof of mitigation.'),make('strong','',open.filter(r=>r.severity==='High').length+' open high risks · '+open.filter(r=>r.score===null).length+' open unassessed'));
    for(const r of [...result.risks].sort((a,b)=>Number(a.closed)-Number(b.closed)||(b.score??-1)-(a.score??-1)))add(r.id,r.severity+(r.score===null?'':' · '+r.score+'/25')+(r.closed?' · Done':''),!r.closed&&r.severity==='High');}
   if(goalReady){panel.append(make('h4','','Objective measurement'),make('p','os-v1-note','Increasing targets only. Current ÷ positive target; no combined percentage across units.'));for(const r of result.goals)add(r.id,r.progress===null?'Unmeasured':fmt(r.progress)+'% of target · '+r.unit);}
   if(budgetReady){panel.append(make('h4','','Budget variance'),make('p','os-v1-note','Actual minus planned: positive means over budget. Only complete nonnegative amounts and three-letter currency codes are grouped. Currency codes are not independently validated; no mixed-currency totals.'));
    for(const c of result.currencies)panel.append(make('p',c.variance>0?'os-v1-schedule-conflict':'os-v1-note',c.currency+' · Planned '+fmt(c.planned)+' · Actual '+fmt(c.actual)+' · Variance '+fmt(c.variance)+' · '+c.count+' items'));
    panel.append(make('p','os-v1-note',result.budgets.filter(b=>b.variance===null).length+' incomplete budget rows'));for(const b of result.budgets)add(b.id,b.variance===null?'Incomplete budget data':b.currency+' variance '+fmt(b.variance),b.variance>0);}
   if(!riskReady&&!goalReady&&!budgetReady)panel.append(make('p','os-v1-note','Create a governance starter board or configure its matching columns.'));
   boardArea.append(panel);return;
  }
  if(mode==='Pivot'){
   const panel=make('section','os-v1-settings-panel');panel.append(make('h3','','Pivot summary'),make('p','os-v1-note','Aggregates the current filtered board. Blank numeric cells are excluded from sums and averages.'));
   const dims=[['status','Status'],['assignee','Assignee'],['group','Group'],...s.columns.filter(c=>c.kind==='dropdown').map(c=>['column:'+c.id,c.name])];
   if(!dims.some(([id])=>id===pivotGroup))pivotGroup='status';
   const nums=s.columns.filter(c=>['number','formula','rating'].includes(c.kind));if(!nums.some(c=>c.id===pivotNumeric))pivotNumeric='';
   const tools=make('div','os-v1-controls');tools.append(select('Pivot group by',dims,pivotGroup,v=>{pivotGroup=v;draw();}),select('Pivot numeric column',[['','Count only'],...nums.map(c=>[c.id,c.name])],pivotNumeric,v=>{pivotNumeric=v;draw();}));panel.append(tools);
   const numberCol=nums.find(c=>c.id===pivotNumeric),dimension=i=>pivotGroup==='status'?stateOf(i):pivotGroup==='assignee'?assignee(i):pivotGroup==='group'?(s.groups.find(g=>g.id===i.group_id)?.name||'Unknown group'):String(val(i,s.columns.find(c=>'column:'+c.id===pivotGroup))||'Blank');
   const rows=pivotSummary(visible.map(i=>({group:dimension(i),done:stateOf(i)==='Done',value:numberCol?val(i,numberCol):null})));panel.append(make('p','os-v1-note',numberCol?'Numeric summary: '+numberCol.name:'Item counts only'));
   const wrap=make('div','table-wrap'),table=make('table','os-v1-table'),head=make('thead'),tr=make('tr');for(const label of ['Group','Items','Done','Completion',...(numberCol?['Sum','Average']:[])]){const th=make('th','',label);th.scope='col';tr.append(th);}head.append(tr);table.append(head);const tb=make('tbody');for(const row of rows){const line=make('tr');for(const v of [row.group,row.total,row.done,Math.round(row.done/row.total*100)+'%',...(numberCol?[row.numeric?row.sum.toLocaleString():'—',row.numeric?(row.sum/row.numeric).toLocaleString(undefined,{maximumFractionDigits:4}):'—']:[])])line.append(make('td','',String(v)));tb.append(line);}table.append(tb);wrap.append(table);panel.append(wrap);boardArea.append(panel);return;
  }
  if(mode==='Workload'){
   const panel=make('section','os-v1-settings-panel');panel.append(make('h3','','Workload by assignee'),make('p','os-v1-note','Item count and dated calendar-day effort by assignee; not actual availability or capacity. Unassigned and free-text names remain separate.'));const counts=new Map();for(const i of visible){const name=assignee(i),r=dateRange(i),stat=counts.get(name)||{items:0,days:0,done:0};stat.items++;if(r)stat.days+=Math.round((Date.parse(r.end)-Date.parse(r.start))/86400000)+1;if(stateOf(i)==='Done')stat.done++;counts.set(name,stat);}for(const [name,stat] of [...counts].sort((a,b)=>b[1].items-a[1].items)){const row=make('div','os-v1-navigation-row');row.append(make('strong','',name),make('span','',stat.items+' items · '+stat.done+' done · '+stat.days+' dated days'));panel.append(row);}if(!counts.size)panel.append(make('p','os-v1-note','No matching items'));
   const planning=make('section','os-v1-settings-panel');planning.append(make('h3','','Capacity planning'),make('p','os-v1-note','Estimate outstanding workload within a chosen date range. Each dated task consumes one task-day per weekday. Weekends and completed tasks are excluded. Capacity is a shared assumption per displayed assignee, not actual hours, individual availability or holiday calendars.'));
   if(!capacityStart){capacityStart=new Date().toISOString().slice(0,10);capacityEnd=new Date(Date.parse(capacityStart)+6*PLAN_DAY).toISOString().slice(0,10);}
   const form=make('form','os-v1-controls'),from=make('input','input'),to=make('input','input'),daily=make('input','input');from.type=to.type='date';from.value=capacityStart;to.value=capacityEnd;daily.type='number';daily.min=1;daily.max=20;daily.step=1;daily.value=String(capacityPerDay);
   for(const [name,el] of [['Planning start',from],['Planning end',to],['Task-days per weekday',daily]]){el.required=true;el.setAttribute('aria-label',name);const label=make('label','',name);label.append(el);form.append(label);}const apply=make('button','os-v1-primary','Calculate capacity');apply.type='submit';form.append(apply);
   form.addEventListener('submit',e=>{e.preventDefault();if(from.value>to.value||Date.parse(to.value)-Date.parse(from.value)>365*PLAN_DAY){notice.textContent='Choose an ordered date range of up to 366 days.';return;}capacityStart=from.value;capacityEnd=to.value;capacityPerDay=Number(daily.value);draw();});planning.append(form);
   const capacity=summarizeCapacity(visible.map(i=>({assignee:assignee(i),range:dateRange(i),done:stateOf(i)==='Done'})),capacityStart,capacityEnd,capacityPerDay);
   for(const row of capacity){const line=make('div','os-v1-navigation-row');line.append(make('strong','',row.assignee),make('span','',row.items+' tasks · '+row.effort+' / '+row.capacity+' task-days'),make('span',row.utilization>1?'os-v1-schedule-conflict':'os-v1-note',row.utilization===null?'No weekday capacity':Math.round(row.utilization*100)+'%'+(row.utilization>1?' · over capacity':'')));planning.append(line);}if(!capacity.length)planning.append(make('p','os-v1-note','No dated outstanding work in this range.'));panel.append(planning);boardArea.append(panel);return;
  }
  if(mode==='Timeline'||mode==='Calendar'||mode==='Gantt'){
   if(!dueCol&&!timelineCol){boardArea.append(make('p','os-v1-note','Add a date column to enable scheduling.'));return;}
   const dated=visible.filter(i=>dateRange(i));const schedule=make('div','os-v1-schedule');
   const baselineCandidates=s.columns.filter(c=>['date','timeline'].includes(c.kind)&&c.id!==timelineCol?.id&&c.id!==dueCol?.id&&c.id!==startCol?.id);
   if(!baselineCandidates.some(c=>c.id===baselineColumnId))baselineColumnId='';
   const baselineCol=baselineCandidates.find(c=>c.id===baselineColumnId);
   const varianceById=new Map();
   if(mode==='Gantt'){
    const historyPanel=make('section','os-v1-settings-panel');historyPanel.append(make('h3','','Saved schedule baselines'),make('p','os-v1-note','Immutable snapshots of saved dates across the entire board. Capturing a version never changes task dates. Owner capture; authorized board readers may compare. Maximum 20 versions and 1,000 items per board.'));
    const boardId=active,history=baselineHistory?.board===boardId?baselineHistory.entries:[],saved=selectedBaseline?.board===boardId?selectedBaseline.data:null;
    const list=async e=>{const entries=await api('baseline_list',boardId);if(e!==epoch||active!==boardId)return;baselineHistory={board:boardId,entries};draw();};
    historyPanel.append(button('Load baseline history','os-v1-secondary',()=>run(list)));
    if(ctx.role==='owner')historyPanel.append(button('Capture schedule baseline','os-v1-primary',()=>{const name=ask('Baseline version name');if(!name)return;const reason=ask('Reason for capturing this schedule');if(!reason||!window.confirm('Save an immutable version of the current board schedule?'))return;run(async e=>{const r=await api('baseline_capture',boardId,{name,reason});const entries=await api('baseline_list',boardId);const data=await api('baseline_read',boardId,{id:r.id});if(e!==epoch||active!==boardId)return;baselineHistory={board:boardId,entries};selectedBaseline={board:boardId,data};draw();});}));
    if(baselineHistory?.board===boardId){if(!history.length)historyPanel.append(make('p','os-v1-note','No captured baselines.'));for(const x of history){const line=make('div','os-v1-navigation-row');line.append(button(x.name,'os-v1-itemlink',()=>run(async e=>{const data=await api('baseline_read',boardId,{id:x.id});if(e!==epoch||active!==boardId)return;selectedBaseline={board:boardId,data};draw();})),make('span','os-v1-note',new Date(x.captured_at).toLocaleString()+' · '+x.item_count+' items'));historyPanel.append(line);}}
    if(saved){const byId=new Map(saved.rows.map(r=>[r.id,r.range])),currentIds=new Set(s.items.map(i=>i.id)),comp=summarizeScheduleVariance(s.items.map(i=>({current:dateRange(i),baseline:byId.get(i.id)})));historyPanel.append(make('h4','',saved.name),make('p','os-v1-note',saved.reason+' · '+saved.captured_by),make('p','','Whole board: '+comp.compared+' compared · '+comp.late+' later · '+comp.early+' earlier · '+comp.onBaseline+' unchanged · '+comp.missing+' missing/invalid dates'),make('p','os-v1-note',s.items.filter(i=>!byId.has(i.id)).length+' new items · '+saved.rows.filter(r=>!currentIds.has(r.id)).length+' no longer active · largest late finish '+comp.maxLateDays+' days'),button('Clear saved comparison','os-v1-secondary',()=>{selectedBaseline=null;draw();}));for(const i of visible){const v=scheduleVariance(dateRange(i),byId.get(i.id));if(v)varianceById.set(i.id,v);}}
    schedule.append(historyPanel);
    const baselinePanel=make('div','os-v1-settings-panel');
    baselinePanel.append(make('h3','','Baseline comparison'),make('p','os-v1-note','Optional editable-column comparison. A selected immutable saved baseline takes precedence. Analysis never changes plan dates.'));
    const choices=[['','No baseline selected'],...baselineCandidates.map(c=>[c.id,c.name])];
    baselinePanel.append(select('Baseline date or timeline',choices,baselineColumnId,v=>{baselineColumnId=v;draw();}));
    if(!baselineCandidates.length)baselinePanel.append(make('p','os-v1-note','Add a separate Date or Timeline column for approved baseline dates.'));
    if(baselineCol&&!saved){
     const rows=visible.map(i=>{const current=dateRange(i),baseline=val(i,baselineCol),v=scheduleVariance(current,baseline);if(v)varianceById.set(i.id,v);return {current,baseline};});
     const summary=summarizeScheduleVariance(rows);
     baselinePanel.append(make('strong','',summary.compared+' of '+summary.total+' visible items compared'),make('p','os-v1-note',summary.late+' later · '+summary.early+' earlier · '+summary.onBaseline+' unchanged finish · '+summary.missing+' missing/invalid dates'));
     if(summary.maxLateDays)baselinePanel.append(make('p','os-v1-schedule-conflict','Largest finish slippage: '+summary.maxLateDays+' calendar days'));
    }
    schedule.append(baselinePanel);
   }
   const critical=mode==='Gantt'?analyzeCriticalPath(s.items.map(i=>({id:i.id,range:dateRange(i)})),s.dependencies||[]):null;const cpmRows=new Map((critical?.rows||[]).map(r=>[r.id,r]));
   if(mode==='Calendar'){
    const [yr,mo]=month.split('-').map(Number),first=new Date(Date.UTC(yr,mo-1,1)),last=new Date(Date.UTC(yr,mo,0)).getUTCDate();
    const shift=n=>{month=new Date(Date.UTC(yr,mo-1+n,1)).toISOString().slice(0,7);draw();};
    const bar=make('div','os-v1-calendar-bar');bar.append(button('‹','os-v1-secondary',()=>shift(-1)),make('strong','',first.toLocaleDateString('en',{month:'long',year:'numeric',timeZone:'UTC'})),button('›','os-v1-secondary',()=>shift(1)),button('Today','os-v1-secondary',()=>{month=new Date().toISOString().slice(0,7);draw();}));schedule.append(bar);
    const grid=make('div','os-v1-calendar-grid');for(const day of ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'])grid.append(make('strong','os-v1-calendar-weekday',day));for(let n=0;n<first.getUTCDay();n++)grid.append(make('div','os-v1-calendar-empty'));
    for(let n=1;n<=last;n++){const date=month+'-'+String(n).padStart(2,'0'),cell=make('section','os-v1-calendar-group');cell.append(make('h3','',String(n)));for(const i of dated.filter(i=>dateRange(i).start<=date&&dateRange(i).end>=date))cell.append(button(i.name,'os-v1-itemlink os-v1-'+statusCss(stateOf(i)),()=>itemDetails(i)));grid.append(cell);}schedule.append(grid);
   }else if(dated.length){
    const day=86400000,range=dated.map(i=>{const r=dateRange(i);return {i,start:Date.parse(r.start),due:Date.parse(r.end)};});const min=Math.min(...range.map(r=>r.start)),max=Math.max(min+day*6,...range.map(r=>r.due)),span=max-min+day;schedule.append(make('p','os-v1-note',new Date(min).toISOString().slice(0,10)+' — '+new Date(max).toISOString().slice(0,10)));
    for(const r of range){const row=make('div','os-v1-timeline-row'),track=make('div','os-v1-timeline-track'),bar=make('span','os-v1-'+statusCss(stateOf(r.i)));bar.style.left=100*(r.start-min)/span+'%';bar.style.width=100*(r.due-r.start+day)/span+'%';bar.title=dateRange(r.i).start+' – '+dateRange(r.i).end;track.append(bar);const title=make('div');title.append(button(r.i.name,'os-v1-itemlink',()=>itemDetails(r.i)));const deps=(s.dependencies||[]).filter(d=>d.item_id===r.i.id);if(deps.length){const labels=deps.map(d=>s.items.find(i=>i.id===d.predecessor_id)?.name||'Unavailable');title.append(make('span','os-v1-note','After: '+labels.join(', ')));if(mode==='Gantt'){const conflicts=deps.filter(d=>{const pred=s.items.find(i=>i.id===d.predecessor_id),pr=pred&&dateRange(pred);return pr&&Date.parse(pr.end)>=r.start;});if(conflicts.length)title.append(make('span','os-v1-schedule-conflict',conflicts.length+' finish-to-start conflict(s)'));}}if(mode==='Gantt'&&(baselineCol||selectedBaseline?.board===active)){const v=varianceById.get(r.i.id);if(v){const finish=v.finishDays;title.append(make('span',finish>0?'os-v1-schedule-conflict':'os-v1-note',finish>0?finish+' days later than baseline':finish<0?(-finish)+' days earlier than baseline':'On baseline finish'));}else title.append(make('span','os-v1-note','No valid baseline'));}if(mode==='Gantt'&&critical?.ok){const cp=cpmRows.get(r.i.id);if(cp){title.append(make('span',cp.slack===0?'os-v1-critical':'os-v1-note',cp.slack===0?(critical.complete?'Critical path':'Zero float · partial graph'):cp.slack+' days float'));if(cp.slack===0)bar.classList.add('os-v1-critical-bar');}}row.append(title,track);schedule.append(row);}
   }else schedule.append(make('p','os-v1-note','No dated tasks'));
   if(mode==='Gantt'){const summary=make('div','os-v1-settings-panel');summary.append(make('h3','','Critical path analysis'),make('p','os-v1-note','Dependency-only calculation for the whole board, using inclusive calendar-day durations. Planned bars still show stored dates. No automatic rescheduling, work calendars or resource constraints.'));if(!critical.ok)summary.append(make('p','os-v1-schedule-conflict',critical.reason));else{summary.append(make('strong','',(critical.complete?'Minimum dependency duration: ':'Partial graph duration: ')+critical.duration+' days'),make('p','os-v1-note',critical.rows.filter(r=>r.slack===0).length+' zero-float dated tasks · '+critical.undated+' undated tasks · '+critical.missing+' unresolved dependency edges'));if(!critical.complete)summary.append(make('p','os-v1-schedule-conflict','Incomplete schedule: missing dates or dependency endpoints prevent definitive critical-path analysis.'));}schedule.prepend(summary);}schedule.append(make('p','os-v1-note',(visible.length-dated.length)+' undated items'));boardArea.append(schedule);return;
  }
  if(mode==='My Work'){
   const panel=make('div','os-v1-schedule'),owner=make('input','input');
   owner.placeholder='Filter assignee';owner.setAttribute('aria-label','Connected assignee filter');
   const mine=make('input');mine.type='checkbox';mine.checked=onlyMine;mine.setAttribute('aria-label','Assigned to me');const mineLabel=make('label','os-v1-controls','Assigned to me (member or team)');mineLabel.prepend(mine);panel.append(make('p','os-v1-note','Workspace-wide items · authorized boards only · '+workRows.length+' loaded'+(workMore?' (more available)':'')+'. Assignment filter applies to loaded pages.'),owner,mineLabel);
   const list=make('div');panel.append(list);
   function show(){
    list.replaceChildren();
    const matches=workRows.filter(i=>{
     const matchesOwner=String(i.owner||'Unassigned').toLowerCase().includes(owner.value.toLowerCase());
     const matchesStatus=!filter||(i.status||'Not started')===filter;
     const matchesSearch=!query||[i.name,i.board_name,i.owner].some(v=>String(v||'').toLowerCase().includes(query.toLowerCase()));
     return matchesOwner&&matchesStatus&&matchesSearch&&(!onlyMine||i.assigned_to_me===true);
    });
    for(const i of matches){
     const row=make('div','os-v1-schedule-row');
     const open=button(i.name,'os-v1-itemlink',()=>run(async e=>{
      mode='Table';query='';filter='';await load(i.board_id,e);
      if(e!==epoch)return;
      for(const target of body.querySelectorAll('[data-connected-item]')){
       if(target.dataset.connectedItem===i.id){target.click();break;}
      }
     }));
     row.append(open,make('span','',i.board_name),make('span','',String(i.assigned_to_me?'Assigned to me':i.owner||'Unassigned')),make('span','',String(i.status||'Not started')+' · '+String(i.due_date||'No deadline')));
     list.append(row);
    }
   }
   owner.addEventListener('input',show);mine.addEventListener('change',()=>{onlyMine=mine.checked;show();});show();
   if(workMore)panel.append(button('Load more items','os-v1-secondary',()=>run(e=>loadWork(e,true))));
   boardArea.append(panel);return;
  }
  for(const g of s.groups){
   const section=make('article','os-v1-group'),head=make('div','os-v1-group-head');const folded=closedGroups.has(g.id)&&!query&&!filter&&!advancedRules.length;const collapse=button(folded?'▸':'▾','os-v1-icon-toggle',()=>{if(closedGroups.has(g.id))closedGroups.delete(g.id);else closedGroups.add(g.id);draw();});collapse.setAttribute('aria-label',(folded?'Expand ':'Collapse ')+g.name);collapse.setAttribute('aria-expanded',String(!folded));head.append(collapse,make('h3','',g.name),make('span','os-v1-note',(advancedRules.length||query||filter?visible.filter(i=>i.group_id===g.id).length+' of ':'')+s.items.filter(i=>i.group_id===g.id).length+' items'));if(edit)head.append(button('+ Item','os-v1-secondary',()=>{const name=ask('Item name');if(name)mutate('create_item',{name,group_id:g.id});}),button('Rename group','os-v1-secondary',()=>{const name=ask('Group name',g.name);if(name)mutate('rename_group',{group_id:g.id,name});}));head.querySelector('h3').style.color=g.color||'#4786b5';if(edit){const color=make('input','os-v1-group-color');color.type='color';color.value=g.color||'#4786b5';color.setAttribute('aria-label','Color for '+g.name);color.addEventListener('change',()=>mutate('group_color',{group_id:g.id,color:color.value}));head.append(color);const reorder=delta=>{const ids=s.groups.map(x=>x.id),i=ids.indexOf(g.id),j=i+delta;if(j<0||j>=ids.length)return;[ids[i],ids[j]]=[ids[j],ids[i]];mutate('reorder_groups',{group_ids:ids});};const up=button('↑','os-v1-icon-toggle',()=>reorder(-1)),down=button('↓','os-v1-icon-toggle',()=>reorder(1));up.setAttribute('aria-label','Move '+g.name+' up');down.setAttribute('aria-label','Move '+g.name+' down');up.disabled=s.groups[0].id===g.id;down.disabled=s.groups.at(-1).id===g.id;head.append(up,down);}section.append(head);if(folded){boardArea.append(section);continue;}
   const wrap=make('div','table-wrap'),table=make('table','os-v1-table'),thead=make('thead'),tr=make('tr');tr.append(make('th','','Item'));for(const c of s.columns.filter(c=>!hiddenColumns.has(c.id))){const th=make('th','',c.name);const display=c.config?.presentation;if(display){th.style.minWidth=Math.max(120,Math.min(600,Number(display.width)||180))+'px';th.style.textAlign=['left','center','right'].includes(display.alignment)?display.alignment:'left';if(display.description){th.title=display.description;th.setAttribute('aria-description',display.description);}}if(ctx.role==='owner'&&edit){const prefs=button('Settings','os-v1-secondary',()=>showColumnPresentation(c));prefs.setAttribute('aria-label','Column settings for '+c.name);th.append(prefs);attachColumnResize(th,c);}if(edit&&['formula','mirror'].includes(c.kind)){const setup=button('Configure','os-v1-secondary',()=>configureDerived(c));setup.setAttribute('aria-label','Configure '+c.name);th.append(setup);}if(edit&&['status','dropdown','multi_dropdown'].includes(c.kind)){const config=button('Labels','os-v1-secondary',()=>showLabelSettings(c));config.setAttribute('aria-label','Configure labels for '+c.name);th.append(config);}if(edit)th.append(button('⋯','os-v1-secondary',()=>{const action=ask('Column action: rename or position','rename');if(action==='rename'){const name=ask('Column name',c.name);if(name)mutate('rename_column',{column_id:c.id,name});}else if(action==='position'){const value=ask('Column position (0–1000000)',String(c.position??0));if(value!==null&&/^\d+$/.test(value))mutate('set_column_position',{column_id:c.id,position:Number(value)});}}));tr.append(th);}thead.append(tr);table.append(thead);
   const tbody=make('tbody'),groupItems=s.items.filter(i=>i.group_id===g.id&&visibleIds.has(i.id)).sort(order);
   function rows(parent,level){for(const i of groupItems.filter(x=>(x.parent_id||null)===parent)){
    const row=make('tr'),first=make('td');first.dataset.osGridCell='name';first.tabIndex=tbody.rows.length===0?0:-1;if(edit){const check=make('input');check.type='checkbox';check.checked=chosen.has(i.id);check.setAttribute('aria-label','Select '+i.name);check.addEventListener('change',()=>{if(check.checked){if(chosen.size>=100){check.checked=false;notice.textContent='Select at most 100 items';return;}chosen.add(i.id);}else chosen.delete(i.id);draw();});first.append(check);}const hasChildren=s.items.some(z=>z.parent_id===i.id);const collapsed=closedItems.has(i.id)&&!query&&!filter&&!advancedRules.length;if(hasChildren){const toggle=button(collapsed?'▸':'▾','os-v1-icon-toggle',()=>{if(closedItems.has(i.id))closedItems.delete(i.id);else closedItems.add(i.id);draw();});toggle.setAttribute('aria-label',(collapsed?'Expand subitems of ':'Collapse subitems of ')+i.name);toggle.setAttribute('aria-expanded',String(!collapsed));first.append(toggle);}const name=button((level?'↳ '.repeat(Math.min(level,4)):'')+i.name,'os-v1-itemlink',()=>itemDetails(i));name.dataset.connectedItem=i.id;first.append(name);if(edit){const rename=button('✎','os-v1-icon-toggle',()=>{const field=make('input','os-v1-cell');field.value=i.name;field.maxLength=180;field.setAttribute('aria-label','Rename '+i.name);name.replaceWith(field);field.focus();field.select();let cancelled=false;field.addEventListener('keydown',e=>{if(e.key==='Escape'){cancelled=true;draw();}else if(e.key==='Enter'){e.preventDefault();field.blur();}});field.addEventListener('blur',()=>{if(cancelled)return;const value=field.value.trim();if(value&&value!==i.name)mutate('rename_item',{item_id:i.id,name:value});else draw();},{once:true});});rename.setAttribute('aria-label','Edit item name '+i.name);first.append(rename);}row.append(first);
    for(const c of s.columns.filter(c=>!hiddenColumns.has(c.id))){const v=values.get(i.id+':'+c.id)??null,td=make('td');td.dataset.osGridCell=c.id;td.tabIndex=-1;const display=c.config?.presentation;if(display&&['left','center','right'].includes(display.alignment)){td.style.textAlign=display.alignment;td.dataset.alignment=display.alignment;}if(['status','dropdown'].includes(c.kind)&&v)td.style.borderLeft='3px solid '+statusLabelColor(c,v);if(c.kind==='connect_board'){const link=connections.get(i.id+':'+c.id);if(link)td.append(button(link.target_name,'os-v1-itemlink',()=>openBoard(link.target_board_id,link.target_item_id)));else td.append(make('span','os-v1-note','—'));if(edit){const choose=button(link?'Change':'Connect','os-v1-secondary',()=>chooseConnection(i,c));choose.setAttribute('aria-label','Connect '+c.name+' for '+i.name);td.append(choose);}}
    else if(['member','team'].includes(c.kind)){if(!edit)td.textContent=assignmentName(c,v);else{const field=make('select','os-v1-select');field.setAttribute('aria-label',c.name+' for '+i.name);const blank=make('option','','Unassigned');blank.value='';field.append(blank);for(const [id,label] of identityOptions(c)){const o=make('option','',label);o.value=id;field.append(o);}field.value=v??'';field.addEventListener('change',()=>mutate('set_cell',{item_id:i.id,column_id:c.id,value:field.value||null}));td.append(field);}}
    else if(['formula','mirror','item_id'].includes(c.kind)){td.textContent=formatValue(v);td.setAttribute('aria-label',c.name+' for '+i.name);}
    else if(['tags','multi_dropdown','priority','progress','week','location','world_clock','time_minutes'].includes(c.kind)){
     const title=c.name+' for '+i.name;
     const format=()=>{if(v===null||v==='')return '—';if(c.kind==='progress')return v+'%';if(c.kind==='time_minutes')return Math.floor(v/60)+'h '+(v%60)+'m';if(c.kind==='world_clock'){try{return new Intl.DateTimeFormat('en',{timeZone:v,hour:'2-digit',minute:'2-digit',timeZoneName:'short'}).format(new Date())+' · '+v;}catch{return String(v);}}return formatValue(v);};
     const display=make('span','os-v1-native-value',format());td.append(display);
     if(edit){const editField=button('Edit','os-v1-secondary',()=>{
       const form=make('form','os-v1-native-editor');let input;
       if(c.kind==='multi_dropdown'){input=make('select','os-v1-select');input.multiple=true;input.size=Math.min(6,Math.max(2,connectedLabels(c).length));for(const label of connectedLabels(c)){const o=make('option','',label.name);o.value=label.name;o.selected=Array.isArray(v)&&v.includes(label.name);input.append(o);}}
       else if(c.kind==='priority'){input=make('select','os-v1-select');for(const label of ['','Low','Medium','High','Urgent']){const o=make('option','',label||'None');o.value=label;input.append(o);}input.value=v??'';}
       else if(c.kind==='tags'){input=make('textarea','os-v1-cell');input.rows=3;input.maxLength=1620;input.placeholder='One tag per line';input.value=Array.isArray(v)?v.join('\n'):'';}
       else{input=make('input','os-v1-cell');input.value=v??'';if(['progress','time_minutes'].includes(c.kind)){input.type='number';input.min=0;input.max=c.kind==='progress'?100:525600;input.step=1;}else if(c.kind==='week'){input.placeholder='YYYY-Www';input.maxLength=8;}else if(c.kind==='world_clock'){input.placeholder='Asia/Singapore';input.maxLength=100;}else{input.placeholder='Address';input.maxLength=500;}}
       input.setAttribute('aria-label',title);const label=make('label','',c.kind==='time_minutes'?'Minutes':c.kind==='tags'?'One tag per line':c.kind==='multi_dropdown'?'Select choices (Ctrl / Cmd for multiple)':c.kind==='progress'?'Percent (0–100)':c.name);label.append(input);
       const save=make('button','os-v1-primary','Save value');save.type='submit';form.append(label,save,button('Cancel','os-v1-secondary',()=>draw()));
       form.addEventListener('submit',ev=>{ev.preventDefault();let value=c.kind==='multi_dropdown'?[...input.selectedOptions].map(o=>o.value):c.kind==='tags'?input.value.split(/\r?\n/).map(t=>t.trim()).filter(Boolean):['progress','time_minutes'].includes(c.kind)?(input.value===''?null:Number(input.value)):input.value.trim();if(!validConnectedValue(c.kind,value)){notice.textContent='Invalid value for '+c.name;return;}mutate('set_cell',{item_id:i.id,column_id:c.id,value});});
       td.replaceChildren(form);input.focus();
     });editField.setAttribute('aria-label','Edit '+title);td.append(editField);}
    }
    else if(c.kind==='timeline'){if(!edit)td.textContent=formatValue(v);else{const range=make('div','os-v1-date-range'),from=make('input','os-v1-cell'),to=make('input','os-v1-cell');from.type=to.type='date';from.value=v?.start||'';to.value=v?.end||'';from.setAttribute('aria-label',c.name+' start for '+i.name);to.setAttribute('aria-label',c.name+' end for '+i.name);range.append(from,to,button('Set range','os-v1-secondary',()=>{if(!from.value&&!to.value)mutate('set_cell',{item_id:i.id,column_id:c.id,value:null});else if(from.value&&to.value&&from.value<=to.value)mutate('set_cell',{item_id:i.id,column_id:c.id,value:{start:from.value,end:to.value}});else notice.textContent='Enter a valid start and end date';}));td.append(range);}}
    else if(!edit){td.textContent=formatValue(v);}else{
     let field;
     if(['status','dropdown'].includes(c.kind)){field=make('select','os-v1-select');for(const val of ['',...connectedLabels(c).map(l=>l.name)]){const o=make('option','',val);o.value=val;field.append(o);}field.value=v??'';}
     else{field=make(c.kind==='long_text'?'textarea':'input','os-v1-cell');if(c.kind==='long_text'){field.rows=2;field.maxLength=4000;}else field.type=['number','rating'].includes(c.kind)?'number':c.kind==='checkbox'?'checkbox':c.kind==='date'?'date':c.kind==='link'?'url':c.kind==='email'?'email':c.kind==='phone'?'tel':c.kind==='hour'?'time':'text';if(c.kind==='rating'){field.min=0;field.max=5;field.step=1;}if(c.kind==='country')field.maxLength=2;if(c.kind==='checkbox')field.checked=v===true;else field.value=v??'';}
     field.setAttribute('aria-label',c.name+' for '+i.name);field.addEventListener('change',()=>{const val=c.kind==='checkbox'?field.checked:['number','rating'].includes(c.kind)?(field.value===''?null:Number(field.value)):c.kind==='country'?field.value.toUpperCase():field.value;if(!(['status','dropdown'].includes(c.kind)?val===''||connectedLabels(c).some(l=>l.name===val):validConnectedValue(c.kind,val))){notice.textContent='Invalid column value';return;}mutate('set_cell',{item_id:i.id,column_id:c.id,value:val});});td.append(field);
    }row.append(td);}tbody.append(row);if(!collapsed)rows(i.id,level+1);
   }}rows(null,0);table.append(tbody);wrap.append(table);section.append(wrap);if(edit){const add=make('form','os-v1-inline-add'),field=make('input','os-v1-cell');field.placeholder='+ Add item';field.maxLength=180;field.required=true;field.setAttribute('aria-label','New item in '+g.name);const submit=make('button','os-v1-secondary','Add');submit.type='submit';add.append(field,submit);add.addEventListener('submit',e=>{e.preventDefault();const name=field.value.trim();if(name)mutate('create_item',{name,group_id:g.id});});section.append(add);}boardArea.append(section);
  }
  if(pendingItem){const id=pendingItem;pendingItem=null;const i=s.items.find(x=>x.id===id);if(i)itemDetails(i);}
 }
 const scopeKey='omnidite-os-login-scope-v1';
 function rememberScope(){try{localStorage.setItem(scopeKey,JSON.stringify({workspace:workspace.value.trim(),dataset:dataset.value.trim()}));}catch{}}
 async function configureScope(){const h=await boardHealth();if(h.workspace_id&&h.dataset_id){workspace.value=h.workspace_id;dataset.value=h.dataset_id;workspace.parentElement.hidden=true;dataset.parentElement.hidden=true;}else if(!workspace.value||!dataset.value){try{const prior=JSON.parse(localStorage.getItem(scopeKey)||'null');if(prior){workspace.value=prior.workspace||'';dataset.value=prior.dataset||'';}}catch{}}return h;}
 async function enterAuthenticated(candidate,e,persistent){
  const context=await candidate('context'),rows=await candidate('list'),p=await candidate('profile_read'),n=await candidate('navigation');if(e!==epoch)return;
  credential.value='';password.value='';api=candidate;homeApi=candidate;workspaceCatalog=null;ctx={...context,boards:rows};sessionActive=persistent;form.hidden=true;loginForm.hidden=true;setProfile(p);navData=n;if(persistent){rememberScope();try{const catalog=await homeApi('workspace_list');if(Array.isArray(catalog?.workspaces))workspaceCatalog=catalog;}catch{/* Existing single-workspace connection remains usable. */}}enterCloud();if(rows.length)await load(n.recent[0]?.id||rows[0].id,e,true);else draw();
 }
 async function initialize(){
  try{const h=await configureScope();go(view.id,'Connected boards');if(!workspace.value||!dataset.value)return;const candidate=createBoardClient({workspaceId:workspace.value.trim(),datasetId:dataset.value.trim()});if(busy)return;busy=true;appearance.setBusy(true);notice.textContent='Checking saved sign-in…';connect.disabled=true;signIn.disabled=true;
   try{await enterAuthenticated(candidate,epoch,true);notice.textContent='Connected · database-backed records';}catch{notice.textContent='';loginMode(true);}finally{busy=false;appearance.setBusy(false);connect.disabled=false;signIn.disabled=false;}
  }catch{/* Keep pilot available if backend is not enabled. */}
 }
 initialize();
 form.addEventListener('submit',e=>{e.preventDefault();if(busy||!credential.value)return;run(async e=>{await configureScope();const scope={workspaceId:workspace.value.trim(),datasetId:dataset.value.trim()};let candidate=createBoardClient({...scope,token:credential.value});if(keep.checked){await candidate('auth_exchange');candidate=createBoardClient(scope);}await enterAuthenticated(candidate,e,keep.checked);});});
 loginForm.addEventListener('submit',e=>{e.preventDefault();if(busy)return;run(async e=>{await configureScope();const candidate=createBoardClient({workspaceId:workspace.value.trim(),datasetId:dataset.value.trim()});await candidate('auth_login',null,{email:email.value.trim(),password:password.value});await enterAuthenticated(candidate,e,true);});});
 return {canRestore:()=>!!api&&ctx?.role==='owner'&&!busy,openBoard,async restoreReference(payload){
  if(!api||ctx?.role!=='owner'||busy)throw Error('Workspace owner connection required');const e=epoch;busy=true;appearance.setBusy(true);
  try{const result=await api('restore_reference',null,payload);if(e!==epoch)throw Error('Connection changed; reconnect and check the workspace before retrying.');await refresh(e);return result;}finally{busy=false;appearance.setBusy(false);}
 }};
}
