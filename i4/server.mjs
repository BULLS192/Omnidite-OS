import {createServer} from 'node:http';
import {pathToFileURL} from 'node:url';
import {hash,identifier,exact} from '../i2/contract.mjs';
import {manifest,snapshot,plan,MAX_BYTES} from './contract.mjs';
export const READ='/api/integrations/hq/execution',WRITE='/api/integrations/hq/execution-import';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const reader=db=>async(w,d)=>(await db.query('select os_i4.read_snapshot($1,$2) as result',[w,d])).rows[0].result;
export const publisher=db=>({
 preview:async(w,d)=>(await db.query('select os_i4.preview($1,$2) as result',[w,d])).rows[0].result,
 publish:async(w,d,p,a)=>(await db.query('select os_i4.publish($1,$2,$3,$4,$5::jsonb,$6::jsonb,$7,$8) as result',[w,d,p.expected_revision,p.manifest.portfolio_revision,JSON.stringify(p.manifest.milestones),JSON.stringify(p.manifest.tasks),p.confirmation,a])).rows[0].result
});
async function body(req){
 if(!/^application\/json(?:;|$)/i.test(req.headers['content-type']||''))throw Error('JSON required');
 let n=0;const parts=[];for await(const c of req){n+=c.length;if(n>MAX_BYTES+4096)throw Error('Too large');parts.push(c)}
 return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(parts)));
}
export function handler({workspace,read,write}){
 if(!identifier(workspace))throw Error('Invalid workspace');
 return async(req,res)=>{
  const send=(status,v)=>{res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store, private','X-Content-Type-Options':'nosniff'});res.end(JSON.stringify(v))};
  const isRead=req.url===READ&&typeof read==='function',isWrite=req.url===WRITE&&write;
  if(!isRead&&!isWrite)return send(404,{error:'Unavailable'});
  if(req.method!==(isRead?'GET':'POST'))return send(405,{error:'Method not allowed'});
  const m=/^Bearer ([A-Za-z0-9_-]{43,128})$/.exec(req.headers.authorization||'');if(!m)return send(401,{error:'Unauthorized'});
  const d=hash(m[1]);
  try{
   if(isRead){const r=await read(workspace,d);if(r?.authorized!==true)return send(401,{error:'Unauthorized'});if(!r.snapshot)return send(404,{error:'No execution snapshot'});return send(200,snapshot(r.snapshot,workspace))}
   const r=await write.preview(workspace,d);if(r?.authorized!==true)return send(401,{error:'Unauthorized'});
   let b,p;
   try{
    b=await body(req);
    if(!b||!['preview','publish'].includes(b.operation)||!exact(b,b.operation==='preview'?['operation','manifest','actor_ref']:['operation','manifest','actor_ref','confirmation','confirm','acknowledge_removals'])||typeof b.actor_ref!=='string'||!UUID.test(b.actor_ref))throw Error('Invalid request');
    const selected=manifest(b.manifest,workspace);
    if(!r.portfolio||r.portfolio.revision!==selected.portfolio_revision)return send(409,{error:'Portfolio revision changed; refresh and preview again'});
    p=plan(selected,r.snapshot,r.portfolio,workspace);
   }catch{return send(400,{error:'Invalid execution plan, IDs, dates, counts or dependencies'})}
   if(b.operation==='preview')return send(200,p);
   if(b.confirm!==true||typeof b.acknowledge_removals!=='boolean'||typeof b.confirmation!=='string')return send(400,{error:'Confirmation required'});
   if(b.confirmation!==p.confirmation)return send(409,{error:'Plan or revision changed; preview again'});
   if((p.change.tasks.removed.length||p.change.milestones.removed.length)&&!b.acknowledge_removals)return send(400,{error:'Removed IDs require acknowledgment'});
   const changes=Object.values(p.change).some(x=>x.added.length||x.changed.length||x.removed.length);
   if(!changes&&r.snapshot?.portfolio_revision===p.manifest.portfolio_revision)return send(200,{result:'unchanged',snapshot:r.snapshot});
   return send(200,{result:'published',snapshot:await write.publish(workspace,d,p,b.actor_ref)});
  }catch(e){return send(e.code==='42501'?401:['40001','23505'].includes(e.code)?409:['22023','23503','23514'].includes(e.code)?400:503,{error:'Execution request rejected; preview again before retrying'})}
 };
}
export async function start(env=process.env){
 if(env.OS_I4_ENABLED!=='true'||!env.OS_I2_WORKSPACE||!env.OS_I2_DATABASE_URL)throw Error('I4 not enabled');
 const {default:pg}=await import('pg');const pool=url=>new pg.Pool({connectionString:url,max:2,connectionTimeoutMillis:5000,statement_timeout:10000});
 const r=pool(env.OS_I2_DATABASE_URL),w=env.OS_I4_PUBLICATION_ENABLED==='true'&&env.OS_I3_DATABASE_URL?pool(env.OS_I3_DATABASE_URL):null;
 for(const p of [r,w].filter(Boolean))p.on('error',()=>console.warn('Execution database unavailable'));
 const server=createServer(handler({workspace:env.OS_I2_WORKSPACE,read:reader(r),write:w?publisher(w):null}));
 server.requestTimeout=15000;server.headersTimeout=5000;server.listen(Number(env.OS_I4_PORT||8791),'127.0.0.1');server.on('close',()=>{r.end();w?.end()});return server;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)start().catch(()=>{console.error('OS execution service unavailable');process.exitCode=1});
