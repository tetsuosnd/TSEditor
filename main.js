const {app,BrowserWindow,dialog,ipcMain,shell}=require('electron')
const path=require('node:path'),fs=require('node:fs/promises'),{spawn}=require('node:child_process')
const home=require('node:os').homedir()
// Finder does not inherit the user's interactive shell environment.
process.env.PATH=[path.join(home,'bin'),path.join(home,'.juliaup/bin'),'/opt/homebrew/bin','/usr/local/bin','/Library/TeX/texbin',process.env.PATH].join(':')
let win,root='',serial=0,closing=false
const docs=new Map()
const send=(name,data)=>{if(win&&!win.isDestroyed())win.webContents.send(name,data)}
const templates=require('./templates')
const preambles=require('./preambles')
ipcMain.handle('preambles',(_,values)=>preambles.settings(app.getPath('userData'),values))
const formats=['tex','jl','txt','bib','sty','cls','md','toml','json','csv','log','py','js','html','css','yaml','yml','lua','sh']
const filters=[{name:'テキスト',extensions:formats}]
async function inside(relative){
 if(!root||typeof relative!=='string')throw Error('フォルダを選択してください')
 const f=await fs.realpath(path.resolve(root,relative))
 if(f!==root&&!f.startsWith(root===path.sep?root:root+path.sep))throw Error('フォルダの範囲外です')
 return f
}
ipcMain.handle('folder',async()=>{
 const r=await dialog.showOpenDialog(win,{properties:['openDirectory']})
 if(r.canceled)return
 root=await fs.realpath(r.filePaths[0])
 return root
})
ipcMain.handle('list',async(_,relative)=>{
 const entries=await fs.readdir(await inside(relative),{withFileTypes:true})
 return entries.filter(e=>!e.name.startsWith('.')&&(e.isDirectory()||e.isFile()&&formats.includes(path.extname(e.name).slice(1).toLowerCase())))
 .map(e=>({name:e.name,dir:e.isDirectory()}))
 .sort((a,b)=>Number(b.dir)-Number(a.dir)||a.name.localeCompare(b.name,'ja',{numeric:true}))
})
function meta(d){return {id:d.id,file:d.file,dirty:d.dirty,suggested:d.suggested}}
function dirty(d,value){
 if(d.dirty!==value){d.dirty=value;send('meta',meta(d))}
}
function update(d,type,data){if(docs.has(d.id))send('event',{id:d.id,type,data})}
function input(p,d){if(p?.stdin.writable)p.stdin.write(JSON.stringify(d)+'\n')}
function listen(p,d,fn){
 p.stdin.on('error',()=>{})
 p.on('error',e=>update(d,'errorMsg',e.message))
 require('node:readline').createInterface({input:p.stdout}).on('line',line=>{
 try{fn(JSON.parse(line))}catch(e){update(d,'errorMsg',e.message)}
 })
}
async function open(action,relative){
 let file='',raw=''
 let suggested=''
 if(action==='template'){
  if(!Object.hasOwn(templates,relative))throw Error('テンプレートが見つかりません')
  const t=templates[relative]
  suggested=t.name
  raw=await preambles.create(app.getPath('userData'),relative)
 }else if(action!=='new'){
  if(action==='tree')file=await inside(relative)
  else{
   const r=await dialog.showOpenDialog(win,{properties:['openFile'],filters,defaultPath:root||undefined})
   if(r.canceled)return
   file=await fs.realpath(r.filePaths[0])
  }
  const existing=[...docs.values()].find(d=>d.file===file)
  if(existing)return meta(existing)
  if(!formats.includes(path.extname(file).slice(1).toLowerCase())||!(await fs.stat(file)).isFile())throw Error('対象外の形式です')
  raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(await fs.readFile(file))
  if(raw.includes('\0'))throw Error('バイナリファイルです')
 }
 const d={id:++serial,file,suggested,snapshot:file?raw:'',initial:raw,end:raw.includes('\r\n')?'\r\n':'\n',bom:raw.startsWith('\ufeff')?'\ufeff':'',dirty:!file&&!!raw}
 docs.set(d.id,d)
 return meta(d)
}
ipcMain.handle('document',(_,action,relative)=>open(action,relative))
ipcMain.on('ready',(_,id)=>{
 const d=docs.get(id)
 if(!d||d.vim)return
 const lines=d.initial.slice(d.bom.length).replaceAll('\r\n','\n').split('\n')
 delete d.initial
 update(d,'opened',{id,name:path.basename(d.file),suggested:d.suggested,lines})
 const p=d.vim=spawn('nvim',['--headless','-u','NONE','-i','NONE','-n','-S',path.join(__dirname,'bridge.lua')],{stdio:['pipe','pipe','ignore']})
 listen(p,d,s=>{
  if(!d.native)dirty(d,d.bom+s.lines.join(d.end)!==d.snapshot)
  update(d,'state',s)
 })
 input(p,{lines})
})
ipcMain.on('draft',(_,id,changed)=>{const d=docs.get(id);if(d){d.native=true;dirty(d,changed)}})
ipcMain.on('input',(_,id,data)=>{
 const d=docs.get(id)
 if(!d)return
 if(data.draft)d.native=false
 input(d.vim,data)
})
ipcMain.handle('save',async(_,id,lines,as)=>{
 const d=docs.get(id)
 if(!d||d.writing)return
 d.writing=true
 try{
 let dest=d.file
 if(!dest||as){
 const r=await dialog.showSaveDialog(win,{defaultPath:dest||path.join(root||home,d.suggested||'untitled.txt'),filters:d.suggested&&!dest?[{name:d.suggested,extensions:[path.extname(d.suggested).slice(1)]}]:filters})
 if(r.canceled)return
 dest=r.filePath
 try{dest=await fs.realpath(dest)}catch(e){if(e.code!=='ENOENT')throw e}
 if([...docs.values()].some(other=>other!==d&&other.file===dest))throw Error('別タブで開いています')
 }
 if(dest===d.file&&(await fs.readFile(dest,'utf8'))!==d.snapshot)throw Error('外部で変更されています。別名で保存してください。')
 const raw=d.bom+lines.join(d.end)
 await fs.writeFile(dest,raw,'utf8')
 if(d.file!==dest){d.lab?.kill();d.lab=null}
 d.file=dest;d.suggested='';d.snapshot=raw;d.dirty=false
 send('meta',meta(d))
 if(!d.native)input(d.vim,{})
 return path.basename(dest)
 }finally{d.writing=false}
})
ipcMain.handle('build',async(_,id)=>{
 const file=docs.get(id)?.file
 if(file&&/\.tex$/i.test(file))return require('./tex')(file)
})
function dispose(d){
 docs.delete(d.id)
 d.vim?.kill('SIGKILL');d.lab?.kill()
}
async function discard(list){
 if(list.some(d=>d.writing))return false
 const names=list.filter(d=>d.dirty).map(d=>d.file||d.suggested||'名称未設定 '+d.id)
 return !names.length||(await dialog.showMessageBox(win,{message:'未保存の変更を破棄しますか？',detail:names.join('\n'),buttons:['キャンセル','破棄'],cancelId:0})).response===1
}
ipcMain.handle('closeTab',async(_,id)=>{
 const d=docs.get(id)
 if(!d||!await discard([d]))return false
 dispose(d)
 return true
})
ipcMain.on('run',(_,id,code)=>{
 const doc=docs.get(id)
 if(!doc)return
 const file=doc.file
 if(!/\.jl$/i.test(file))return
 if(!doc.lab){
 const p=doc.lab=spawn(process.env.TSE_PYTHON||path.join(home,'.venvs/jupyter/bin/python'),[path.join(__dirname,'lab.py'),path.basename(file)],{cwd:path.dirname(file)})
 let err=''
 p.stderr.on('data',b=>{err=(err+b).slice(-1000)})
 p.on('close',()=>{if(p===doc.lab){doc.lab=null;update(doc,'output',{done:true,text:'\nJupyterLab 終了\n'+err.replace(/token=\w+/g,'')})}})
 listen(p,doc,d=>{
 if(p!==doc.lab)return
 if(d.url&&/^http:\/\/127\.0\.0\.1:\d+\/lab\?token=\w+$/.test(d.url))shell.openExternal(d.url)
 update(doc,'output',{text:d.text,image:d.image,done:d.done||!!d.url})
 })
 if(!code)return
 }
 input(doc.lab,code)
})
app.whenReady().then(()=>{
 win=new BrowserWindow({width:1280,height:820,minWidth:780,minHeight:490,title:'TSEditor',webPreferences:{preload:path.join(__dirname,'preload.js'),sandbox:true,contextIsolation:true,nodeIntegration:false}})
 win.webContents.on('will-navigate',e=>e.preventDefault())
 win.webContents.setWindowOpenHandler(()=>({action:'deny'}))
 win.webContents.on('before-input-event',(e,k)=>{
  if(k.type!=='keyDown'||!k.meta||k.isComposing)return
  const key=k.key.toLowerCase()
  if(['w','b','n','o',','].includes(key)){e.preventDefault();send('shortcut',k.shift&&key==='o'?'folder':key)}
 })
 win.on('close',async e=>{
 if(closing)return
 e.preventDefault()
 if(await discard([...docs.values()])){closing=true;for(const d of docs.values())dispose(d);win.destroy();app.quit()}
 })
 win.loadFile('workspace.html')
})
