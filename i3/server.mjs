// Separate publication service. Never give the browser this service token or DB login.
import {createServer} from 'node:http';
import {pathToFileURL} from 'node:url';
import {exact,identifier,hash,MAX_BYTES} from '../i2/contract.mjs';
import {plan} from '../i2/import.mjs';
export const PATH='/api/integrations/hq/portfolio-import';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const limit=MAX_BYTES+4096;
async function body(req){
 if(!/^application\/json(?:;|$)/i.test(req.headers['content-type']||''))throw Error('JSON required');
 const chunks=[];let size=0;
 for await(const chunk of req){size+=chunk.length;if(size>limit)throw Error('Body exceeds limit');chunks.push(chunk)}
 return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks)));
}
export function publisher(db){return {
 preview:async(w,d)=>(await db.query('select os_i3.preview($1,$2) as result',[w,d])).rows[0].result,
 publish:async(w,d,p,actor)=>(await db.query('select os_i3.publish($1,$2,$3,$4::jsonb,$5,$6) as result',[w,d,p.expected_revision,JSON.stringify(p.projects),p.confirmation,actor])).rows[0].result
}}
export function handler({workspace,store,enabled=false}){
 if(!identifier(workspace)||!store)throw Error('Invalid publication configuration');
 return async(req,res)=>{
  const send=(code,v)=>{res.writeHead(code,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store, private','X-Content-Type-Options':'nosniff'});res.end(JSON.stringify(v))};
  if(req.url!==PATH||!enabled)return send(404,{error:'Publication unavailable'});
  if(req.method!=='POST'){res.setHeader('Allow','POST');return send(405,{error:'Method not allowed'})}
  const match=/^Bearer ([A-Za-z0-9_-]{43,128})$/.exec(req.headers.authorization||'');
  if(!match)return send(401,{error:'Unauthorized'});
  const digest=hash(match[1]);
  try{
   const prior=await store.preview(workspace,digest);
   if(prior?.authorized!==true)return send(401,{error:'Unauthorized'});
   let b,p;
   try{
    b=await body(req);
    if(!b||!['preview','publish'].includes(b.operation)||!exact(b,b.operation==='preview'?['operation','manifest','actor_ref']:['operation','manifest','actor_ref','confirmation','confirm','acknowledge_removals'])||typeof b.actor_ref!=='string'||!UUID.test(b.actor_ref))throw Error('Invalid request');
    p=plan(b.manifest,prior.snapshot,workspace);
   }catch{return send(400,{error:'Invalid selected portfolio manifest'})}
   if(b.operation==='preview')return send(200,p);
   if(b.confirm!==true||typeof b.acknowledge_removals!=='boolean'||typeof b.confirmation!=='string')return send(400,{error:'Explicit confirmation required'});
   if(b.confirmation!==p.confirmation)return send(409,{error:'Manifest or revision changed; preview again'});
   if(p.change.removed.length&&!b.acknowledge_removals)return send(400,{error:'Acknowledge removed IDs; history is retained'});
   if(!p.change.added.length&&!p.change.changed.length&&!p.change.removed.length&&prior.snapshot!==null)return send(200,{result:'unchanged',snapshot:prior.snapshot});
   const s=await store.publish(workspace,digest,p,b.actor_ref);
   return send(200,{result:'published',snapshot:s});
  }catch(e){return send(e.code==='42501'?401:e.code==='40001'||e.code==='23505'?409:503,{error:'Publication rejected or unavailable; preview again before retrying'})}
 };
}
export async function start(env=process.env){
 if(env.OS_I3_PUBLICATION_ENABLED!=='true'||!env.OS_I3_DATABASE_URL||!identifier(env.OS_I2_WORKSPACE))throw Error('Publication not enabled');
 const {default:pg}=await import('pg');const pool=new pg.Pool({connectionString:env.OS_I3_DATABASE_URL,max:2,connectionTimeoutMillis:5000,statement_timeout:10000});
 pool.on('error',()=>console.warn('OS publication database unavailable'));
 const server=createServer(handler({workspace:env.OS_I2_WORKSPACE,store:publisher(pool),enabled:true}));
 server.requestTimeout=15000;server.headersTimeout=5000;server.listen(Number(env.OS_I3_PORT||8790),'127.0.0.1');server.on('close',()=>pool.end());return server;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)start().catch(()=>{console.error('OS publication service not configured');process.exitCode=1});
