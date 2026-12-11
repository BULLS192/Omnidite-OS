import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {foundationBoards,foundationRows,makeBoardDemo,filterDemoItems,createPilotStore,validPilotValue,PILOT_KEY} from '../ui.mjs';
test('synthetic boards are distinct and search is scoped to selected board',()=>{
 assert.equal(foundationBoards.length,2);
 assert.equal(foundationRows(foundationBoards[0]).length,2);
 assert.equal(foundationRows(foundationBoards[0],'EXAMPLE').length,0);
 assert.equal(foundationRows(foundationBoards[1],'example')[0].items.length,1);
 assert.equal(foundationRows(foundationBoards[0],' review ')[0].name,'In progress');
});
test('desktop package and protocol include existing integration dependencies',()=>{
 const files=JSON.parse(readFileSync('package.json','utf8')).build.files;
 const host=readFileSync('desktop/main.cjs','utf8');
 for(const path of ['i6/activity.mjs','i7/contract.mjs','i7/ui.mjs']){
  assert.ok(files.includes(path));assert.ok(host.includes("'"+path+"'"));
 }
});
test('foundation is additive and archive data is not shipped in the static build',()=>{
 const build=readFileSync('scripts/build-static.sh','utf8');
 assert.doesNotMatch(build,/cp .*v1\//);
 assert.match(readFileSync('oskit/boot.mjs','utf8'),/mountOS\(os\);\s*mountFoundation\(\)/);
 const worker=readFileSync('service-worker.js','utf8');
 assert.doesNotMatch(worker,/\/api\//);
});

test('board-first demo is independent across sessions, with scoped filtering',()=>{
 const a=makeBoardDemo(),b=makeBoardDemo();
 assert.equal(a.length,4);
 assert.equal(a[0].groups.flatMap(g=>g.items).length,7);
 const rows=filterDemoItems(a[0],'roadmap','Stuck').flatMap(g=>g.items);
 assert.equal(rows.length,1);
 assert.equal(filterDemoItems(a[1],'roadmap').flatMap(g=>g.items).length,0);
 rows[0].status='Done';rows[0].updates.push('Example');
 assert.equal(filterDemoItems(b[0],'roadmap','Stuck').flatMap(g=>g.items).length,1);
 assert.equal(b[0].groups[0].items[1].updates.length,0);
});

test('local pilot persists edits without touching legacy storage and rejects stale tab writes',()=>{
 const m=new Map([['omnidite-os-v01','legacy']]);const storage={getItem:k=>m.get(k)??null,setItem:(k,v)=>m.set(k,v)};
 const a=createPilotStore(storage);a.save();const b=createPilotStore(storage);
 a.state.boards[0].groups[0].items[0].name='Saved';a.save();
 assert.equal(createPilotStore(storage).state.boards[0].groups[0].items[0].name,'Saved');
 b.state.boards[0].name='Stale';assert.throws(()=>b.save(),/Another tab/);
 assert.equal(m.get('omnidite-os-v01'),'legacy');
 assert.ok(m.has(PILOT_KEY));
});
test('pilot rejects cross-workspace folder and malformed typed value',()=>{
 const m=new Map();const storage={getItem:k=>m.get(k)??null,setItem:(k,v)=>m.set(k,v)};
 const a=createPilotStore(storage);a.save();
 a.state.workspaces.push({id:'other',name:'Other'});a.state.boards[0].workspaceId='other';
 assert.throws(()=>a.save(),/Invalid pilot graph/);
 assert.equal(createPilotStore(storage).state.boards[0].workspaceId,'workspace-demo');
 assert.equal(validPilotValue('number',3),true);assert.equal(validPilotValue('number','3'),false);
 assert.equal(validPilotValue('date','2026-02-30'),false);assert.equal(validPilotValue('link','javascript:alert(1)'),false);
});

test('protected board API retains same-origin cookies and does not follow redirects',async()=>{
 const {boardHealth,createBoardClient,boardFetch}=await import('../ui.mjs');
 const calls=[],uuid='00000000-0000-4000-8000-000000000001';
 const request=async(path,opts)=>{
  calls.push({path,opts});assert.equal(opts.credentials,'same-origin');assert.equal(opts.redirect,'error');assert.equal(opts.cache,'no-store');
  return new Response(JSON.stringify(path.endsWith('board-health')?{service:'omnidite-os-board-v1',configured:true}:{result:{role:'owner'}}),{status:200});
 };
 await boardHealth(request);
 const client=createBoardClient({workspaceId:uuid,datasetId:uuid,token:'x'.repeat(43),request});
 assert.equal((await client('context')).role,'owner');
 assert.equal(calls.length,2);assert.equal(calls[0].opts.headers,undefined);assert.match(calls[1].opts.headers.Authorization,/^Bearer /);
 await assert.rejects(boardHealth(async()=>{throw new TypeError('Failed to fetch');}),/Vercel session/);
 await assert.rejects(boardHealth(async()=>new Response('',{status:503})),/database is unavailable/);
 await assert.rejects(boardFetch('https://other.invalid',{},request),/Invalid board endpoint/);
});

test('local archive reader recognizes actual structured backup layout and checks marker counts',async()=>{
 const {classifyArchiveFiles,readArchiveBoardInfo,readArchiveBoardRows,validConnectedValue}=await import('../ui.mjs');
 const root='Master/02_Active/active_boards/123/';
 const file=(path,data)=>{const s=JSON.stringify(data);return {webkitRelativePath:path,size:s.length,text:async()=>s};};
 const metadata={id:'123',name:'Local fixture',columns:[{id:'status',title:'Status',type:'status'}],groups:[{id:'g',title:'Group'}],views:[]};
 const item={id:'44',name:'Local item',group:{id:'g'},column_values:[{id:'status',text:'Done'}]};
 const files=[file(root+'metadata.json',metadata),file(root+'items.json',[item]),file(root+'updates.json',[]),file(root+'complete.json',{id:'123',items:1,updates:0}),file('Master/supplementary_assets/12/complete.json',{id:'12'})];
 const entries=classifyArchiveFiles(files);assert.equal(entries.length,1);
 const info=await readArchiveBoardInfo(entries[0]);const rows=await readArchiveBoardRows(info);
 assert.equal(rows.items[0].name,'Local item');assert.deepEqual(rows.exceptions,{unknown_group:0,missing_parent:0,missing_update_item:0});
 await assert.rejects(readArchiveBoardRows({...info,complete:{...info.complete,items:2}}),/count mismatch/);
 await assert.rejects(readArchiveBoardInfo({...entries[0],duplicate:true}),/Duplicate/);
 assert.equal(validConnectedValue('email','test@example.org'),true);
 assert.equal(validConnectedValue('email','bad'),false);
 assert.equal(validConnectedValue('rating',5),true);
 assert.equal(validConnectedValue('rating',5.5),false);
 assert.equal(validConnectedValue('hour','23:59'),true);
 assert.equal(validConnectedValue('hour','24:00'),false);
});

test('reference copy preserves parent ordering, rejects missing mappings and never modifies source',async()=>{
 const {buildArchiveReference}=await import('../ui.mjs');
 const entry={id:'123',metadata:{name:'Snapshot',groups:[{id:'g',title:'Tasks'}],columns:[{id:'text',title:'Notes'}],views:[{name:'Example'}]}};
 const parent={id:'1',name:'Parent',group:{id:'g'},column_values:[{id:'text',text:'Reference'}]};
 const child={id:'2',name:'Child',group:{id:'g'},parent_item:{id:'1'},column_values:[]};
 const data={items:[child,parent],updates:[{id:'u'}]};
 const before=JSON.stringify(data);const plan=buildArchiveReference(entry,data);
 assert.deepEqual(plan.payload.items.map(i=>i.id),['1','2']);assert.equal(plan.payload.items[1].parent,'1');assert.equal(plan.summary.updates_excluded,1);assert.equal(plan.summary.cells,1);assert.equal(JSON.stringify(data),before);
 assert.throws(()=>buildArchiveReference(entry,{...data,items:[child]}),/parent item is missing/);
 assert.throws(()=>buildArchiveReference(entry,{...data,items:[{...parent,parent_item:{id:'2'}},child]}),/cycle/);
 assert.throws(()=>buildArchiveReference(entry,{...data,items:[{...parent,column_values:[{id:'unknown',text:'x'}]}]}),/Unmapped/);
});

test('critical path calculates longest dependency chain, float and incomplete or cyclic graphs',async()=>{
 const {analyzeCriticalPath}=await import('../ui.mjs');
 const task=(id,end)=>({id,range:{start:'2026-12-01',end:'2026-12-'+String(end).padStart(2,'0')}});
 const tasks=[task('a',3),task('b',4),task('c',2),task('d',2)];
 const deps=[{predecessor_id:'a',item_id:'b'},{predecessor_id:'b',item_id:'d'},{predecessor_id:'c',item_id:'d'}];
 const x=analyzeCriticalPath(tasks,deps);assert.equal(x.complete,true);assert.equal(x.duration,9);
 assert.deepEqual(x.rows.filter(r=>r.slack===0).map(r=>r.id),['a','b','d']);assert.equal(x.rows.find(r=>r.id==='c').slack,5);
 assert.equal(analyzeCriticalPath([...tasks,{id:'e',range:null}],deps).complete,false);
 assert.equal(analyzeCriticalPath(tasks,[...deps,{predecessor_id:'d',item_id:'a'}]).ok,false);
 assert.equal(analyzeCriticalPath(tasks,[...deps,{predecessor_id:'unknown',item_id:'a'}]).missing,1);
});
test('capacity clips ranges, excludes completed tasks and weekends; pivot skips blank numbers',async()=>{
 const {weekdaysInRange,summarizeCapacity,pivotSummary}=await import('../ui.mjs');
 assert.equal(weekdaysInRange('2026-12-04','2026-12-07'),2);
 assert.equal(weekdaysInRange('2026-12-05','2026-12-06'),0);
 assert.equal(weekdaysInRange('2026-12-07','2026-12-13'),5);
 const rows=[{assignee:'A',range:{start:'2026-12-01',end:'2026-12-09'}},{assignee:'A',range:{start:'2026-12-07',end:'2026-12-11'}},{assignee:'A',done:true,range:{start:'2026-12-07',end:'2026-12-11'}}];
 assert.deepEqual(summarizeCapacity(rows,'2026-12-07','2026-12-13',1),[{assignee:'A',items:2,effort:8,capacity:5,utilization:1.6}]);
 assert.deepEqual(pivotSummary([{group:'A',done:true,value:0},{group:'A',value:10},{group:'A',value:''}]),[{group:'A',total:3,done:1,sum:10,numeric:2}]);
});

test('native columns validate ISO weeks, tags, numeric ranges and timezone',async()=>{const {validConnectedValue}=await import('../ui.mjs');assert.equal(validConnectedValue('week','2026-W53'),true);assert.equal(validConnectedValue('week','2025-W53'),false);assert.equal(validConnectedValue('tags',['One','Two']),true);assert.equal(validConnectedValue('tags',['One','One']),false);assert.equal(validConnectedValue('progress',100),true);assert.equal(validConnectedValue('progress',101),false);assert.equal(validConnectedValue('time_minutes',-1),false);assert.equal(validConnectedValue('world_clock','Asia/Singapore'),true);assert.equal(validConnectedValue('world_clock','Invalid/Zone'),false);});

test('schedule baseline compares strict saved dates, handles missing values and preserves source',async()=>{
 const {scheduleVariance,summarizeScheduleVariance}=await import('../ui.mjs');
 const current={start:'2026-12-04',end:'2026-12-09'},baseline={start:'2026-12-01',end:'2026-12-07'};
 const before=JSON.stringify({current,baseline});
 assert.deepEqual(scheduleVariance(current,baseline),{startDays:3,finishDays:2});
 assert.deepEqual(scheduleVariance('2026-12-05','2026-12-06'),{startDays:-1,finishDays:-1});
 assert.equal(scheduleVariance(current,'2026-02-30'),null);
 assert.equal(scheduleVariance({start:'2026-12-09',end:'2026-12-04'},baseline),null);
 assert.equal(scheduleVariance(current,null),null);
 assert.equal(JSON.stringify({current,baseline}),before);
 assert.deepEqual(summarizeScheduleVariance([{current,baseline},{current:'2026-12-05',baseline:'2026-12-06'},{current:'2026-12-07',baseline:'2026-12-07'},{current,baseline:null}]),{total:4,compared:3,late:1,early:1,onBaseline:1,missing:1,maxLateDays:2});
 assert.deepEqual(summarizeScheduleVariance([]),{total:0,compared:0,late:0,early:0,onBaseline:0,missing:0,maxLateDays:0});
});

test('workspace work rollup isolates board IDs, deduplicates paged items, and distinguishes deadline states',async()=>{
 const {workspaceWorkSummary}=await import('../ui.mjs');
 const row=(id,board,status,due)=>({id,board_id:board,board_name:'Same board name',status,due_date:due});
 const rows=[row('a','one','Done','2026-12-01'),row('b','one','Stuck','2026-12-09'),row('c','one','Working on it','2026-12-10'),row('d','two','Not started',null),row('e','two','Custom','2026-02-30'),row('f','two','Working on it','2026-12-11')];
 const before=JSON.stringify(rows),x=workspaceWorkSummary([...rows,rows[1]],'2026-12-10');
 assert.deepEqual(x.totals,{total:6,done:1,blocked:1,overdue:1,dueToday:1,undated:2});
 assert.equal(x.boards.length,2);assert.equal(x.boards[0].board_id,'one');assert.equal(x.boards[1].total,3);
 assert.equal(JSON.stringify(rows),before);assert.throws(()=>workspaceWorkSummary(rows,'2026-02-30'),/Invalid report date/);
 assert.equal(workspaceWorkSummary([], '2026-12-10').totals.total,0);
});

test('resource capacity respects explicit weekday calendars, overrides and integer allocation',async()=>{
 const {resourceCapacityPlan}=await import('../ui.mjs');
 const calendar={principal_id:'a',weekly_minutes:[480,480,480,480,480,0,0],date_overrides:{'2026-12-09':0}};
 const base={board_id:'b',board_name:'Board',member_id:'a',status:'Working on it',timeline:{start:'2026-12-07',end:'2026-12-11'}};
 const tasks=[{...base,id:'1',name:'One',effort:1921},{...base,id:'2',name:'Two',effort:240},{...base,id:'3',name:'Done',effort:600,status:'Done'},{...base,id:'4',name:'No calendar',effort:60,member_id:'b'},{...base,id:'5',name:'Unknown effort',effort:null}];
 const x=resourceCapacityPlan([...tasks,tasks[0]],[calendar],'2026-12-07','2026-12-11');
 assert.equal(x.members[0].capacity,1920);assert.equal(x.members[0].demand,2161);assert.equal(x.members[0].overbookedDays,4);assert.equal(x.members[0].days['2026-12-09'].available,0);assert.equal(x.members[0].days['2026-12-09'].demand,0);assert.equal(x.issues.length,2);
 assert.equal(resourceCapacityPlan(tasks,[calendar],'2026-12-07','2026-12-07').members[0].demand,541);
 assert.throws(()=>resourceCapacityPlan(tasks,[calendar],'2026-12-10','2026-12-01'),/Invalid planning window/);
});

test('governance calculations exclude unknowns, separate currencies and score risk',async()=>{
 const {governanceAnalysis}=await import('../ui.mjs');
 const rows=[{id:'1',status:'Working on it',risk:{probability:5,impact:4},goal:{target:100,current:125,unit:'items'},budget:{currency:'USD',planned:100,actual:130}},{id:'2',status:'Done',risk:{probability:4,impact:4},budget:{currency:'SGD',planned:100,actual:70}},{id:'3',risk:{probability:0,impact:5},goal:{target:0,current:10,unit:'items'},budget:{currency:'USD',planned:100,actual:null}},{id:'4',budget:{currency:'USD',planned:50,actual:40}}];
 const x=governanceAnalysis(rows);assert.equal(x.risks[0].severity,'High');assert.equal(x.risks[1].closed,true);assert.equal(x.risks[2].score,null);assert.equal(x.goals[0].progress,125);assert.equal(x.goals[1].progress,null);assert.equal(x.budgets[2].variance,null);assert.deepEqual(x.currencies,[{currency:'SGD',planned:100,actual:70,count:1,variance:-30},{currency:'USD',planned:150,actual:170,count:2,variance:20}]);
});

test('compound board conditions handle typed comparisons and missing values',async()=>{
 const {matchBoardConditions,compareBoardValues}=await import('../ui.mjs');
 const row={name:'Build prototype',effort:0,due:'2026-12-12',member:'a',missing:null};const rules=[{field:'name',kind:'text',op:'contains',value:'BUILD'},{field:'effort',kind:'number',op:'gte',value:0},{field:'due',kind:'date',op:'lt',value:'2026-12-13'}];
 assert.equal(matchBoardConditions(row,rules),true);assert.equal(matchBoardConditions(row,[...rules,{field:'member',kind:'identity',op:'eq',value:'b'}]),false);assert.equal(matchBoardConditions(row,[...rules,{field:'member',kind:'identity',op:'eq',value:'b'}],'any'),true);assert.equal(matchBoardConditions(row,[{field:'missing',kind:'number',op:'neq',value:1}]),false);assert.equal(matchBoardConditions(row,[{field:'missing',kind:'text',op:'empty'}]),true);assert.equal(matchBoardConditions(row,[{field:'due',kind:'date',op:'lt',value:'2026-02-30'}]),false);assert.equal(compareBoardValues(0,10,'number','asc'),-1);assert.equal(compareBoardValues(null,10,'number','desc'),1);assert.equal(compareBoardValues('Item 2','Item 10','text'),-1);
});

test('clipboard export preserves numeric values and neutralizes spreadsheet formulas and control separators',async()=>{
 const {clipboardTsvCell}=await import('../ui.mjs');
 assert.equal(clipboardTsvCell(null),'');
 assert.equal(clipboardTsvCell(-12),'-12');
 assert.equal(clipboardTsvCell('alpha\tbeta\ngamma'),'alpha beta gamma');
 for(const text of ['=1+1','+SUM(A1)','-1+2','@SUM(A1)','  =1+1'])assert.equal(clipboardTsvCell(text),"'"+text);
 assert.equal(clipboardTsvCell('2026-12-11'),'2026-12-11');
});
