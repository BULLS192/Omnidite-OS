import {createServer} from 'node:http';
import {createHash,randomBytes} from 'node:crypto';
import {pathToFileURL} from 'node:url';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const OPS=new Set(['context','list','work_items','read','create_folder','rename_folder','create_board','rename_board','move_board','soft_delete_board','create_group','rename_group','create_column','rename_column','create_item','rename_item','move_item','set_cell','post_update','soft_delete_item','bulk_set_cell','patch_cells','add_dependency','remove_dependency','upload_attachment','download_attachment','set_column_position','set_group_position','set_item_position','profile_read','profile_save','directory','team_list','team_create','team_update','team_add_member','team_remove_member','team_archive','navigation','record_open','set_favorite','workspace_search','move_folder','board_settings','group_color','reorder_groups','duplicate_items','configure_labels','save_view','archive_view','configure_formula','configure_mirror','set_connection','board_access','set_board_access','template_save','doc_save','doc_archive','form_create','form_archive','form_submit','automation_list','automation_create','automation_toggle','automation_archive','restore_reference','set_member_role','template_list','template_create_board','governance_board_create','template_archive','inbox_list','inbox_read','dashboard_list','dashboard_create','dashboard_archive','dashboard_read','dashboard_layout_save','shared_view_save','shared_view_archive','archive_board','duplicate_board','workspace_list','workspace_create','workspace_rename','workspace_grant_candidates','workspace_member_grant','workspace_member_suspend','recycle_list','recycle_restore','approval_list','approval_request','approval_decide','approval_gate_set','baseline_list','baseline_read','baseline_capture','program_list','portfolio_save','portfolio_archive','program_save','program_archive','program_review_add','resource_plan_read','resource_calendar_save','dependency_plan','cross_dependency_add','cross_dependency_remove','dependency_apply','date_automation_list','date_automation_create','date_automation_toggle','date_automation_archive','date_automation_run','column_presentation_save']);
const ROOT_OPS=new Set(['context','list','work_items','create_folder','rename_folder','create_board','profile_read','profile_save','directory','team_list','team_create','team_update','team_add_member','team_remove_member','team_archive','navigation','record_open','set_favorite','workspace_search','move_folder','restore_reference','set_member_role','template_list','template_create_board','governance_board_create','template_archive','inbox_list','inbox_read','dashboard_list','dashboard_create','dashboard_archive','dashboard_read','dashboard_layout_save','workspace_list','workspace_create','workspace_rename','workspace_grant_candidates','workspace_member_grant','workspace_member_suspend','recycle_list','recycle_restore','program_list','portfolio_save','portfolio_archive','program_save','program_archive','program_review_add','resource_plan_read','resource_calendar_save','dependency_plan','cross_dependency_add','cross_dependency_remove','dependency_apply']);
const ACCOUNT_OPS=new Set(['account_invite_create','account_invite_list','account_invite_revoke','account_invite_accept','account_recovery_create','account_recovery_status','account_recovery_revoke','account_recover']);
const AUTH_OPS=new Set(['auth_exchange','auth_login','auth_logout','auth_account','auth_enroll']);
const COOKIE='__Host-omnidite-session';
const EXACT=['workspace_id','dataset_id','board_id','operation','payload'];
export const BOARD_PATH='/api/v1/boards';
export const hashToken=t=>createHash('sha256').update(t).digest('hex');
export const dbRequest=db=>async (digest,b)=>(await db.query('select os_v1.board_request_v25($1,$2,$3,$4,$5,$6::jsonb) as result',[digest,b.workspace_id,b.dataset_id,b.board_id,b.operation,JSON.stringify(b.payload)])).rows[0].result;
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
 if(!b||typeof b!=='object'||Array.isArray(b)||Object.keys(b).length!==EXACT.length||!EXACT.every(k=>Object.hasOwn(b,k))||!UUID.test(b.workspace_id)||!UUID.test(b.dataset_id)||!(OPS.has(b.operation)||AUTH_OPS.has(b.operation)||ACCOUNT_OPS.has(b.operation))||!((ROOT_OPS.has(b.operation)||AUTH_OPS.has(b.operation)||ACCOUNT_OPS.has(b.operation))?b.board_id===null:UUID.test(b.board_id))||!b.payload||typeof b.payload!=='object'||Array.isArray(b.payload))throw Error('Invalid request');
 return b;
}
export const dbOrganization=db=>async(digest,b,cookieMode,scope)=>(await db.query('select os_v1.organization_request_v15($1,$2,$3,$4,$5,$6::jsonb,$7,$8,$9) as result',[digest,b.workspace_id,b.dataset_id,b.board_id,b.operation,JSON.stringify(b.payload),cookieMode,scope?.workspaceId||null,scope?.datasetId||null])).rows[0].result;
export const dbAccount=db=>async(action,digest,issued,submitted,b,p,cookieMode)=>(await db.query('select os_v1.account_request($1,$2,$3,$4,$5,$6,$7::jsonb,$8) as result',[action,digest,issued,submitted,b.workspace_id,b.dataset_id,JSON.stringify(p),cookieMode])).rows[0].result;
export const dbAuth=db=>async(action,digest,next,b,email,password,cookieMode)=>(await db.query('select os_v1.auth_request($1,$2,$3,$4,$5,$6,$7,$8) as result',[action,digest,next,b.workspace_id,b.dataset_id,email,password,cookieMode])).rows[0].result;
export function boardHandler(request,{scope=null,auth=null,organization=null,account=null,origin=null}={}){
 if(typeof request!=='function')throw Error('Missing board service');
 return async(req,res)=>{
 const send=(status,v,headers={})=>{if(res.destroyed)return;res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store, private','X-Content-Type-Options':'nosniff',...headers});res.end(JSON.stringify(v));};
 if(req.url==='/api/v1/board-health'&&req.method==='GET')return send(200,{service:'omnidite-os-board-v1',configured:true,...(scope&&UUID.test(scope.workspaceId)&&UUID.test(scope.datasetId)?{workspace_id:scope.workspaceId,dataset_id:scope.datasetId}:{})});
 if(req.url!==BOARD_PATH)return send(404,{error:'Unavailable'});
 if(req.method!=='POST')return send(405,{error:'Method not allowed'});
 const m=/^Bearer ([A-Za-z0-9_-]{43,128})$/.exec(req.headers.authorization||'');
 const cookies=(req.headers.cookie||'').split(';').map(x=>x.trim()).filter(x=>x.startsWith(COOKIE+'='));
 const cookie=cookies.length===1?cookies[0].slice(COOKIE.length+1):'';
 const session=/^[A-Za-z0-9_-]{43}$/.test(cookie)?cookie:null;
 const sameOrigin=!!origin&&req.headers.origin===origin&&req.headers['x-os-session']==='1'&&(!req.headers['sec-fetch-site']||req.headers['sec-fetch-site']==='same-origin');
 let b;try{b=await parse(req);}catch{return send(400,{error:'Invalid request'});}
 const cookieMode=!m&&!!session,digest=m?hashToken(m[1]):session?hashToken(session):null;
 if(ACCOUNT_OPS.has(b.operation)){
  if(!account||!sameOrigin)return send(403,{error:'Account request rejected'});
  if(scope&&UUID.test(scope.workspaceId)&&UUID.test(scope.datasetId)&&(scope.workspaceId!==b.workspace_id||scope.datasetId!==b.dataset_id))return send(403,{error:'Account request rejected'});
  const action=b.operation.slice(8),p=b.payload,publicAction=['invite_accept','recover'].includes(action);
  if(!publicAction&&!digest)return send(401,{error:'Sign in required'});
  if(Object.keys(p).some(k=>!['email','password','name','role','id','code'].includes(k))||Object.values(p).some(v=>typeof v!=='string'||v.length>254))return send(400,{error:'Invalid account request'});
  if(publicAction&&!/^[A-Za-z0-9_-]{43}$/.test(p.code||''))return send(400,{error:'Invalid account request'});
  const {code,...fields}=p,issued=['invite_create','recovery_create'].includes(action)?randomBytes(32).toString('base64url'):null;
  try{
   const result=await account(action,publicAction?null:digest,issued?hashToken(issued):null,publicAction?hashToken(code):null,b,fields,publicAction?false:cookieMode);
   if(!result?.ok)return send(401,{error:'Account request rejected or temporarily limited'});
   return send(200,{result:{...result,...(issued?{code:issued}:{})}},action==='recover'?{'Set-Cookie':COOKIE+'=; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=0'}:{});
  }catch{return send(503,{error:'Account service unavailable'});}
 }
 if(AUTH_OPS.has(b.operation)){
  if(!auth||!sameOrigin)return send(403,{error:'Sign-in request rejected'});
  if(scope&&UUID.test(scope.workspaceId)&&UUID.test(scope.datasetId)&&(scope.workspaceId!==b.workspace_id||scope.datasetId!==b.dataset_id))return send(403,{error:'Sign-in request rejected'});
  const action=b.operation.slice(5),p=b.payload;
  if(Object.keys(p).some(k=>!['email','password'].includes(k))||Object.values(p).some(v=>typeof v!=='string'||v.length>254))return send(400,{error:'Invalid sign-in request'});
  if(action!=='login'&&!digest)return send(401,{error:'Sign in required'});
  if(action==='exchange'&&!m)return send(401,{error:'Recovery token required'});
  const issue=['login','exchange'].includes(action),next=issue?randomBytes(32).toString('base64url'):null;
  try{
   const result=await auth(action,digest,next?hashToken(next):null,b,p.email||null,p.password||null,cookieMode);
   if(!result?.ok&&action==='logout'&&cookieMode)return send(200,{result:{ok:true}},{'Set-Cookie':COOKIE+'=; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=0'});
   if(!result?.ok)return send(401,{error:'Sign-in rejected or temporarily limited'});
   const headers=issue?{'Set-Cookie':COOKIE+'='+next+'; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age='+Math.min(2592000,result.max_age)}:action==='logout'?{'Set-Cookie':COOKIE+'=; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=0'}:{};
   return send(200,{result:{ok:true,...(action==='account'?{email:result.email||null}:{})}},headers);
  }catch{return send(503,{error:'Sign-in service unavailable'});}
 }
 if(!digest||(!m&&(!auth||!sameOrigin)))return send(401,{error:'Unauthorized'});
 try{
  if(organization)return send(200,{result:await organization(digest,b,cookieMode,scope&&UUID.test(scope.workspaceId)&&UUID.test(scope.datasetId)?scope:null)});
  if(auth&&!(await auth('check',digest,null,b,null,null,cookieMode))?.ok)return send(401,{error:'Sign-in expired'});
  return send(200,{result:await request(digest,b)});
 }
 catch(e){return send(e.code==='28000'?401:e.code==='42501'?403:['23503','23514','22023','22P02','22007','22008','23502'].includes(e.code)?400:['23505','40001','40P01'].includes(e.code)?409:503,{error:'Board request rejected'});}
 };
}
export async function start(env=process.env){
 if(env.OS_V1_BOARD_ENABLED!=='true'||!env.OS_V1_BOARD_DATABASE_URL)throw Error('Board service disabled');
 const {default:pg}=await import('pg');
 const db=new pg.Pool({connectionString:env.OS_V1_BOARD_DATABASE_URL,max:2,connectionTimeoutMillis:5000,statement_timeout:10000});
 db.on('error',()=>console.warn('Board database unavailable'));
 const server=createServer(boardHandler(dbRequest(db),{auth:dbAuth(db),organization:dbOrganization(db),account:dbAccount(db),origin:'http://127.0.0.1:'+Number(env.OS_V1_BOARD_PORT||8793)}));server.requestTimeout=15000;server.headersTimeout=5000;
 server.listen(Number(env.OS_V1_BOARD_PORT||8793),'127.0.0.1');server.on('close',()=>db.end());return server;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)start().catch(()=>{console.error('OS board service unavailable');process.exitCode=1});
