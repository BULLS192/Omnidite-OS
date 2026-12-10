// No backend access unless an isolated active dataset and restricted database role
// have been provisioned and the production switch has been explicitly enabled.
import {boardHandler,dbRequest,dbAuth,dbOrganization,dbAccount} from './board-server.mjs';
export function enabled(env=process.env){
 if(env.OS_V1_BOARD_ENABLED!=='true'||!env.OS_V1_BOARD_DATABASE_URL)return false;
 try{
  const u=new URL(env.OS_V1_BOARD_DATABASE_URL);
  return ['postgres:','postgresql:'].includes(u.protocol)&&Boolean(u.username&&u.password&&u.hostname&&u.pathname.length>1)&&u.searchParams.get('sslmode')==='verify-full'&&!u.searchParams.has('sslcert')&&!u.searchParams.has('sslkey')&&!u.searchParams.has('sslrootcert');
 }catch{return false;}
}
function send(res,status,payload){res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store, private','X-Content-Type-Options':'nosniff'});res.end(JSON.stringify(payload));}
let handlerPromise;
async function configuredHandler(){
 if(!handlerPromise)handlerPromise=import('pg').then(({default:pg})=>{
  const pool=new pg.Pool({connectionString:process.env.OS_V1_BOARD_DATABASE_URL,max:2,connectionTimeoutMillis:5000,statement_timeout:10000,idleTimeoutMillis:10000});
  pool.on('error',()=>console.warn('Board service database unavailable'));
  return boardHandler(dbRequest(pool),{auth:dbAuth(pool),organization:dbOrganization(pool),account:dbAccount(pool),origin:'https://os.omnidite.com',scope:{workspaceId:process.env.OS_V1_WORKSPACE_ID,datasetId:process.env.OS_V1_DATASET_ID}});
 }).catch(e=>{handlerPromise=undefined;throw e;});
 return handlerPromise;
}
export async function vercelBoard(req,res){
 if(!enabled())return send(res,503,{error:'Connected board service disabled',configured:false});
 try{return await (await configuredHandler())(req,res);}catch{return send(res,503,{error:'Connected board service unavailable'});}
}
