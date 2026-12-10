// Loopback-only gateway for isolated acceptance or a reviewed reverse proxy.
// Serve only built public shell assets. No repository paths or private files.
import {createServer} from 'node:http';
import {readFile} from 'node:fs/promises';
import {resolve,extname} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {boardHandler,dbRequest,dbAuth,dbOrganization,dbAccount} from './board-server.mjs';
const root=fileURLToPath(new URL('../out/',import.meta.url));
const allowed=new Set(['index.html','styles.css','app.js','seed.js','manifest.webmanifest','service-worker.js','oskit/core.mjs','oskit/ui.mjs','oskit/boot.mjs','oskit/ui.css','oskit/access.css','oskit/profiles/omnidite.mjs','assets/os-icon.svg','i6/activity.mjs','i7/contract.mjs','i7/ui.mjs']);
const mime={'.html':'text/html; charset=utf-8','.css':'text/css; charset=utf-8','.js':'text/javascript; charset=utf-8','.mjs':'text/javascript; charset=utf-8','.webmanifest':'application/manifest+json','.svg':'image/svg+xml'};
export function gateway(request,options={}){
 const api=boardHandler(request,options);
 return createServer(async(req,res)=>{
  if(req.url?.startsWith('/api/'))return api(req,res);
  if(req.method!=='GET'&&req.method!=='HEAD'){res.writeHead(405);return res.end();}
  const path=req.url?.split('?')[0]==='/'?'index.html':req.url?.split('?')[0]?.slice(1);
  if(!allowed.has(path)){res.writeHead(404);return res.end();}
  try{const data=await readFile(resolve(root,path));res.writeHead(200,{'Content-Type':mime[extname(path)],'X-Content-Type-Options':'nosniff','Cache-Control':'no-store','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; connect-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'self'; frame-ancestors 'none'"});res.end(req.method==='HEAD'?undefined:data);}catch{res.writeHead(404);res.end();}
 });
}
export async function startGateway(env=process.env){
 if(env.OS_V1_BOARD_ENABLED!=='true'||!env.OS_V1_BOARD_DATABASE_URL)throw Error('Connected gateway disabled');
 const {default:pg}=await import('pg');const db=new pg.Pool({connectionString:env.OS_V1_BOARD_DATABASE_URL,max:2,connectionTimeoutMillis:5000,statement_timeout:10000});
 db.on('error',()=>console.warn('Board database unavailable'));
 const server=gateway(dbRequest(db),{auth:dbAuth(db),organization:dbOrganization(db),account:dbAccount(db),origin:'http://127.0.0.1:'+Number(env.OS_V1_BOARD_PORT||8793)});server.requestTimeout=15000;server.headersTimeout=5000;server.on('close',()=>db.end());
 await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(Number(env.OS_V1_BOARD_PORT||8793),'127.0.0.1',resolve);});return server;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)startGateway().catch(()=>{console.error('Connected gateway unavailable');process.exitCode=1;});
