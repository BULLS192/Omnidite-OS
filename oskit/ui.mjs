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
export function mountFoundation(){
 const main=document.querySelector('.shell main'),sidebar=document.querySelector('.sidebar'),nav=sidebar?.querySelector('nav');
 if(!main||!nav||document.getElementById('os-v1-board'))return;
 document.body.classList.add('os-v1');
 const make=(tag,cls,txt)=>{const el=document.createElement(tag);if(cls)el.className=cls;if(txt)el.textContent=txt;return el;};
 const toggle=make('button','btn os-v1-toggle','Navigation');toggle.type='button';toggle.setAttribute('aria-controls','os-v1-sidebar');toggle.setAttribute('aria-expanded','true');if(window.matchMedia('(max-width:700px)').matches){document.body.classList.add('os-v1-collapsed');toggle.setAttribute('aria-expanded','false');}sidebar.id='os-v1-sidebar';
 main.querySelector('.topbar')?.prepend(toggle);
 toggle.addEventListener('click',()=>{const collapsed=document.body.classList.toggle('os-v1-collapsed');toggle.setAttribute('aria-expanded',String(!collapsed));});
 const label=make('div','os-v1-navlabel','WORK MANAGEMENT · PREVIEW');nav.append(label);
 const tree=make('div','os-v1-tree');nav.append(tree);
 const boardView=make('section','view os-v1-work');boardView.id='os-v1-board';
 const archiveView=make('section','view os-v1-work');archiveView.id='os-v1-archive';
 main.append(boardView,archiveView);
 let selected=foundationBoards[0],query='';
 const selectView=(id,title)=>{window.navigate(id);document.getElementById('title').textContent=title;if(window.matchMedia('(max-width:700px)').matches){document.body.classList.add('os-v1-collapsed');toggle.setAttribute('aria-expanded','false');}};
 const heading=make('h2','','Workspaces / '+selected.name),notice=make('p','os-v1-note','Synthetic demonstration only. Live board access and editing are not connected. No private data is loaded.');
 const search=make('input','input');search.type='search';search.placeholder='Search example items';search.setAttribute('aria-label','Search example items');
 const groups=make('div','os-v1-groups');groups.setAttribute('aria-live','polite');
 boardView.append(heading,notice,search,groups);
 function renderBoard(){
   heading.textContent='Demo workspace / '+selected.folder+' / '+selected.name;
   groups.replaceChildren();
   for(const g of foundationRows(selected,query)){
     const section=make('article','os-v1-group');section.append(make('h3','',g.name));
     const wrap=make('div','table-wrap'),table=make('table','os-v1-table'),head=make('thead'),tr=make('tr');
     for(const h of ['Item','Owner','Status','Due date']){const th=make('th','',h);th.scope='col';tr.append(th);}
     head.append(tr);table.append(head);const body=make('tbody');
     for(const row of g.items){const r=make('tr');row.forEach((v,i)=>{const cell=make('td','',v);if(i===2)cell.className=v==='Working on it'?'os-v1-working':'os-v1-idle';r.append(cell);});body.append(r);}
     table.append(body);wrap.append(table);section.append(wrap);groups.append(section);
   }
   if(!groups.children.length)groups.append(make('p','os-v1-note','No example items match.'));
 }
 search.addEventListener('input',()=>{query=search.value;renderBoard();});
 const workspace=make('details','os-v1-workspace');workspace.open=true;workspace.append(make('summary','','Demo workspace'));
 for(const b of foundationBoards){
   const folder=make('details','os-v1-folder');folder.open=true;folder.append(make('summary','',b.folder));
   const btn=make('button','nav os-v1-boardlink',b.name);btn.type='button';btn.dataset.view=boardView.id;
   btn.addEventListener('click',e=>{e.stopPropagation();selected=b;query='';search.value='';renderBoard();selectView(boardView.id,b.name);tree.querySelectorAll('.nav').forEach(n=>n.classList.toggle('active',n===btn));});folder.append(btn);workspace.append(folder);
 }
 tree.append(workspace);
 const archive=make('button','nav','Archive vault');archive.type='button';archive.dataset.view=archiveView.id;
 archive.addEventListener('click',e=>{e.stopPropagation();selectView(archiveView.id,'Archive vault');archive.classList.add('active');});tree.append(archive);
 archiveView.append(make('h2','','Archive vault'),make('p','os-v1-note','Not connected. Monday.com backups remain private and have not been imported.'),make('p','','Archive browsing and selective restoration require OS-04 acceptance.'));
 nav.addEventListener('click',e=>{if(e.target.closest('[data-view]')&&window.matchMedia('(max-width:700px)').matches){document.body.classList.add('os-v1-collapsed');toggle.setAttribute('aria-expanded','false');}});
 const mobile=main.querySelector('.os-mobile-tabs');
 if(mobile){for(const [label,id] of [['Boards',boardView.id],['Archive',archiveView.id]]){const b=make('button','',label);b.type='button';b.addEventListener('click',e=>{e.stopPropagation();selectView(id,id===boardView.id?selected.name:'Archive vault');});mobile.append(b);}}
 renderBoard();
}
