import test from 'node:test';
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {boardHandler,hashToken,BOARD_PATH,dbRequest,start} from './board-server.mjs';
const token='x'.repeat(43),uuid='00000000-0000-4000-8000-000000000001',payload={workspace_id:uuid,dataset_id:uuid,board_id:uuid,operation:'read',payload:{}};
test('board HTTP boundary validates routes, bearer tokens, shape and database rejection',async()=>{
 let calls=[];const server=createServer(boardHandler(async(d,b)=>{calls.push([d,b]);if(b.operation==='rename_item')throw Object.assign(Error('private'),{code:'42501'});return {ok:true};}));
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const url='http://127.0.0.1:'+server.address().port+BOARD_PATH;
  const request=(body,authorization='Bearer '+token)=>fetch(url,{method:'POST',headers:{'Content-Type':'application/json',Authorization:authorization},body:JSON.stringify(body)});
  assert.equal((await request(payload,'')).status,401);
  assert.equal((await request({...payload,operation:'sql'})).status,400);
  assert.equal((await request({...payload,actor:'other'})).status,400);
  assert.equal((await request({...payload,board_id:null})).status,400);
  assert.equal((await fetch(url)).status,405);assert.equal((await fetch(url+'/other')).status,404);
  assert.equal(calls.length,0);
  const res=await request(payload);assert.equal(res.status,200);assert.match(res.headers.get('cache-control'),/no-store/);assert.deepEqual(await res.json(),{result:{ok:true}});assert.equal(calls[0][0],hashToken(token));
  const rejected=await request({...payload,operation:'rename_item'});assert.equal(rejected.status,403);assert.deepEqual(await rejected.json(),{error:'Board request rejected'});
 }finally{await new Promise(r=>server.close(r));}
});
test('database adapter parameterizes all inputs and disabled startup fails closed',async()=>{
 let call;const request=dbRequest({query:async(q,v)=>{call=[q,v];return {rows:[{result:{ok:true}}]};}});
 assert.deepEqual(await request(hashToken(token),payload),{ok:true});
 assert.equal(call[1][0],hashToken(token));assert.equal(call[1][5],'{}');assert.match(call[0],/\$6::jsonb/);
 await assert.rejects(start({}),/disabled/);
});
