const os = require('node:os');
const path = require('node:path');
const fs = require('node:fs');
const net = require('node:net');
const {fork,spawn} = require('node:child_process');
const {createInterface} = require('node:readline');
const {uploads} = require('./phone-files.cjs');
const {account} = require('./account.cjs');

const linux = process.platform === 'linux';
function addresses() {
  return Object.values(os.networkInterfaces()).flat().filter(x=>x.family==='IPv4' && !x.internal)
    .map(x=>x.address).filter(ip=>/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)/.test(ip));
}
function probe(port,address) {
  return new Promise(resolve=>{
    const socket=net.connect(port,address,()=>{socket.destroy();resolve(true);});
    socket.setTimeout(1500,()=>socket.destroy());
    socket.on('error',()=>resolve(false));
    socket.on('close',()=>resolve(false));
  });
}

function phoneHost({window,dialog,userData,terminals,folder}, runtime=require('electron'), options={}) {
  const {app,shell,clipboard,safeStorage,powerMonitor} = runtime;
  const auth=account(userData,safeStorage,shell,require(app.isPackaged ? './OmnixAccount.json' : '../../Sources/OmuxSessions/Resources/OmnixAccount.json'));
  const files=uploads(userData,(id,text)=>{if(!terminals.running(id))return false;terminals.write(id,text);return true;});
  let worker, network, login, address, link, paired, viewOnly, status='', grant, snapshots=[];
  let expiry;
  function unshare() {
    clearTimeout(expiry);
    grant=null;
    if(worker?.connected) worker.send({revoke:true});
  }
  const pending=new Map();

  function stop(message='') {
    unshare();
    const child=worker;
    worker=null;
    child?.kill();
    network?.stdin.end();
    network=null;
    for(const done of pending.values()) done(false);
    pending.clear();
    link=grant=login=address=null;
    paired=false;
    status=message;
    snapshots=[];
    files.stop();
  }
  function route(port) {
    if(options.route) return options.route(port);
    if(!network) return true;
    return new Promise(resolve=>{
      const timer=setTimeout(()=>{pending.delete(port);resolve(false);},6000);
      pending.set(port,ok=>{clearTimeout(timer);pending.delete(port);resolve(ok);});
      network.stdin.write('+'+port+'\n');
    });
  }
  function request(connection,req) {
    if(!auth.authorized()) return {error:'Sign in to Omnix on the desktop.'};
    const sessions=snapshots.filter(s=>terminals.running(s.id));
    if(req.operation==='list') return {
      sessions:sessions.map(({lines,scrollback,profile,...info})=>info),
      previewPorts:grant && grant.until>Date.now()?[grant.port]:[]
    };
    if(req.operation==='previewOpen' && grant && grant.until>Date.now() && req.previewPort===grant.port)
      return {forward:grant};
    const current=sessions.find(s=>s.id===req.sessionID);
    if(!current) return {error:'Terminal unavailable'};
    if(req.operation==='screen') return {screen:{lines:current.lines,scrollback:current.scrollback}};
    if(viewOnly) return {error:'View only'};
    if(['input','pasteReceived','attachmentStart'].includes(req.operation)) {
      const detail=require('./mobile-review.cjs').reviewText(req,current);
      if(!detail || !window.isFocused() || dialog.showMessageBoxSync(window,{
        type:'warning',message:'Allow this phone action once?',detail:detail+
          '\nCheck the active prompt and any pending input before allowing. This can run code as you.',
        buttons:['Deny','Allow once'],defaultId:0,cancelId:0
      })!==1 || !paired || viewOnly || !auth.authorized() || !terminals.running(current.id)) return {error:'Desktop approval required.'};
    }
    if(req.operation==='pasteReceived'){
      const item=files.list().find(x=>x.file===req.uploadedPath);
      const text=item && fs.existsSync(item.file) && require('./phone-files.cjs').quote(item.file,current.profile);
      if(!text)return {error:'File unavailable for this shell.'};
      terminals.write(current.id,text);
      return {accepted:true};
    }
    if(req.operation==='input' && typeof req.bytes==='string') {
      const bytes=Buffer.from(req.bytes,'base64');
      if(bytes.length && bytes.length<=65536) {terminals.write(current.id,bytes.toString());return {accepted:true};}
    }
    if(req.operation?.startsWith('attachment')) return files.receive(connection,req,current);
    return {error:'Unsupported operation'};
  }
  function listen(ip) {
    const node=options.node || (app.isPackaged?path.join(process.resourcesPath,linux?'omux-node':'omux-node.exe'):
      path.resolve(__dirname,linux?'../node_modules/node-linux-x64/bin/node':'../node_modules/node-win-x64/bin/node.exe'));
    if(!fs.existsSync(node)) throw Error('Install the desktop Node helper first.');
    const child=worker=fork(path.join(__dirname,'phone-transport.cjs'),[network?'127.0.0.1':ip],{
      execPath:node,execArgv:[],windowsHide:true,env:{SystemRoot:process.env.SystemRoot}
    });
    const ended=()=>{if(worker===child)stop('Mobile access stopped.');};
    child.on('error',ended);child.on('exit',ended);
    child.on('message',async msg=>{
      if(worker!==child)return;
      try {
        if(msg.expired)return stop('Pairing expired or declined.');
        if(msg.closed)return files.discard(msg.closed);
        if(msg.paired){paired=true;link=null;status=viewOnly?'Connected · View only':'Connected · Full control';return;}
        if(msg.key){
          if(!await route(msg.port))return ended();
          if(worker!==child)return;
          link='omux-remote://pair?v=3&host='+ip+'&port='+msg.port+'#'+msg.key;
          status='Scan within two minutes.';
          return;
        }
        let response;
        if(msg.type==='approve'){
          link=null;
          const choice=await dialog.showMessageBox(window,{type:'warning',message:'Does your phone show '+msg.code+'?',
            detail:viewOnly?'This device can read all open terminals.':'This phone can see all terminals, run commands and write files as you. Only approve your own device.',
            buttons:['Decline','Approve'],defaultId:0,cancelId:0});
          response={ok:choice.response===1,viewOnly};
        } else if(msg.type==='route') response={ok:await route(msg.port)};
        else if(msg.type==='request' && paired) response=request(msg.connection,msg.request);
        if(worker===child)child.send({id:msg.id,response:response||{error:'Access denied'}});
      }catch{ended();}
    });
  }
  function embedded() {
    const exe=app.isPackaged?path.join(process.resourcesPath,linux?'omux-network':'omux-network.exe'):path.join(__dirname,linux?'omux-network':'omux-network.exe');
    if(!fs.existsSync(exe))throw Error('Build the desktop networking helper first.');
    const child=network=spawn(exe,[],{windowsHide:true,stdio:['pipe','pipe','ignore']});
    const ended=()=>{if(network===child)stop('Private network disconnected.');};
    child.on('exit',ended);child.on('error',ended);child.stdin.on('error',ended);
    createInterface({input:child.stdout}).on('line',line=>{
      if(child!==network)return;
      const [kind,value]=line.split(' ');
      try {
        if(kind==='login' && /^https:\/\/login\.tailscale\.com\//.test(value)){login=value;status='Sign in to Tailscale.';}
        if(kind==='approval')status='Awaiting network approval.';
        if(kind==='address' && net.isIPv4(value)){address=value;login=null;listen(value);}
        if(kind==='ready'||kind==='error')pending.get(Number(value))?.(kind==='ready');
      }catch{ended();}
    });
  }
  function lock(){stop('Access stopped when the screen locked.');}
  powerMonitor.on('lock-screen',lock);
  return {
    callback:auth.callback,finish:auth.finish,
    stop(){powerMonitor.off('lock-screen',lock);auth.stop();stop();},
    reset:()=>stop(),
    async action(op,arg) {
      switch(op) {
        case 'state': return {account:auth.state(),addresses:addresses(),active:!!worker||!!network,
          status,link,paired,viewOnly,login:!!login,preview:grant?.until>Date.now()?grant.port:null,
          files:arg ? files.list() : [],streaming:!!worker};
        case 'frames':
          if(worker && Array.isArray(arg))snapshots=arg.map(s=>({...s,directory:folder(s.id),workspacePath:folder(s.id),
            supportsAttachments:!viewOnly,supportsWorkspaceUploads:!viewOnly,uploadLimitBytes:67108864}));
          break;
        case 'start':
          if(!auth.authorized())throw Error('Sign in to Omnix from Account before pairing.');
          if(worker||network)throw Error('Stop the current session first.');
          viewOnly=arg.mode!=='control';status='Connecting…';
          if(arg.address==='embedded')embedded();
          else if(addresses().includes(arg.address) || (options.loopback && arg.address==='127.0.0.1'))listen(arg.address);
          else throw Error('Select a private network.');
          break;
        case 'stop':stop();break;
        case 'emailCode':return auth.email(arg);
        case 'emailVerify':if(arg?.code)return auth.email(arg.email,arg.code);break;
        case 'register':return shell.openExternal('https://www.omni-x.co.in/register');
        case 'networkLogin':if(login)return shell.openExternal(login);break;
        case 'logout':stop();return auth.logout();
        case 'clear':files.clear();break;
        case 'open': return files.preview(arg);
        case 'rename': return files.rename(arg.file,arg.name);
        case 'delete': {
          const entry=files.checked(arg);
          const {response}=await dialog.showMessageBox(window,{type:'warning',buttons:['Cancel','Delete'],
            cancelId:0,defaultId:0,message:linux?'Move this file to Trash?':'Move this file to the Recycle Bin?',detail:arg});
          if(response!==1) return false;
          if(files.checked(arg)!==entry) throw Error('Receipt changed. Try again.');
          await files.remove(arg,file=>shell.trashItem(file));
          return true;
        }
        case 'copy':
        case 'reveal':{
          const entry=files.list().find(item=>item.file===arg);
          if(entry && op==='copy')clipboard.writeText(entry.file);
          if(entry && op==='reveal')shell.showItemInFolder(entry.file);
          break;
        }
        case 'share':{
          if(!paired||viewOnly||!Number.isInteger(arg)||arg<1024||arg>65535)throw Error('Choose a port between 1024 and 65535.');
          const current=worker;
          const host=await probe(arg,'127.0.0.1')?'127.0.0.1':await probe(arg,'::1')?'::1':null;
          if(!host||worker!==current)throw Error('Start the local server first.');
          unshare();
          grant={port:arg,address:host,until:Date.now()+900000};
          expiry=setTimeout(unshare,900000);
          break;
        }
        case 'unshare':unshare();break;
        default:throw Error('Unknown mobile action.');
      }
    }
  };
}
module.exports={phoneHost};
