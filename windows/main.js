const { app, BrowserWindow, Menu, Tray, Notification, dialog, ipcMain, nativeImage } = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const testRoot=process.argv.includes('--lifeos-smoke-test')&&process.env.LIFEOS_TEST_DATA_DIR;
const root = testRoot&&path.isAbsolute(testRoot)?testRoot:path.join(app.getPath('appData'), 'LifeOS');
app.setPath('userData', root);
const workspace = path.join(root, 'workspace.json');
const dot = path.join(root, 'Dot');
const resource = filename => path.join(__dirname, 'resources', filename);
let win, tray, quitting=false, pending=null, ready=false;
let trainingPending=null, trainingPolling=false;
if(testRoot) globalThis.lifeosSmoke = {};
const inbox=path.join(root,'TrainingInbox');
const blank=()=>({tasks:[],projects:[],notes:[],reminders:[],dates:[],training:[],trainingTrash:[],plan:{title:'Daily Life',nodes:[],edges:[],groups:[]},workspaces:[],history:[]});
let lastCheck=Date.now(), lastState=null;
const activeNotifications = new Set();
function atomic(file, data) {
  fs.mkdirSync(path.dirname(file), {recursive:true});
  const tmp=file+'.'+randomUUID()+'.tmp';
  try { fs.writeFileSync(tmp,data,{flag:'wx'}); fs.renameSync(tmp,file); }
  finally { try { fs.unlinkSync(tmp); } catch {} }
}
function read(file, fallback=null) { try { return JSON.parse(fs.readFileSync(file,'utf8')); } catch {return fallback;} }
function save(data) {
  if(typeof data!=='string') throw Error('Invalid workspace');
  const parsed=JSON.parse(data);
  if(!parsed || !parsed.plan || !Array.isArray(parsed.reminders)) throw Error('Invalid workspace');
  atomic(workspace,data); lastState=parsed; checkReminders();
}
function show() { if(win){ win.show(); win.focus(); } }
function ui(code) { if(ready && win && !win.isDestroyed()) return win.webContents.executeJavaScript(code).catch(e=>{ if(testRoot) globalThis.lifeosSmoke.rendererError=String(e); console.error("LifeOS renderer command:",e.message); return undefined; }); return Promise.resolve(); }
function notify(title,body) {
  if(!Notification.isSupported()) return false;
  const n=new Notification({title,body,silent:false});
  activeNotifications.add(n);
  n.on('click',show); n.on('close',()=>activeNotifications.delete(n)); n.on('failed',()=>activeNotifications.delete(n));
  n.show(); return true;
}
const notices=path.join(root,'reminder-delivery.json');
let delivered=read(notices,{});
function checkReminders() {
  const now=Date.now(); const valid={};
  for(const r of lastState?.reminders||[]) {
    if(r.done || !r.date || !r.time) continue;
    const time=new Date(r.date+'T'+r.time+':00').getTime();
    if(!Number.isFinite(time)) continue;
    const key=JSON.stringify([r.id,r.date,r.time,r.title]);
    if(delivered[key]) valid[key]=true;
    // Alert future reminders when they become due, and catch recent missed alerts.
    if(!valid[key] && time<=now && time>=Math.min(lastCheck, now-5*60*1000)) {
      if(notify('LifeOS reminder',String(r.title||'Reminder'))) valid[key]=true;
    }
  }
  if(JSON.stringify(valid)!==JSON.stringify(delivered)){try{atomic(notices,JSON.stringify(valid));delivered=valid;}catch{}}
  lastCheck=now;
}
function dotFile(folder,id) { return path.join(dot,folder,id+'.json'); }
function respond(id,result) {
  atomic(dotFile('responses',id),JSON.stringify(result));
  try{fs.unlinkSync(dotFile('processing',id));}catch{}
  if(pending?.id===id)pending=null;
}
async function pollDot() {
  if(!ready || trainingPending || !fs.existsSync(path.join(dot,'enabled')))return;
  if(pending){if(Date.now()-pending.since>55000){try{respond(pending.id,{ok:false,error:'Outcome uncertain. Inspect current records before retrying.'});}catch{}}return;}
  try{
    for(const folder of ['requests','processing','responses']) fs.mkdirSync(path.join(dot,folder),{recursive:true});
    for(const file of fs.readdirSync(path.join(dot,'requests')).sort()){
      if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.json$/i.test(file))continue;
      const id=file.slice(0,-5), source=dotFile('requests',id), target=dotFile('processing',id);
      if(fs.existsSync(target)||fs.existsSync(dotFile('responses',id)))continue;
      fs.renameSync(source,target);
      const req=fs.statSync(target).size<=100000?read(target):null;
      if(!req||req.id!==id||!Number.isFinite(req.expires)||req.expires<=Date.now()/1000||typeof req.command?.op!=='string'){
        respond(id,{ok:false,error:'Invalid or expired request.'});continue;
      }
      pending={id,since:Date.now()};
      const encoded=Buffer.from(JSON.stringify(req)).toString('base64');
      const result=await ui("window.lifeOSNative?.handleDotCommand(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('"+encoded+"'),c=>c.charCodeAt(0)))))");
      if(pending?.id!==id)return;
      if(result==='busy'){fs.renameSync(target,source);pending=null;}
      else if(result!=='accepted')respond(id,{ok:false,error:'LifeOS command interface unavailable.'});
      return;
    }
  }catch(e){console.error('Dot queue:',e.message);}
}
function rejectTraining(file) {
  const rejected=path.join(inbox,'Rejected');
  fs.mkdirSync(rejected,{recursive:true});
  let target=path.join(rejected,path.basename(file));
  if(fs.existsSync(target))target=path.join(rejected,randomUUID()+'.json');
  fs.renameSync(file,target);
}
async function pollTraining() {
  if(!ready || pending || trainingPolling)return;
  if(trainingPending){if(Date.now()-trainingPending.since>12000)trainingPending=null;else return;}
  trainingPolling=true;
  if(testRoot) globalThis.lifeosSmoke.lastPoll=Date.now();
  try{
    fs.mkdirSync(inbox,{recursive:true});
    for(const name of fs.readdirSync(inbox).sort()){
      if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.json$/i.test(name))continue;
      const file=path.join(inbox,name), id=name.slice(0,-5);
      const stat=fs.lstatSync(file);
      if(!stat.isFile()||stat.isSymbolicLink())continue;
      const payload=stat.size<=1000000?read(file):null;
      if(!payload||payload.id!==id){rejectTraining(file);continue;}
      trainingPending={id,file,since:Date.now()};
      const encoded=Buffer.from(JSON.stringify(payload)).toString('base64');
      const result=await ui("window.lifeOSNative?.importTrainingRun(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('"+encoded+"'),c=>c.charCodeAt(0)))))");
      if(testRoot) globalThis.lifeosSmoke.trainingResult=String(result);
      if(trainingPending?.id!==id)return; // IPC may already have committed it.
      if(result==='invalid'){rejectTraining(file);trainingPending=null;}
      else if(result!=='accepted')trainingPending=null; // busy/unavailable: retry later.
      return;
    }
  }catch(e){if(testRoot) globalThis.lifeosSmoke.queueError=String(e);console.error('Training queue:',e.message);trainingPending=null;}
  finally{trainingPolling=false;}
}
function trusted(e){return win && e.sender===win.webContents && e.senderFrame===win.webContents.mainFrame;}
ipcMain.on('lifeos:initial',e=>{ e.returnValue=trusted(e)?(lastState||blank()):null; });
ipcMain.on('lifeos:message',(e,m)=>{
  let result='Invalid request';
  if(!trusted(e)||!m||typeof m!=='object'){e.returnValue=result;return;}
  try{
    if(m.action==='save'){ save(m.data); result=true; }
    else if(m.action==='export'){
      if(typeof m.data!=='string')throw Error('Invalid export');
      JSON.parse(m.data);
      const file=dialog.showSaveDialogSync(win,{title:'Export LifeOS backup',defaultPath:'LifeOS-backup.json',filters:[{name:'JSON',extensions:['json']}]});
      if(file) atomic(file,m.data);result=true;
    }else if(m.action==='trainingResult' && trainingPending?.id===m.requestId){
      const parsed=JSON.parse(m.data);
      if(!parsed?.plan||!Array.isArray(parsed.training))throw Error('Invalid training workspace');
      // The request remains retryable until the workspace is persisted.
      save(m.data);fs.unlinkSync(trainingPending.file);trainingPending=null;result=true;
    }else if(m.action==='dotResult' && pending?.id===m.requestId){
      let response=JSON.parse(m.result);
      if(response.ok&&response.changed){try{save(m.data);}catch{response={ok:false,error:'Save failed. Inspect workspace and export before retrying.'};}}
      respond(m.requestId,response);result=true;
    }
  }catch(e2){result=e2.message;}
  e.returnValue=result;
});
function enableDot() {
  fs.mkdirSync(dot,{recursive:true});
  atomic(path.join(dot,'enabled'),'enabled');
  atomic(path.join(dot,'app-path.txt'),process.execPath);
  for(const f of ['dot-cli.js','DOT-GUIDE.md'])atomic(path.join(dot,f),fs.readFileSync(resource(f)));
  dialog.showMessageBox(win,{type:'info',message:'LifeOS Dot integration enabled',detail:'Connect this PC to your own Dot in ChatGPT Desktop. Guide: '+path.join(dot,'DOT-GUIDE.md')});
}
function test(){if(!notify('LifeOS','Test reminder — notifications are working.'))dialog.showMessageBox(win,{message:'Windows notifications are unavailable.'});}
function makeMenu(){
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    {label:'File',submenu:[{label:'Quick Add',accelerator:'Ctrl+N',click:()=>ui('window.lifeOSNative.quickAdd()')},{label:'Export Backup',accelerator:'Ctrl+E',click:()=>ui('window.lifeOSNative.backup()')},{label:'Restore Backup',accelerator:'Ctrl+I',click:()=>ui('window.lifeOSNative.restore()')},{label:'Quit LifeOS',role:'quit'}]},
    {label:'View',submenu:[{label:'Workspace',accelerator:'Ctrl+1',click:()=>ui("window.lifeOSNative.go('Today')")},{label:'Toggle Sidebar',accelerator:'Ctrl+\\',click:()=>ui('window.lifeOSNative.toggleSidebar()')},{label:'Search',accelerator:'Ctrl+K',click:()=>ui('window.lifeOSNative.showSearch()')}]},
    {label:'Reminders',submenu:[{label:'Test Notification',click:test},{label:'Start LifeOS at sign-in',type:'checkbox',checked:app.getLoginItemSettings().openAtLogin,click:item=>app.setLoginItemSettings({openAtLogin:item.checked})}]},
    {label:'Dot',submenu:[{label:'Enable local Dot integration',click:()=>{try{enableDot();}catch(e){dialog.showErrorBox('LifeOS',e.message);}}},{label:'Disable local Dot integration',click:()=>{try{fs.unlinkSync(path.join(dot,'enabled'));}catch{}}}]}
  ]));
}
if(!app.requestSingleInstanceLock()){app.quit();}
else {
  app.on('second-instance',show);
  app.on('before-quit',()=>{quitting=true;});
  app.whenReady().then(()=>{
    app.setAppUserModelId('com.lifeos.desktop');
    lastState=read(workspace)||blank();
    win=new BrowserWindow({width:1320,height:860,minWidth:780,minHeight:510,title:'LifeOS',icon:resource('Icon.png'),backgroundColor:'#eff5f2',webPreferences:{preload:path.join(__dirname,'preload.js'),contextIsolation:true,nodeIntegration:false,sandbox:true,backgroundThrottling:false}});
    win.webContents.setWindowOpenHandler(()=>({action:'deny'}));
    win.webContents.on('will-navigate',e=>e.preventDefault());
    win.webContents.session.setPermissionRequestHandler((_wc,_permission,cb)=>cb(false));
    win.webContents.session.webRequest.onBeforeRequest({urls:['http://*/*','https://*/*','ws://*/*','wss://*/*']},(_details,cb)=>cb({cancel:true}));
    win.webContents.on('did-finish-load',()=>{ready=true;});
    win.on('close',e=>{if(!quitting){e.preventDefault();win.hide();}});
    tray=new Tray(nativeImage.createFromPath(resource('Icon.png')));
    tray.setToolTip('LifeOS — reminders active');tray.on('double-click',show);
    tray.setContextMenu(Menu.buildFromTemplate([{label:'Open LifeOS',click:show},{label:'Test notification',click:test},{label:'Quit LifeOS',click:()=>app.quit()}]));
    makeMenu();win.loadFile(resource('LifeOS.html'));
    setInterval(checkReminders,1000);setInterval(pollDot,500);setInterval(pollTraining,1500);
    checkReminders();
  });
}
