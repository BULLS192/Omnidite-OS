const assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const {chromium}=require(process.env.OS_PLAYWRIGHT_MODULE);
(async()=>{
 const server=spawn(process.execPath,['server.mjs'],{env:{...process.env,PORT:'8788'},stdio:'ignore'});
 let browser;
 try{
  for(let n=0;n<30;n++){try{if((await fetch('http://127.0.0.1:8788/')).ok)break;}catch{}await new Promise(r=>setTimeout(r,300));}
  browser=await chromium.launch({headless:true});
  const page=await browser.newPage({viewport:{width:1440,height:900}});
  const errors=[];page.on('pageerror',e=>errors.push(String(e)));
  await page.goto('http://127.0.0.1:8788/');
  await page.locator('#os-v1-board').getByRole('heading',{name:'Portfolio execution',exact:true}).waitFor();
  assert.equal(await page.locator('#os-v1-board tbody tr').count(),7);
  await page.getByRole('combobox',{name:'Appearance theme'}).selectOption('dark');
  assert.equal(await page.locator('html').getAttribute('data-os-theme'),'dark');
  const darkBackground=await page.locator('#os-v1-board').evaluate(el=>getComputedStyle(el).backgroundColor);
  assert.notEqual(darkBackground,'rgb(255, 255, 255)');
  await page.getByRole('combobox',{name:'Appearance theme'}).selectOption('light');
  assert.equal(await page.locator('html').getAttribute('data-os-theme'),'light');
  const density=page.getByRole('combobox',{name:'Interface density'});
  await density.selectOption('compact');
  assert.equal(await page.locator('html').getAttribute('data-os-density'),'compact');
  await page.reload();
  await page.locator('#os-v1-board').getByRole('heading',{name:'Portfolio execution',exact:true}).waitFor();
  assert.equal(await density.inputValue(),'compact');
  await density.selectOption('comfortable');
  assert.equal(await page.locator('html').getAttribute('data-os-density'),'comfortable');
  await density.selectOption('standard');
  await page.getByRole('searchbox',{name:'Search items'}).fill('roadmap');
  assert.equal(await page.locator('#os-v1-board tbody tr').count(),1);
  await page.getByRole('searchbox',{name:'Search items'}).fill('');
  await page.getByRole('button',{name:'+ New item',exact:true}).click();
  await page.getByRole('textbox',{name:'Item name',exact:true}).fill('Browser fixture task');
  await page.getByRole('textbox',{name:'Item name',exact:true}).press('Tab');
  await page.getByRole('textbox',{name:'New subitem'}).fill('Fixture subitem');
  await page.getByRole('button',{name:'Add subitem'}).click();
  await page.getByText('Fixture subitem',{exact:true}).waitFor();
  await page.getByRole('textbox',{name:'Write an update'}).fill('Fixture update');
  await page.getByRole('button',{name:'Post update'}).click();
  await page.getByText('Fixture update',{exact:true}).waitFor();
  await page.locator('.os-v1-detail-head button').click();
  await page.getByRole('button',{name:/Kanban/}).click();
  await page.locator('.os-v1-task-card').filter({hasText:'Browser fixture task'}).waitFor();
  await page.getByRole('combobox',{name:'Change status for Browser fixture task'}).selectOption('Done');
  await page.locator('.os-v1-lane').filter({has:page.getByRole('heading',{name:'Done',exact:true})}).getByRole('button',{name:'Browser fixture task'}).waitFor();
  await page.locator('.sidebar nav').getByRole('button',{name:'Portfolio',exact:true}).click();
  await page.locator('#portfolio.active').waitFor();
  await page.locator('.sidebar nav').getByRole('button',{name:/Sales pipeline/}).click();
  await page.locator('#os-v1-board').getByRole('heading',{name:'Sales pipeline',exact:true}).waitFor();
  await page.reload();
  await page.locator('#os-v1-board').getByRole('heading',{name:'Portfolio execution',exact:true}).waitFor();
  assert.equal(await page.locator('#os-v1-board tbody tr').count(),8);
  await page.getByRole('button',{name:'Browser fixture task',exact:true}).waitFor();
  await page.getByRole('button',{name:'Timeline',exact:true}).click();
  await page.locator('.os-v1-timeline-row').first().waitFor();
  await page.getByRole('button',{name:'Calendar',exact:true}).click();
  await page.locator('.os-v1-calendar-group').first().waitFor();
  await page.getByRole('button',{name:'My Work',exact:true}).click();
  await page.getByRole('textbox',{name:'Filter assignee'}).fill('Engineering');
  await page.locator('.os-v1-schedule-row').first().waitFor();

  await page.locator('.sidebar nav').getByRole('button',{name:/Archive vault/}).click();
  const archive=page.locator('#os-v1-archive');
  const fs=require('node:fs/promises'),path=require('node:path'),os=require('node:os');
  const tmp=await fs.mkdtemp(path.join(os.tmpdir(),'os-archive-fixture-'));
  try{
   const folder=path.join(tmp,'active_boards','123');await fs.mkdir(folder,{recursive:true});
   for(const [name,data] of Object.entries({
     metadata:{id:'123',name:'Local archive fixture',groups:[{id:'g',title:'Group'}],columns:[{id:'st',title:'Status',type:'status'}],views:[]},
     items:[{id:'1',name:'Private local fixture item',group:{id:'g'},column_values:[{id:'st',text:'Done'}]}],
     updates:[{id:'u',item_id:'1',body:'<img src=x onerror=alert(1)>'}],
     complete:{id:'123',items:1,updates:1}
   }))await fs.writeFile(path.join(folder,name+'.json'),JSON.stringify(data));
   const calls=[];const onReq=req=>{if(req.method()!=='GET')calls.push(req.url());};page.on('request',onReq);
   await archive.getByLabel('Select local Monday backup folder').setInputFiles(tmp);
   await archive.getByRole('button',{name:'Open local board Local archive fixture 123'}).click();
   await archive.getByRole('button',{name:'Private local fixture item',exact:true}).click();
   await archive.getByText('<img src=x onerror=alert(1)>',{exact:true}).waitFor();
   assert.equal(await archive.locator('.os-v1-archive-updates img').count(),0);
   assert.equal(await page.evaluate(()=>Object.values(localStorage).some(v=>v.includes('Private local fixture item'))),false);
   await archive.getByRole('button',{name:'Validate all snapshots',exact:true}).click();
   await archive.getByText('1 valid snapshots · 0 failed · 1 items · 1 updates · 0 repeated board IDs',{exact:true}).waitFor();
   const reportPromise=page.waitForEvent('download');
   await archive.getByRole('button',{name:'Download anonymous validation summary',exact:true}).click();
   const report=await reportPromise;const summary=JSON.parse(await fs.readFile(await report.path(),'utf8'));
   assert.equal(summary.valid_snapshots,1);assert.equal(summary.content_imported,false);
   assert.equal(JSON.stringify(summary).includes('Private local fixture item'),false);
   assert.deepEqual(calls,[]);
   await archive.getByRole('button',{name:'Clear local archive'}).click();
   assert.equal(await archive.getByRole('button',{name:'Private local fixture item',exact:true}).count(),0);
   page.off('request',onReq);
  }finally{await fs.rm(tmp,{recursive:true,force:true});}
  assert.deepEqual(errors,[]);
  const mobile=await browser.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
  await mobile.goto('http://127.0.0.1:8788/');
  await mobile.locator('#os-v1-board').getByRole('heading',{name:'Portfolio execution',exact:true}).waitFor();
  assert.equal(await mobile.locator('.sidebar').isVisible(),false);
  await mobile.getByRole('button',{name:'Toggle workspace navigation'}).click();
  await mobile.locator('.sidebar').getByRole('button',{name:/Sales pipeline/}).click();
  await mobile.locator('#os-v1-board').getByRole('heading',{name:'Sales pipeline',exact:true}).waitFor();
  assert.equal(await mobile.locator('.sidebar').isVisible(),false);
  console.log('Desktop and mobile isolated browser fixtures passed');
 }finally{if(browser)await browser.close();server.kill();}
})().catch(e=>{console.error(e);process.exitCode=1;});
