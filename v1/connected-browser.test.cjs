const assert=require('node:assert/strict');
const {chromium}=require(process.env.OS_PLAYWRIGHT_MODULE);
(async()=>{
 const {startGateway}=await import('./board-gateway.mjs');
 const server=await startGateway({...process.env,OS_V1_BOARD_ENABLED:'true',OS_V1_BOARD_PORT:'8793'});
 let browser;
 try{
  browser=await chromium.launch({headless:true});
  const page=await browser.newPage({viewport:{width:1440,height:900}}),errors=[];page.on('pageerror',e=>errors.push(String(e)));
  const url='http://127.0.0.1:8793/';
  const board=page.locator('#os-v1-connected');
  async function connect(token){
   await page.locator('.sidebar').getByRole('button',{name:/Connected boards/}).click();
   await board.getByRole('textbox',{name:'Workspace ID'}).fill('00000000-0000-4000-8000-000000000001');
   await board.getByRole('textbox',{name:'Active dataset ID'}).fill('00000000-0000-4000-8000-000000000002');
   await board.locator('input[type=password]').fill(token);
   await board.getByRole('button',{name:'Connect',exact:true}).click();
   await board.getByRole('button',{name:/Fixture board/}).waitFor();
   await board.getByRole('button',{name:/Fixture board/}).click();
   await board.getByRole('heading',{name:'Fixture board',exact:true}).waitFor();
  }
  await page.goto(url);await connect('x'.repeat(43));
  page.once('dialog',d=>d.accept('Persistent connected task'));
  await board.getByRole('button',{name:'+ Item',exact:true}).click();
  await board.getByRole('button',{name:'Persistent connected task',exact:true}).waitFor();
  await board.getByRole('combobox',{name:'Status for Persistent connected task'}).selectOption('Done');
  await board.getByRole('status').getByText('Connected · database-backed records').waitFor();
  await board.getByRole('button',{name:'Persistent connected task',exact:true}).click();
  await board.getByRole('textbox',{name:'Connected update'}).fill('Persisted update');
  await board.getByRole('button',{name:'Post update',exact:true}).click();
  await board.getByRole('status').getByText('Connected · database-backed records').waitFor();
  await board.getByRole('button',{name:'Kanban',exact:true}).click();
  await board.locator('.os-v1-lane').filter({has:board.getByRole('heading',{name:'Done',exact:true})}).getByRole('button',{name:'Persistent connected task',exact:true}).waitFor();
  await board.getByRole('combobox',{name:'Connected Kanban status for Persistent connected task'}).selectOption('Working on it');
  await board.getByRole('status').getByText('Connected · database-backed records').waitFor();
  await board.locator('.os-v1-lane').filter({has:board.getByRole('heading',{name:'Working on it',exact:true})}).getByRole('button',{name:'Persistent connected task',exact:true}).waitFor();
  await board.getByRole('combobox',{name:'Connected Kanban status for Persistent connected task'}).selectOption('Done');
  await board.getByRole('status').getByText('Connected · database-backed records').waitFor();
  await board.getByRole('button',{name:'My Work',exact:true}).click();
  await board.getByRole('textbox',{name:'Connected assignee filter'}).fill('Unassigned');
  await board.locator('.os-v1-schedule-row').getByRole('button',{name:'Persistent connected task',exact:true}).waitFor();
  await board.getByRole('button',{name:'Table',exact:true}).click();
  await board.getByRole('combobox',{name:'Connected status filter'}).selectOption('Stuck');
  assert.equal(await board.getByRole('button',{name:'Persistent connected task',exact:true}).count(),0);
  await board.getByRole('combobox',{name:'Connected status filter'}).selectOption('Done');
  await board.getByRole('button',{name:'Persistent connected task',exact:true}).waitFor();
  assert.equal(await page.evaluate(()=>Object.values(localStorage).some(v=>v.includes('x'.repeat(43))||v.includes('Persistent connected task'))),false);
  await page.reload();await connect('y'.repeat(43));
  await board.getByRole('button',{name:'Persistent connected task',exact:true}).waitFor();
  assert.equal(await board.getByRole('combobox',{name:'Status for Persistent connected task'}).count(),0);
  await board.getByText('Done',{exact:true}).waitFor();
  assert.equal(await board.getByRole('button',{name:'+ Item',exact:true}).count(),0);
  await board.getByRole('button',{name:'Persistent connected task',exact:true}).click();
  await board.getByText('fixture-owner: Persisted update',{exact:true}).waitFor();
  assert.deepEqual(errors,[]);
  const privatePath=await page.request.get(url+'v1/005_board_access.sql');assert.equal(privatePath.status(),404);
  console.log('Connected browser owner write, viewer read, reload persistence, no credential storage, private source rejection passed');
 }finally{if(browser)await browser.close();await new Promise(r=>server.close(r));}
})().catch(e=>{console.error(e);process.exitCode=1;});
