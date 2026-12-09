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
