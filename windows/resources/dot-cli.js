// Local, opt-in LifeOS command queue. Run with Node.js 18+ on the connected PC.
const fs=require('node:fs'), path=require('node:path');
const {randomUUID}=require('node:crypto');
const {spawn}=require('node:child_process');
const root=path.join(process.env.APPDATA||path.join(require('node:os').homedir(),'AppData','Roaming'),'LifeOS','Dot');
const file=(folder,id)=>path.join(root,folder,id+'.json');
const emit=(o)=>{console.log(JSON.stringify(o,null,2));process.exitCode=o.ok?0:1;};
const response=(id)=>JSON.parse(fs.readFileSync(file('responses',id),'utf8'));
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function main(){
 const [arg,key]=process.argv.slice(2);
 if(arg==='--status'){
  if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(key||''))throw Error('Invalid request ID');
  if(fs.existsSync(file('responses',key)))return emit(response(key));
  return emit({ok:false,request_id:key,status:fs.existsSync(file('processing',key))?'processing':fs.existsSync(file('requests',key))?'queued':'unknown',error:'No confirmed response. Inspect current records before retrying.'});
 }
 if(!fs.existsSync(path.join(root,'enabled')))throw Error('Enable Dot in the LifeOS Dot menu first.');
 if(!arg)throw Error('Pass one JSON command or - to read JSON from stdin.');
 const raw=arg==='-'?fs.readFileSync(0,'utf8'):arg;
 if(Buffer.byteLength(raw)>90000)throw Error('Command too large.');
 const command=JSON.parse(raw);
 if(!command||typeof command.op!=='string')throw Error('Expected JSON object with op.');
 for(const dir of ['requests','processing','responses'])fs.mkdirSync(path.join(root,dir),{recursive:true});
 const id=randomUUID(), target=file('requests',id), tmp=target+'.tmp';
 fs.writeFileSync(tmp,JSON.stringify({id,expires:Date.now()/1000+60,command}),{flag:'wx'});
 fs.renameSync(tmp,target);
 try{
  const app=fs.readFileSync(path.join(root,'app-path.txt'),'utf8').trim();
  const child=spawn(app,[],{detached:true,stdio:'ignore',windowsHide:true});child.on('error',()=>{});child.unref();
 }catch{}
 const until=Date.now()+60000;
 while(Date.now()<until){if(fs.existsSync(file('responses',id)))return emit(response(id));await wait(250);}
 try{fs.unlinkSync(target);}catch{}
 emit({ok:false,request_id:id,error:'No confirmation. Check --status and inspect current records before retrying.'});
}
main().catch(e=>emit({ok:false,error:e.message}));
