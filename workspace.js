const el=id=>document.getElementById(id),tabs=new Map(),expanded=new Set([''])
let active,root='',generation=0,queue=Promise.resolve()
function report(e){el('error').hidden=false;el('error').textContent=String(e)+'　×'}
el('error').onclick=()=>el('error').hidden=true
window.onunhandledrejection=e=>report(e.reason)
function serial(fn){queue=queue.then(fn).catch(report);return queue}
function button(text,css,handler){
 const b=document.createElement('button')
 b.className=css;b.textContent=text;b.onclick=handler
 return b
}
function drawTabs(){
 el('tabs').replaceChildren()
 for(const d of tabs.values()){
  const tab=document.createElement('div')
  tab.className='tab'+(d===active?' active':'')
  const label=d.file.split('/').pop()||(d.suggested?d.suggested+' · '+d.id:'名称未設定 '+d.id)
  tab.title=d.file||label
  tab.append(button((d.dirty?'●  ':'')+label,'label',()=>select(d)),button('×','close',()=>closeDoc(d)))
  el('tabs').append(tab)
  if(d===active)tab.scrollIntoView({block:'nearest',inline:'nearest'})
 }
 el('path').textContent=active?.file||''
 document.title=(active?.file.split('/').pop()||'名称未設定')+' — TSEditor'
 for(const b of el('tree').querySelectorAll('[data-file]'))b.classList.toggle('selected',b.dataset.file===active?.file)
}
function tell(d,data){d?.frame.contentWindow?.postMessage(data,'*')}
function select(d){
 active=d
 for(const t of tabs.values())t.frame.hidden=t!==d
 drawTabs()
 tell(d,{focus:true})
}
async function create(action,relative){
 const m=await host.document(action,relative)
 if(!m)return
 if(tabs.has(m.id))return select(tabs.get(m.id))
 const frame=document.createElement('iframe')
 const d={...m,frame}
 tabs.set(m.id,d)
 frame.src='index.html'
 frame.title='編集画面'
 el('frames').append(frame)
 select(d)
}
function openDoc(action,path){return serial(()=>create(action,path))}
function closeDoc(d){
 if(!d)return
 return serial(async()=>{
  if(!await host.closeTab(d.id))return
  const index=[...tabs.keys()].indexOf(d.id)
  tabs.delete(d.id);d.frame.remove()
  if(!tabs.size){active=null;return create('new')}
  select(active===d?[...tabs.values()][Math.min(index,tabs.size-1)]:active)
 })
}
host.on('meta',m=>{
 const d=tabs.get(m.id)
 if(!d)return
 const renamed=m.file!==d.file
 Object.assign(d,m);drawTabs()
 if(renamed&&root)refresh()
})
host.on('event',m=>tell(tabs.get(m.id),m))
window.onmessage=async e=>{
 const d=[...tabs.values()].find(t=>t.frame.contentWindow===e.source)
 if(!d)return
 const {method,args=[],request}=e.data
 if(method==='document')return args[0]==='new'?chooseTemplate():openDoc(args[0])
 if(method==='close')return closeDoc(d)
 if(!['ready','draft','input','save','build','run'].includes(method))return
 try{
 const value=await host[method](d.id,...args)
 if(request)tell(d,{request,value})
 }catch(err){tell(d,{request,error:err.message})}
}
function filter(){
 const q=el('filter').value.toLowerCase()
 for(const b of el('tree').querySelectorAll('[data-file]'))b.hidden=!b.textContent.toLowerCase().includes(q)
}
async function refresh(){
 if(!root)return
 const token=++generation,frag=document.createDocumentFragment()
 async function walk(rel,depth){
 const entries=await host.list(rel)
 for(const item of entries){
  const key=rel?rel+'/'+item.name:item.name
  const open=expanded.has(key)
  const b=button(item.name,'entry'+(item.dir?' dir':''),()=>{
   if(!item.dir)return openDoc('tree',key)
   if(open)expanded.delete(key);else expanded.add(key)
   refresh()
  })
  const icon=document.createElement('span');icon.className='icon'
  icon.textContent=item.dir?(open?'▾':'▸'):item.name.split('.').pop().toUpperCase().slice(0,4)
  b.prepend(icon);b.style.paddingLeft=14+depth*15+'px';b.title=key
  if(!item.dir)b.dataset.file=(root==='/'?'':root)+'/'+key
  frag.append(b)
  if(item.dir&&open)await walk(key,depth+1)
 }
 }
 await walk('',0)
 if(token!==generation)return
 if(!frag.childNodes.length){const note=document.createElement('div');note.className='hint';note.textContent='表示できるファイルはありません';frag.append(note)}
 el('tree').replaceChildren(frag);filter();drawTabs()
}
el('folder').onclick=()=>serial(async()=>{
 const path=await host.folder()
 if(!path)return
 root=path;expanded.clear();el('sidebar').hidden=false
 el('root').textContent=root.split('/').pop()||'/';el('root').title=root
 el('filter').disabled=false;el('filter').value=''
 el('tree').replaceChildren()
 await refresh()
})
el('filter').oninput=filter
el('refresh').onclick=refresh
el('toggle').onclick=()=>{el('sidebar').hidden=!el('sidebar').hidden;tell(active,{focus:true})}
el('open').onclick=()=>openDoc('open')
const picker=el('picker')
function chooseTemplate(){
 if(picker.open)return
 picker.returnValue=''
 picker.showModal()
}
picker.onclose=()=>{
 const choice=picker.returnValue
 if(choice&&choice!=='cancel')openDoc('template',choice)
 else tell(active,{focus:true})
}
el('new').onclick=chooseTemplate
el('save').onclick=()=>tell(active,{save:true})
host.on('shortcut',k=>picker.open||prefs.open?undefined:k==='w'?closeDoc(active):el(({',':'settings',o:'open',n:'new',b:'toggle',folder:'folder'})[k]).click())
openDoc('new')

const prefs=el('preferences'),editor=el('preamble'),warning=el('warning')
const choices=[...el('choices').querySelectorAll('button')]
let settings,selected='japanese'
function switchType(key){
 selected=key
 for(const button of choices)button.setAttribute('aria-pressed',String(button.dataset.key===key))
 editor.value=settings.current[key]
 warning.textContent=''
}
for(const button of choices)button.onclick=()=>switchType(button.dataset.key)
el('settings').onclick=async()=>{
 settings=await host.preambles()
 switchType(selected)
 prefs.showModal()
 editor.focus()
}
editor.oninput=()=>{settings.current[selected]=editor.value;warning.textContent=''}
el('restore').onclick=()=>{
 settings.current[selected]=settings.defaults[selected]
 switchType(selected)
 editor.focus()
}
el('cancelSettings').onclick=()=>prefs.close()
prefs.onclose=()=>tell(active,{focus:true})
prefs.onkeydown=e=>{
 if(e.metaKey&&e.key==='s'&&!e.isComposing){e.preventDefault();el('apply').click()}
}
el('apply').onclick=async()=>{
 for(const button of choices){
  const key=button.dataset.key
  const value=settings.current[key]
  if(!/^\s*\\documentclass\b/m.test(value)||/^\s*\\(?:begin|end)\s*\{document\}/m.test(value)){
   switchType(key)
   warning.textContent='\\documentclass を含め、\\begin{document} の直前までを入力してください。'
   editor.focus()
   return
  }
 }
 el('apply').disabled=true
 try{await host.preambles(settings.current);prefs.close()}
 catch(e){warning.textContent=e.message}
 finally{el('apply').disabled=false}
}
