const assert=require('node:assert/strict');
const fs=require('node:fs/promises');
const os=require('node:os');
const path=require('node:path');
const {randomUUID}=require('node:crypto');
const {_electron:electron}=require('playwright-core');
(async()=>{
  const root=await fs.mkdtemp(path.join(os.tmpdir(),'lifeos-smoke-'));
  const workspace=path.join(root,'workspace.json');
  const fixture='Windows smoke '+randomUUID();
  const dataset='Synthetic smoke dataset';
  const id=randomUUID();
  let app;
  async function launch(){
    const executablePath=process.env.LIFEOS_WINDOWS_EXE;
    app=await electron.launch({...(executablePath?{executablePath,args:['--lifeos-smoke-test']}:{args:[path.resolve(__dirname,'..'),'--lifeos-smoke-test']}),env:{...process.env,LIFEOS_TEST_DATA_DIR:root},timeout:60000});
    app.process().stdout?.on("data",d=>process.stdout.write(d));app.process().stderr?.on("data",d=>process.stderr.write(d));
    const page=await app.firstWindow();
    page.on("pageerror",e=>console.error("Renderer error:",e));
    await page.waitForLoadState('domcontentloaded');
    await page.waitForFunction(()=>Boolean(window.lifeOSNative&&window.webkit?.messageHandlers?.lifeos),null,{timeout:30000});
    return page;
  }
  const snapshot=async()=>JSON.parse(await fs.readFile(workspace,'utf8'));
  try{
    let page=await launch();
    assert.equal(await page.evaluate(()=>state.tasks.length+state.projects.length+state.notes.length+state.reminders.length+state.training.length),0,'Fresh workspace is not empty');
    await page.evaluate(()=>window.lifeOSNative.go('Tasks'));
    await page.locator('#pageToolbar button[onclick="quickAdd()"]').click();
    await page.locator('#editForm [name=title]').fill(fixture);
    await page.locator('#editForm [type=submit]').click();
    assert.equal((await snapshot()).tasks[0].title,fixture);
    assert.equal(await page.evaluate(()=>state.tasks[0].title),fixture);
    await page.locator("#modalback").waitFor({state:"hidden",timeout:5000});
    await fs.mkdir(path.join(root,'TrainingInbox'),{recursive:true});
    const request=path.join(root,'TrainingInbox',id+'.json');
    await fs.writeFile(request+'.tmp',JSON.stringify({id,dataset,kind:'Classification',run:{name:'Smoke run',metrics:{test:{accuracy:0.75}},history:{accuracy:[0.4,0.75]}}}));
    await fs.rename(request+'.tmp',request);
    try { await page.waitForFunction(name=>state.training.some(d=>d.title===name&&d.runs.length===1),dataset,{timeout:30000,polling:200}); } catch(e) { console.error("Main diagnostics:",await app.evaluate(()=>globalThis.lifeosSmoke)); console.error("UI diagnostics:",await page.evaluate(()=>({view,drag:!!drag,groupDrag:!!groupDrag,linkDrag:!!linkDrag,modal:document.getElementById("modalback").classList.contains("open"),training:state.training,mode:thMode}))); console.error("Inbox:",await fs.readdir(path.join(root,"TrainingInbox"))); throw e; }
    assert.equal((await snapshot()).training[0].runs[0].id,id);
    await page.evaluate(()=>window.lifeOSNative.go('Training History'));
    page.once('dialog',d=>d.accept());
    await page.getByRole('button',{name:'Delete '+dataset}).click();
    await page.waitForFunction(()=>state.trainingTrash.length===1);
    assert.equal((await snapshot()).training.length,0);
    await page.getByText('Recently deleted (1)',{exact:true}).click();
    await page.getByRole('button',{name:'Restore',exact:true}).click();
    assert.equal((await snapshot()).training[0].runs[0].id,id);
    assert.equal((await snapshot()).trainingTrash.length,0);
    await app.close();app=null;
    page=await launch();
    assert.equal(await page.evaluate(()=>state.tasks[0].title),fixture,'Saved task not restored');
    assert.equal(await page.evaluate(()=>state.training[0].runs[0].id),id,'Saved run not restored');
    // The fixture survives a complete close/reopen and never touches a real workspace.
    await app.close();app=null;
    console.log('PASS: blank start, native task persistence, training import, delete/restore, complete relaunch');
  }finally{
    if(app)await app.close().catch(()=>{});
    await fs.rm(root,{recursive:true,force:true});
  }
})().catch(e=>{console.error(e);process.exitCode=1;});
