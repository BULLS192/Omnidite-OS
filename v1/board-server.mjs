import {createServer} from 'node:http';
import {createHash} from 'node:crypto';
import {pathToFileURL} from 'node:url';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const OPS=new Set(['context','list','work_items','read','create_folder','rename_folder','create_board','rename_board','move_board','soft_delete_board','create_group','rename_group','create_column','rename_column','create_item','rename_item','move_item','set_cell','post_update','soft_delete_item','bulk_set_cell','add_dependency','remove_dependency','upload_attachment','download_attachment','set_column_position','set_group_position','set_item_position','profile_read','profile_save','directory','team_list','team_create','team_update','team_add_member','team_remove_member','team_archive','navigation','record_open','set_favorite','workspace_search','move_folder','board_settings','group_color','reorder_groups','duplicate_items','configure_labels','save_view','archive_view','configure_formula','configure_mirror','set_connection','board_access','set_board_access','template_save','doc_save','doc_archive','form_create','form_archive','form_submit','automation_list','automation_create','automation_toggle','automation_archive','restore_reference','set_member_role','template_list','template_create_board','template_archive','inbox_list','inbox_read','dashboard_list','dashboard_create','dashboard_archive','dashboard_read']);
const ROOT_OPS=new Set(['context','list','work_items','create_folder','rename_folder','create_board','profile_read','profile_save','directory','team_list','team_create','team_update','team_add_member','team_remove_member','team_archive','navigation','record_open','set_favorite','workspace_search','move_folder','restore_reference','set_member_role','template_list','template_create_board','template_archive','inbox_list','inbox_read','dashboard_list','dashboard_create','dashboard_archive','dashboard_read']);
const EXACT=['workspace_id','dataset_id','board_id','operation','payload'];
export const BOARD_PATH='/api/v1/boards';
export const hashToken=t=>createHash('sha256').update(t).digest('hex');
export const dbRequest=db=>async (digest,b)=>(await db.query('select os_v1.board_request_v11($1,$2,$3,$4,$5,$6::jsonb) as result',[digest,b.workspace_id,b.dataset_id,b.board_id,b.operation,JSON.stringify(b.payload)])).rows[0].result;
async function parse(req){
 if(!/^application\/json(?:;|$)/i.test(req.headers['content-type']||''))throw Error('JSON required');
 let b;
 if(req.body!==undefined){
  const raw=Buffer.isBuffer(req.body)?req.body:Buffer.from(typeof req.body==='string'?req.body:JSON.stringify(req.body),'utf8');
  if(raw.length>360000)throw Error('Too large');b=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(raw));
 }else{
  const chunks=[];let n=0;for await(const c of req){n+=c.length;if(n>360000)throw Error('Too large');chunks.push(c);}
  b=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks)));
 }
 if(!b||typeof b!=='object'||Array.isArray(b)||Object.keys(b).length!==EXACT.length||!EXACT.every(k=>Object.hasOwn(b,k))||!UUID.test(b.workspace_id)||!UUID.test(b.dataset_id)||!OPS.has(b.operation)||!(ROOT_OPS.has(b.operation)?b.board_id===null:UUID.test(b.board_id))||!b.payload||typeof b.payload!=='object'||Array.isArray(b.payload))throw Error('Invalid request');
 return b;
}
export function boardHandler(request,{scope=null}={}){
 if(typeof request!=='function')throw Error('Missing board service');
 return async(req,res)=>{
 const send=(status,v)=>{if(res.destroyed)return;res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store, private','X-Content-Type-Options':'nosniff'});res.end(JSON.stringify(v));};
 if(req.url==='/api/v1/board-health'&&req.method==='GET')return send(200,{service:'omnidite-os-board-v1',configured:true,...(scope&&UUID.test(scope.workspaceId)&&UUID.test(scope.datasetId)?{workspace_id:scope.workspaceId,dataset_id:scope.datasetId}:{})});
 if(req.url!==BOARD_PATH)return send(404,{error:'Unavailable'});
 if(req.method!=='POST')return send(405,{error:'Method not allowed'});
 const m=/^Bearer ([A-Za-z0-9_-]{43,128})$/.exec(req.headers.authorization||'');
 if(!m)return send(401,{error:'Unauthorized'});
 let b;try{b=await parse(req);}catch{return send(400,{error:'Invalid request'});}
 try{return send(200,{result:await request(hashToken(m[1]),b)});}
 catch(e){return send(e.code==='42501'?403:['23503','23514','22023','22P02','22007','22008','23502'].includes(e.code)?400:['23505','40001','40P01'].includes(e.code)?409:503,{error:'Board request rejected'});}
 };
}
export async function start(env=process.env){
 if(env.OS_V1_BOARD_ENABLED!=='true'||!env.OS_V1_BOARD_DATABASE_URL)throw Error('Board service disabled');
 const {default:pg}=await import('pg');
 const db=new pg.Pool({connectionString:env.OS_V1_BOARD_DATABASE_URL,max:2,connectionTimeoutMillis:5000,statement_timeout:10000});
 db.on('error',()=>console.warn('Board database unavailable'));
 const server=createServer(boardHandler(dbRequest(db)));server.requestTimeout=15000;server.headersTimeout=5000;
 server.listen(Number(env.OS_V1_BOARD_PORT||8793),'127.0.0.1');server.on('close',()=>db.end());return server;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)start().catch(()=>{console.error('OS board service unavailable');process.exitCode=1});
