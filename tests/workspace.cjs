const fs=require('node:fs'),assert=require('node:assert/strict'),events={},path=require('node:path')
const root=fs.mkdtempSync(require('node:os').tmpdir()+'/tse-test-')
fs.mkdirSync(root+'/資料')
fs.writeFileSync(root+'/資料/原稿.txt','\ufeff原稿\r\nabc')
fs.writeFileSync(root+'/test.jl','1+1')
fs.writeFileSync(root+'/ignore.png','ignored')
const states=new Map(),metas=new Map()
let allow=false
const fake={app:{getPath:()=>root,whenReady:()=>Promise.resolve(),quit:()=>{}},BrowserWindow:class{
 webContents={on(){},setWindowOpenHandler(){},send(n,v){if(v.type==='state')states.set(v.id,v.data);if(n==='meta')metas.set(v.id,v)}}
 on(n,f){events[n]=f}loadFile(){}isDestroyed(){return false}destroy(){}
},dialog:{showOpenDialog:async()=>({filePaths:[root]}),showMessageBox:async()=>({response:Number(allow)})},ipcMain:{on(n,f){events[n]=f},handle(n,f){events[n]=f}}}
const Module=require('node:module'),load=Module._load
Module._load=function(n,...v){return n==='electron'?fake:load.call(this,n,...v)}
require('../main')
const wait=()=>new Promise(r=>setTimeout(r,160))
;(async()=>{
await wait()
assert.equal(await events.folder({}),fs.realpathSync(root))
assert.deepEqual((await events.list({},'')).map(e=>e.name),['資料','test.jl'])
await assert.rejects(events.list({},'..'),/範囲外/)
const open=f=>events.document({},'tree',f)
const a=await open('資料/原稿.txt'),b=await open('test.jl')
assert.equal((await open('資料/原稿.txt')).id,a.id)
events.ready({},a.id);events.ready({},b.id)
await wait()
assert.deepEqual(states.get(a.id).lines,['原稿','abc'])
events.input({},a.id,{key:'A日本語<Esc>'})
events.input({},b.id,{key:'A+2<Esc>'})
await wait()
assert.equal(states.get(a.id).lines[0],'原稿日本語')
assert.equal(states.get(b.id).lines[0],'1+1+2')
assert.equal(await events.closeTab({},b.id),false)
await events.save({},a.id,states.get(a.id).lines,false)
assert.equal(fs.readFileSync(root+'/資料/原稿.txt','utf8'),'\ufeff原稿日本語\r\nabc')
assert.equal(fs.readFileSync(root+'/test.jl','utf8'),'1+1')
assert(metas.get(b.id).dirty)
fs.appendFileSync(root+'/資料/原稿.txt','X')
await assert.rejects(events.save({},a.id,states.get(a.id).lines,false),/外部/)
events.draft({},a.id,true)
assert.equal(await events.closeTab({},a.id),false)
allow=true
assert(await events.closeTab({},a.id))
await assert.rejects(events.document({},'template','unknown'),/テンプレート/)
for(const [key,t] of Object.entries(require('../templates'))){
 const m=await events.document({},'template',key)
 assert.equal(m.suggested,t.name)
 assert.equal(m.dirty,!!t.text)
 events.ready({},m.id)
 await wait()
 assert.equal(states.get(m.id).lines.join('\n'),t.text)
 const file=path.join(root,key+'-'+t.name)
 fake.dialog.showSaveDialog=async(_,opt)=>{
  assert.equal(path.basename(opt.defaultPath),t.name)
  assert.equal(opt.filters[0].extensions[0],path.extname(t.name).slice(1))
  return {filePath:file}
 }
 await events.save({},m.id,states.get(m.id).lines,false)
 assert.equal(fs.readFileSync(file,'utf8'),t.text)
 assert.equal(metas.get(m.id).dirty,false)
 await events.closeTab({},m.id)
}
const {current,defaults}=await events.preambles({})
const custom=current.japanese+'\n\\usepackage{bm}\n\\newcommand{\\vect}[1]{\\bm{#1}}'
await events.preambles({},{...current,japanese:custom})
assert.equal((await events.preambles({})).current.japanese,custom)
await assert.rejects(events.preambles({},{...current,japanese:custom+'\n\\begin{document}'}))
await assert.rejects(events.preambles({},{...current,beamer:''}))
const original=fs.readFileSync(root+'/japanese-main.tex','utf8')
for(const key of ['japanese','english','beamer']){
 const m=await events.document({},'template',key)
 events.ready({},m.id)
 await wait()
 const text=states.get(m.id).lines.join('\n')
 assert.equal(text,key==='japanese'?original.replace(defaults.japanese,custom):require('../templates')[key].text)
 await events.closeTab({},m.id)
}
assert.equal(fs.readFileSync(root+'/japanese-main.tex','utf8'),original)
await events.preambles({},defaults)
assert.deepEqual((await events.preambles({})).current,defaults)
console.log('workspace, templates and preambles PASS')
})().finally(async()=>{allow=true;await events.close({preventDefault(){}});fs.rmSync(root,{recursive:true})})
