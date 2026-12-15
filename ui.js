const $=id=>document.getElementById(id),keys=$('keys'),cmd=$('cmd'),out=$('result'),ed=$('editor')
let unsaved=false,state,filename='',saved='',id,kind='',ime=false,pending=false
const showStatus=s=>$('status').textContent=s
function error(e){showStatus(String(e));if(kind){out.textContent=String(e);$('flag').textContent='エラー'}}
window.onunhandledrejection=e=>error(e.reason)
api.on('errorMsg',error)
function title(){
 $('name').textContent=(state.lines.join('\n')===saved?'':'● ')+(filename||'名称未設定')
}
function configure(f){
 filename=f
 kind=/\.tex$/i.test(f)?'tex':/\.jl$/i.test(f)?'jl':''
 $('lang').textContent=kind==='tex'?'LaTeX  /  LuaLaTeX':kind?'Julia  /  IJulia':'Plain Text'
 document.querySelector('aside').hidden=$('go').hidden=!kind
 $('lab').hidden=kind!=='jl'
 $('panel').textContent=kind==='tex'?'PDF プレビュー':'実行結果'
 $('go').textContent=kind==='tex'?'保存して組版  ⌘↵':'▶ 実行  ⇧↵'
 out.textContent=kind==='jl'?'選択範囲または # %% セルを実行します。\n⌘↵ でファイル全体を実行。':''
 $('flag').textContent=''
 title()
}
api.on('opened',d=>{
 sequence=received=0;id=d.id;state=d;unsaved=!d.name;saved=unsaved?'':d.lines.join('\n');configure(d.name||d.suggested||'')
 editing=false;ime=false;draft.hidden=true;ed.hidden=false
 state.cursor=[0,''];state.mode='n'
 showStatus('')
 if(!d.name)beginDraft(state)
 else keys.focus()
 if(kind==='tex'&&unsaved)out.textContent='⌘S で保存すると、PDF をここに表示します。'
 else if(kind==='tex')build()
})
function selection(){
 const {anchor,cursor,lines,mode}=state
 let [a,b]=[anchor||cursor,cursor].sort((x,y)=>x[0]-y[0]||x[1].length-y[1].length)
 const end=lines[b[0]].slice(b[1].length)
 return [a[0],mode==='V'?0:a[1].length,b[0],mode==='V'?lines[b[0]].length:b[1].length+([...end][0]||'').length]
}
function render(s){
 state=s;title()
 const [r,prefix]=s.cursor,ins=/^[iR]/.test(s.mode)
 $('insert').textContent=ins?'入力中（Esc で終了）':'入力開始（i）'
 $('mode').textContent=ins?'INSERT':s.anchor?'VISUAL':'NORMAL'
 $('pos').textContent=(r+1)+' 行　'+([...prefix].length+1)+' 列　'
 const [a,x,b,y]=selection(),frag=document.createDocumentFragment()
 let target
 s.lines.forEach((line,i)=>{
 const row=document.createElement('div'),num=document.createElement('span'),body=document.createElement('span')
 row.className='row'+(i===r?' active':'')
 num.className='num';num.textContent=i+1
 if(s.anchor&&i>=a&&i<=b){
 const l=i===a?x:0,h=i===b?y:line.length,m=document.createElement('mark')
 m.textContent=line.slice(l,h)||' ';body.append(line.slice(0,l),m,line.slice(h))
 }else if(kind){
   const re=kind==='tex'? /(%.*|\\[a-zA-Z]+|[{}$])/g : /(#.*|"[^"]*"|\b(?:using|function|end|for|while|if|else|elseif|return|struct|mutable|import|begin|let|in|do|module|const|true|false|nothing|break|continue)\b|\b\d+(?:\.\d+)?\b)/g
   line.split(re).forEach((part,j)=>{
    if(j%2===0){body.append(part);return}
    const token=document.createElement('span');token.textContent=part
    token.style.color=/^[#%]/.test(part)?'#8ca798':/^[0-9"{}$]/.test(part)?'#eec28b':'#86caff'
    body.append(token)
   })
 }else body.textContent=line
 if(i===r)target=body
 row.append(num,body);frag.append(row)
 })
 $('rows').replaceChildren(frag)
 const range=document.createRange(),walker=document.createTreeWalker(target,NodeFilter.SHOW_TEXT)
 let n,k=prefix.length
 while((n=walker.nextNode())&&k>n.length)k-=n.length
 let left=target.offsetLeft
 if(n&&n.length){range.setStart(n,k);range.collapse(true);left=range.getBoundingClientRect().left-ed.getBoundingClientRect().left+ed.scrollLeft}
 const top=target.parentNode.offsetTop+2
 for(const el of [keys,$('caret')]){el.style.left=left+'px';el.style.top=top+'px'}
 $('caret').style.width=ins?'2px':/[^\x00-\xff]/.test(s.lines[r][prefix.length]||'')?'16px':'10px'
 if(top<ed.scrollTop||top+27>ed.scrollTop+ed.clientHeight)ed.scrollTop=top-ed.clientHeight/2
 if(left<ed.scrollLeft||left+20>ed.scrollLeft+ed.clientWidth)ed.scrollLeft=left-ed.clientWidth/2
}
let sequence=0,received=0
const waiting=[]
function post(d){
 api.input({...d,sequence:++sequence})
}
function sync(){
 if(editing){updateDraft();return Promise.resolve()}
 if(received>=sequence)return Promise.resolve()
 return new Promise((resolve,reject)=>{
  const timer=setTimeout(()=>reject(Error('Neovim が応答しません')),3000)
  waiting.push(()=>{clearTimeout(timer);resolve()})
 })
}
api.on('state',s=>{
 if(!editing){
  if(s.mode==='i')beginDraft(s)
  else render(s)
 }
 received=s.sequence||0
 if(received>=sequence)waiting.splice(0).forEach(f=>f())
})
let building=false
async function build(){
 if(building){pending=true;return}
 building=true
 const current=id
 $('flag').textContent='組版中…'
 try{
 const pages=await api.build()
 if(current===id&&pages){
 out.replaceChildren(...pages.map(src=>{const img=new Image();img.src='data:image/png;base64,'+src;return img}))
 $('flag').textContent=pages.length+' ページ'
 }
 }catch(e){if(id===current)error(e)}
 finally{building=false;if(pending){pending=false;if(kind==='tex')build()}}
}
async function save(as=false){
 await sync()
 const lines=state.lines,f=await api.save(lines,as)
 if(!f)return
 unsaved=false
 saved=lines.join('\n')
 if(filename!==f||as)configure(f)
 if(editing)updateDraft()
 title();showStatus('保存しました')
 if(kind==='tex')build()
 return true
}
async function run(all){
 await sync()
 if(kind!=='jl')return save()
 if(unsaved&&(!await save()||kind!=='jl'))return
 let {lines,cursor,anchor}=state
 if(!all&&editing&&draft.selectionStart!==draft.selectionEnd){
  lines=draft.value.slice(draft.selectionStart,draft.selectionEnd).split('\n')
 }else if(!all&&anchor){
 const [a,x,b,y]=selection()
 lines=lines.slice(a,b+1);lines[lines.length-1]=lines.at(-1).slice(0,y);lines[0]=lines[0].slice(x)
 }else if(!all){
 const sep=l=>/^\s*#\s*%%/.test(l)
 let i=cursor[0],j=i+1
 while(i>0&&!sep(lines[i]))i--
 while(j<lines.length&&!sep(lines[j]))j++
 lines=lines.slice(i,j)
 }
 const code=lines.join('\n')
 if(!code.trim())return
 out.textContent='';$('flag').textContent='実行中…';api.run(code)
}
api.on('output',d=>{
 if(d.text)out.append(d.text.replace(/\x1b\[[0-9;]*m/g,''))
 if(d.image){const img=new Image();img.src='data:image/png;base64,'+d.image;out.append(img)}
 if(d.done)$('flag').textContent='待機中'
})
for(const a of ['open','new'])$(a).onclick=async()=>{await sync();await api.document(a)}
$('save').onclick=()=>save()
$('go').onclick=()=>run(false)
$('lab').onclick=async()=>{if(!unsaved||await save()&&kind==='jl')api.run('')}
document.querySelector('header').onmousedown=e=>e.preventDefault()
ed.onmousedown=e=>{
 if(e.target===keys)return
 e.preventDefault();keys.focus({preventScroll:true})
 const row=e.target.closest('.row')
 if(!row)return
 const i=Number(row.firstChild.textContent)-1
 const hit=document.caretRangeFromPoint(e.clientX,e.clientY)
 let prefix=''
 if(hit&&row.lastChild.contains(hit.startContainer)){
 const rg=document.createRange();rg.selectNodeContents(row.lastChild);rg.setEnd(hit.startContainer,hit.startOffset);prefix=rg.toString()
 }else if(e.clientX>row.lastChild.getBoundingClientRect().right)prefix=state.lines[i]
 post({click:[i,prefix]})
}
const draft=$('draft')
let editing=false
function positionAt(offset){
 const parts=draft.value.slice(0,offset).split('\n')
 return [parts.length-1,parts.at(-1)]
}
function updateDraft(){
 state={mode:'i',lines:draft.value.split('\n'),cursor:positionAt(draft.selectionStart)}
 title()
 const [r,prefix]=state.cursor
 $('pos').textContent=(r+1)+' 行　'+([...prefix].length+1)+' 列　'
 api.draft(id,draft.value!==saved)
}
function beginDraft(s){
 const [r,prefix]=s.cursor
 const offset=s.lines.slice(0,r).reduce((n,line)=>n+line.length+1,0)+prefix.length
 editing=true
 draft.value=s.lines.join('\n')
 draft.hidden=false
 ed.hidden=true
 draft.focus()
 draft.setSelectionRange(offset,offset)
 draft.scrollTop=Math.max(0,r*27-draft.clientHeight/2)
 $('mode').textContent='INSERT'
 $('insert').textContent='Vim に戻る（Esc）'
 updateDraft()
}
function finishDraft(){
 if(ime)return
 updateDraft()
 editing=false
 draft.hidden=true
 ed.hidden=false
 keys.focus()
 post({draft:state.lines,at:state.cursor})
}
draft.oncompositionstart=()=>{ime=true}
draft.oncompositionend=()=>{ime=false;updateDraft()}
draft.oninput=()=>{if(editing)updateDraft()}
draft.onselectionchange=()=>{if(editing&&!ime)updateDraft()}
draft.onkeydown=e=>{
 if(ime||e.isComposing||e.keyCode===229)return
 const k=e.key.toLowerCase()
 if(k==='escape'){e.preventDefault();finishDraft();return}
 if(k==='tab'){
  e.preventDefault()
  draft.setRangeText('    ',draft.selectionStart,draft.selectionEnd,'end')
  updateDraft()
  return
 }
 if(k==='enter'&&(e.shiftKey||e.metaKey)){
  e.preventDefault();run(e.metaKey);return
 }
 if(!e.metaKey||!['s','o','n'].includes(k))return
 e.preventDefault()
 if(k==='s')save(e.shiftKey)
 else $(k==='o'?'open':'new').click()
}
$('insert').onmousedown=e=>e.preventDefault()
$('insert').onclick=()=>{
 if(editing)finishDraft()
 else if(state.anchor)post({key:'<Esc>i'})
 else beginDraft(state)
}
keys.oninput=()=>{if(!keys.value)return;keys.value='';showStatus('日本語入力は「入力開始」をクリック')}
keys.onpaste=e=>{e.preventDefault();post({paste:e.clipboardData.getData('text/plain')})}
cmd.onkeydown=e=>{
 if(e.isComposing||e.keyCode===229||!['Enter','Escape'].includes(e.key))return
 e.preventDefault();cmd.hidden=true;keys.focus()
 if(e.key==='Escape')return
 const c=cmd.value
 if(c==='/')return
 if(c.startsWith('/'))post({search:c.slice(1)})
 else if(c===':w')save()
 else if(c===':q')api.close()
 else if(c===':wq')save().then(ok=>ok&&api.close())
 else if(/^:\d+$/.test(c))post({key:c.slice(1)+'G'})
 else showStatus('使用可能なコマンド　:w　:q　:wq　:行番号')
}
keys.onkeydown=e=>{
 if(ime||e.isComposing||e.keyCode===229)return
 const k=e.key,ins=/^[iR]/.test(state.mode)
 if(e.metaKey){
 if(k==='v')return
 if(k==='c'&&state.anchor){
  e.preventDefault()
  const [a,x,b,y]=selection(),lines=state.lines.slice(a,b+1)
  lines[lines.length-1]=lines.at(-1).slice(0,y)
  lines[0]=lines[0].slice(x)
  navigator.clipboard.writeText(lines.join('\n'))
  return
 }
 e.preventDefault()
 if(k==='s'||k==='S')save(e.shiftKey)
 if(k==='o')$('open').click()
 if(k==='n')$('new').click()
 if(k==='Enter')run(true)
 if(k==='z')post({key:ins?'<Esc>ui':'u'})
 return
 }
 if(k==='Enter'&&e.shiftKey){e.preventDefault();run(false);return}
 if(!ins&&(k===':'||k==='/')){e.preventDefault();cmd.hidden=false;cmd.value=k;cmd.focus();return}
 const special={Escape:'Esc',Enter:'CR',Backspace:'BS',Tab:'Tab',Delete:'Del',ArrowLeft:'Left',ArrowRight:'Right',ArrowDown:'Down',ArrowUp:'Up',Home:'Home',End:'End',PageUp:'PageUp',PageDown:'PageDown'}
 let key=special[k]?'<'+special[k]+'>':k==='<'?'<LT>':k.length===1?k:null
 if(!key)return
 e.preventDefault()
 if(e.ctrlKey&&k.length===1)key='<C-'+k+'>'
 post({key})
}
