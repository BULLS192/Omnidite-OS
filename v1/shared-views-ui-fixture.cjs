// UI fixture only: all API responses are synthetic, no authentication material or actual data.
const assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const {chromium}=require(process.env.OS_PLAYWRIGHT_MODULE);
(async()=>{
 const server=spawn(process.execPath,['server.mjs'],{env:{...process.env,PORT:'8788'},stdio:'ignore'});
 let browser;
 try{
  for(let n=0;n<30;n++){try{if((await fetch('http://127.0.0.1:8788/')).ok)break;}catch{}await new Promise(r=>setTimeout(r,300));}
  browser=await chromium.launch({headless:true});
  const w='00000000-0000-4000-8000-000000000001',d='00000000-0000-4000-8000-000000000002',b='00000000-0000-4000-8000-000000000003',g='00000000-0000-4000-8000-000000000004',c='00000000-0000-4000-8000-000000000005',i='00000000-0000-4000-8000-000000000006',j='00000000-0000-4000-8000-000000000007',v='00000000-0000-4000-8000-000000000008';
  const board={id:b,name:'Planning fixture',visibility:'workspace',folder_id:null},groups=[{id:g,name:'Tasks',position:0}],columns=[{id:c,name:'Effort',kind:'number',position:0,config:{}}],items=[{id:i,name:'My fixture task',group_id:g,position:0},{id:j,name:'Other fixture task',group_id:g,position:1}];
  const shared=[{id:v,name:'Shared effort',kind:'Pivot',settings:{query:'',filter:'',sort:'Position',hidden:[],pivot_group:'group',pivot_numeric:c}}];
  for(const role of ['owner','viewer']){
   const page=await browser.newPage({viewport:{width:1440,height:900},serviceWorkers:'block'}),errors=[];
   page.on('pageerror',e=>errors.push(String(e)));
   await page.route('**/api/v1/board-health',route=>route.fulfill({json:{service:'omnidite-os-board-v1',configured:true,workspace_id:w,dataset_id:d}}));
   await page.route('**/api/v1/boards',async route=>{
    const {operation,payload}=route.request().postDataJSON();let result;
    if(operation==='context')result={workspace:{id:w,name:'Fixture'},role,folders:[]};
    else if(operation==='list')result=[board];
    else if(operation==='profile_read')result={saved:false,display_name:'Fixture member',job_title:'',theme:'system',avatar_jpeg:null};
    else if(operation==='navigation')result={favorites:[],recent:[board]};
    else if(operation==='record_open')result={ok:true};
    else if(operation==='read')result={board,groups,columns,items,values:[{item_id:i,column_id:c,typed_value:6},{item_id:j,column_id:c,typed_value:4}],computed:[],connections:[],dependencies:[],updates:[],attachments:[],saved_views:[],shared_views:shared,editable:role==='owner'};
    else if(operation==='work_items')result={items:items.map(x=>({...x,board_id:b,board_name:board.name,assigned_to_me:x.id===i})),has_more:false};
    else if(operation==='shared_view_save'&&role==='owner'){assert.equal(payload.kind,'Pivot');assert.equal(payload.settings.pivot_numeric,c);assert.equal(payload.settings.pivot_group,'group');shared.push({id:'00000000-0000-4000-8000-000000000009',...payload});result={id:shared.at(-1).id};}
    else return route.fulfill({status:403,json:{error:'Unexpected synthetic operation'}});
    return route.fulfill({json:{result}});
   });
   await page.goto('http://127.0.0.1:8788/');
   const panel=page.locator('#os-v1-connected');
   await panel.getByRole('heading',{name:board.name,exact:true}).waitFor();
   await panel.getByRole('button',{name:'Shared effort',exact:true}).click();
   await panel.getByText('Numeric summary: Effort',{exact:true}).waitFor();
   assert.equal(await panel.getByLabel('Pivot group by',{exact:true}).inputValue(),'group');
   assert.equal(await panel.getByLabel('Pivot numeric column',{exact:true}).inputValue(),c);
   assert.equal(await panel.getByRole('button',{name:'Update view',exact:true}).count(),role==='owner'?1:0);
   if(role==='owner'){
    const respond=dialog=>dialog.type()==='prompt'?dialog.accept('New shared planning'):dialog.accept();
    page.on('dialog',respond);await panel.getByRole('button',{name:'Save shared view',exact:true}).click();
    await panel.getByRole('button',{name:'New shared planning',exact:true}).waitFor();page.off('dialog',respond);
   }else{assert.equal(await panel.getByRole('button',{name:'Save shared view',exact:true}).count(),0);}
   await panel.getByRole('button',{name:'My Work',exact:true}).click();
   await panel.getByRole('button',{name:'Other fixture task',exact:true}).waitFor();
   await panel.getByLabel('Assigned to me',{exact:true}).check();
   await panel.getByRole('button',{name:'My fixture task',exact:true}).waitFor();
   assert.equal(await panel.getByRole('button',{name:'Other fixture task',exact:true}).count(),0);
   assert.deepEqual(errors,[]);await page.close();
  }
 }finally{if(browser)await browser.close();server.kill();}
})().catch(e=>{console.error(e);process.exitCode=1;});
