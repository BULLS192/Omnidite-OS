import {createServer} from 'node:http';
import {pathToFileURL} from 'node:url';
import {hash,identifier,snapshot} from './contract.mjs';
export const PATH='/api/integrations/hq/portfolio';
export function handler({workspace,read}){
 if(!identifier(workspace)||typeof read!=='function')throw Error('Invalid OS integration configuration');
 return async(req,res)=>{
  const send=(status,body)=>{res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store, private','X-Content-Type-Options':'nosniff'});res.end(JSON.stringify(body))};
  if(req.url!==PATH)return send(404,{error:'Not found'});
  if(req.method!=='GET'){res.setHeader('Allow','GET');return send(405,{error:'Read only'})}
  const bearer=/^Bearer ([A-Za-z0-9_-]{43,128})$/.exec(req.headers.authorization||'');
  if(!bearer)return send(401,{error:'Unauthorized'});
  try{
   const r=await read(workspace,hash(bearer[1]));
   if(r?.authorized!==true)return send(401,{error:'Unauthorized'});
   if(r.snapshot===null)return send(404,{error:'No published snapshot'});
   return send(200,snapshot(r.snapshot,workspace));
  }catch{return send(503,{error:'Portfolio unavailable'})}
 };
}
export function reader(db){return async(w,d)=>(await db.query('select os_i2.read_snapshot($1,$2) as result',[w,d])).rows[0]?.result}
export async function start(env=process.env){
 if(!env.OS_I2_DATABASE_URL||!identifier(env.OS_I2_WORKSPACE))throw Error('Configure isolated database and workspace first');
 const {default:pg}=await import('pg');const pool=new pg.Pool({connectionString:env.OS_I2_DATABASE_URL,max:2,connectionTimeoutMillis:5000,statement_timeout:5000});
 pool.on('error',()=>console.warn('OS portfolio database unavailable'));
 const server=createServer(handler({workspace:env.OS_I2_WORKSPACE,read:reader(pool)}));
 server.requestTimeout=10000;server.headersTimeout=5000;
 server.listen(Number(env.OS_I2_PORT||8789),'127.0.0.1');
 server.on('close',()=>pool.end());return server;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)start().catch(()=>{console.error('OS portfolio service not configured');process.exitCode=1});
