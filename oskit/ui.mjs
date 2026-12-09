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
export function mountFoundation(){
 const main=document.querySelector('.shell main'),sidebar=document.querySelector('.sidebar'),nav=sidebar?.querySelector('nav');
 if(!main||!nav||document.getElementById('os-v1-board'))return;
 const make=(tag,cls,txt)=>{const e=document.createElement(tag);if(cls)e.className=cls;if(txt!==undefined)e.textContent=txt;return e;};
 const button=(text,cls,fn)=>{const b=make('button',cls,text);b.type='button';b.addEventListener('click',fn);return b;};
 const statuses=['Not started','Working on it','Stuck','Done'],priorities=['High','Medium','Low'];
 const boards=makeBoardDemo();let selected=boards[0],query='',status='All statuses',mode='Table',sort='Group order',current=null,counter=1000;
 const closed=new Set();
 document.body.classList.add('os-v1');
 const toggle=button('☰','btn os-v1-toggle',()=>{const c=document.body.classList.toggle('os-v1-collapsed');toggle.setAttribute('aria-expanded',String(!c));});
 toggle.setAttribute('aria-label','Toggle workspace navigation');toggle.setAttribute('aria-controls','os-v1-sidebar');sidebar.id='os-v1-sidebar';
 if(window.matchMedia('(max-width:700px)').matches)document.body.classList.add('os-v1-collapsed');
 toggle.setAttribute('aria-expanded',String(!document.body.classList.contains('os-v1-collapsed')));
 main.querySelector('.topbar')?.prepend(toggle);
 function closeMobile(){if(window.matchMedia('(max-width:700px)').matches){document.body.classList.add('os-v1-collapsed');toggle.setAttribute('aria-expanded','false');}}
 const boardView=make('section','view os-v1-work os-v1-modern');boardView.id='os-v1-board';
 const archiveView=make('section','view os-v1-work os-v1-modern');archiveView.id='os-v1-archive';main.append(boardView,archiveView);
 const tree=make('div','os-v1-tree');nav.prepend(tree);
 const legacy=make('div','os-v1-navlabel','BUSINESS MANAGEMENT');tree.after(legacy);
 const workspace=make('details','os-v1-workspace');workspace.open=true;workspace.append(make('summary','','Omnidite · Demo workspace'));tree.append(workspace);
 const labels=make('div','os-v1-navlabel','WORK MANAGEMENT');tree.prepend(labels);
 const folders=new Map();
 const boardLinks=new Map();
 function go(id,title){
   window.navigate(id);document.getElementById('title').textContent=title;document.body.classList.toggle('os-v1-board-mode',id===boardView.id||id===archiveView.id);closeMobile();
 }
 function pick(b){selected=b;query='';search.value='';status='All statuses';statusSelect.value=status;current=null;go(boardView.id,b.name);render();for(const [id,link] of boardLinks)link.classList.toggle('active',id===b.id);}
 for(const b of boards){
   if(!folders.has(b.folder)){const f=make('details','os-v1-folder');f.open=true;f.append(make('summary','',b.folder));workspace.append(f);folders.set(b.folder,f);}
   const link=button('▤  '+b.name,'nav os-v1-boardlink',e=>{e.stopPropagation();pick(b);});link.dataset.view=boardView.id;folders.get(b.folder).append(link);boardLinks.set(b.id,link);
 }
 const archive=button('▣  Archive vault','nav',e=>{e.stopPropagation();go(archiveView.id,'Archive vault');archive.classList.add('active');});archive.dataset.view=archiveView.id;tree.append(archive);
 archiveView.append(make('div','os-v1-kicker','ARCHIVE / PRIVATE'),make('h2','','Archive vault'),make('p','os-v1-note','No private backups are connected. Browsing, verified file retrieval and selective restoration are reserved for OS-04.'));
 nav.addEventListener('click',e=>{const v=e.target.closest('[data-view]')?.dataset.view;if(v&&v!==boardView.id&&v!==archiveView.id){document.body.classList.remove('os-v1-board-mode');closeMobile();}});
 const header=make('header','os-v1-board-header'),crumb=make('div','os-v1-kicker'),heading=make('h2'),desc=make('p','os-v1-note','Interactive demo · Changes stay in this session and do not touch production data.');
 header.append(crumb,heading,desc);
 const tabs=make('div','os-v1-views');const controls=make('div','os-v1-controls');
 const search=make('input','input os-v1-search');search.type='search';search.placeholder='Search items';search.setAttribute('aria-label','Search items');
 const options=(values,value,label,fn)=>{const s=make('select','os-v1-select');s.setAttribute('aria-label',label);for(const v of values){const o=make('option','',v);o.value=v;s.append(o);}s.value=value;s.addEventListener('change',()=>fn(s.value));return s;};
 const statusSelect=options(['All statuses',...statuses],status,'Filter status',v=>{status=v;render();});
 const sortSelect=options(['Group order','Item name','Due date'],sort,'Sort items',v=>{sort=v;render();});
 const stats=make('div','os-v1-stats'),content=make('div','os-v1-board-content'),detail=make('aside','os-v1-detail');detail.hidden=true;
 const newTask=(g)=>{const item={id:'new-'+(++counter),name:'New item',owner:'Unassigned',status:'Not started',priority:'Medium',due:'',updates:[],subitems:[]};g.items.push(item);current=item;render();detail.querySelector('input')?.focus();};
 controls.append(button('+ New item','os-v1-primary',()=>newTask(selected.groups[0])),button('+ Group','os-v1-secondary',()=>{const name=window.prompt('Group name');if(name?.trim()){selected.groups.push({id:'new-group-'+(++counter),name:name.trim(),items:[]});render();}}),search,statusSelect,sortSelect);
 search.addEventListener('input',()=>{query=search.value;render();});
 const tabButtons=new Map();
 for(const name of ['Table','Kanban']){const b=button(name==='Table'?'▤  Main table':'▥  Kanban','os-v1-tab',()=>{mode=name;render();});tabs.append(b);tabButtons.set(name,b);}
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
   for(const sub of i.subitems){const line=make('label','os-v1-subitem');const check=make('input');check.type='checkbox';check.checked=sub.done;check.addEventListener('change',()=>{sub.done=check.checked;});line.append(check,make('span','',sub.name));detail.append(line);}
   const sub=make('input','input');sub.placeholder='New subitem';sub.setAttribute('aria-label','New subitem');const add=button('Add subitem','os-v1-secondary',()=>{if(sub.value.trim()){i.subitems.push({name:sub.value.trim(),done:false});renderDetail();}});detail.append(sub,add);
   detail.append(make('h3','','Updates'));
   for(const u of i.updates)detail.append(make('p','os-v1-update',u));
   const comment=make('textarea','input');comment.placeholder='Write an update';comment.setAttribute('aria-label','Write an update');detail.append(comment,button('Post update','os-v1-primary',()=>{if(comment.value.trim()){i.updates.push(comment.value.trim());renderDetail();}}));
   detail.append(make('p','os-v1-note','Demo only · no attachments or sync'));
 }
 function render(){
   heading.textContent=selected.name;crumb.textContent='WORKSPACES  /  '+selected.folder.toUpperCase();for(const [name,b] of tabButtons){b.classList.toggle('active',mode===name);b.setAttribute('aria-pressed',String(mode===name));}
   const all=selected.groups.flatMap(g=>g.items),done=all.filter(i=>i.status==='Done').length;stats.replaceChildren(make('span','',all.length+' items'),make('span','',done+' completed'),make('span','',all.filter(i=>i.status==='Stuck').length+' blocked'));
   const progress=make('div','os-v1-progress');const fill=make('span');fill.style.width=(all.length?done/all.length*100:0)+'%';progress.append(fill);stats.append(progress);content.replaceChildren();
   const groups=filterDemoItems(selected,query,status);for(const g of groups){if(sort==='Item name')g.items.sort((a,b)=>a.name.localeCompare(b.name));if(sort==='Due date')g.items.sort((a,b)=>(a.due||'9999').localeCompare(b.due||'9999'));}
   if(mode==='Kanban'){
     const kanban=make('div','os-v1-kanban');
     for(const s of statuses){const lane=make('section','os-v1-lane');lane.append(make('h3','os-v1-'+statusClass(s),s));for(const i of groups.flatMap(g=>g.items).filter(i=>i.status===s)){const card=make('article','os-v1-task-card');card.append(button(i.name,'os-v1-itemlink',()=>{current=i;renderDetail();}),make('p','',i.owner+' · '+i.priority),make('p','',i.due||'No due date'),options(statuses,i.status,'Change status for '+i.name,v=>{i.status=v;render();}));lane.append(card);}kanban.append(lane);}content.append(kanban);
   }else for(const g of groups){
     const original=selected.groups.find(x=>x.id===g.id),section=make('article','os-v1-group');const groupHead=make('div','os-v1-group-head');
     groupHead.append(button((closed.has(g.id)?'▸ ':'▾ ')+g.name,'os-v1-group-title',()=>{closed.has(g.id)?closed.delete(g.id):closed.add(g.id);render();}),make('span','os-v1-note',g.items.length+' items'));section.append(groupHead);
     if(!closed.has(g.id)){
       const wrap=make('div','table-wrap'),table=make('table','os-v1-table'),thead=make('thead'),hr=make('tr');
       for(const name of ['Item','Owner','Status','Priority','Due date','Updates']){const th=make('th','',name);th.scope='col';hr.append(th);}thead.append(hr);table.append(thead);const tbody=make('tbody');
       for(const i of g.items){const row=make('tr');const cell=(child,cls)=>{const td=make('td',cls);td.append(child);row.append(td);};
         cell(button(i.name,'os-v1-itemlink',()=>{current=i;renderDetail();}));
         cell(field(i.owner,'Owner for '+i.name,'text',v=>{i.owner=v.trim()||'Unassigned';render();}));
         const s=options(statuses,i.status,'Status for '+i.name,v=>{i.status=v;render();});s.classList.add('os-v1-status','os-v1-'+statusClass(i.status));cell(s);
         cell(options(priorities,i.priority,'Priority for '+i.name,v=>{i.priority=v;render();}));
         cell(field(i.due,'Due date for '+i.name,'date',v=>{i.due=v;render();}));
         cell(button('▤ '+i.updates.length,'os-v1-itemlink',()=>{current=i;renderDetail();}));
         tbody.append(row);
       }
       table.append(tbody);wrap.append(table);section.append(wrap,button('+ Add item','os-v1-add',()=>newTask(original)));
     }content.append(section);
   }
   renderDetail();
 }
 const mobile=main.querySelector('.os-mobile-tabs');if(mobile){mobile.prepend(button('Boards','',e=>{e.stopPropagation();pick(selected);}));mobile.append(button('Archive','',e=>{e.stopPropagation();go(archiveView.id,'Archive vault');}));mobile.addEventListener('click',e=>{if(e.target.closest('[data-mobile-view]'))document.body.classList.remove('os-v1-board-mode');});}
 pick(selected);
}
