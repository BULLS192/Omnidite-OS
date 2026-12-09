import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {foundationBoards,foundationRows} from '../ui.mjs';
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
