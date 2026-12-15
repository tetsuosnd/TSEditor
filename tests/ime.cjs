const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs')
const elements={},handlers={}
const p=require('node:child_process').spawn('nvim',['--headless','-u','NONE','-i','NONE','-n','-S','bridge.lua'])
const responses=require('node:readline').createInterface({input:p.stdout})[Symbol.asyncIterator]()
const ctx=vm.createContext({
 document:{getElementById:id=>elements[id]??={style:{},value:'',focus(){},setSelectionRange(i){this.selectionStart=this.selectionEnd=i}},querySelector:()=>({})},
 window:{},api:{on(n,f){handlers[n]=f},draft(id,dirty){ctx.dirty=dirty},input(d){p.stdin.write(JSON.stringify(d)+'\n')},async save(lines){ctx.savedText=lines.join('\n');return 'test.txt'}}
})
vm.runInContext(fs.readFileSync(require.resolve('../ui.js'),'utf8'),ctx)
const {draft}=elements
async function next(){return JSON.parse((await responses.next()).value)}
async function test(){
 handlers.opened({id:1,name:'',lines:['']})
 assert.equal(draft.hidden,false)
 ctx.api.input({lines:['']})
 draft.oncompositionstart()
 draft.value='にほん'
 draft.oninput()
 handlers.state(await next())
 assert.equal(draft.value,'にほん')
 draft.onkeydown({key:'Enter',isComposing:true})
 draft.value='日本語の入力\n変換テスト'
 draft.setSelectionRange(draft.value.length)
 draft.oncompositionend()
 assert(ctx.dirty)
 await elements.save.onclick()
 assert.equal(ctx.savedText,draft.value)
 draft.onkeydown({key:'Escape',preventDefault(){}})
 const s=await next()
 assert.equal(s.mode,'n')
 assert.equal(s.lines.join('\n'),ctx.savedText)
 ctx.api.input({key:'A'})
 const edit=await next()
 assert.equal(edit.mode,'i')
 handlers.state(edit)
 assert.equal(draft.value,ctx.savedText)
 draft.value+='。'
 draft.setSelectionRange(draft.value.length)
 draft.oninput()
 draft.onkeydown({key:'Escape',preventDefault(){}})
 const result=await next()
 assert.equal(result.mode,'n')
 assert.equal(result.lines[1],'変換テスト。')
 console.log(result)
}
const timer=setTimeout(()=>p.kill('SIGKILL'),4000)
test().finally(()=>{clearTimeout(timer);p.kill('SIGKILL')})
