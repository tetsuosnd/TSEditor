const api=(()=>{
 const handlers={},pending=new Map()
 let seq=0
 function send(method,...args){parent.postMessage({method,args},'*')}
 function invoke(method,...args){
  const request=++seq
  return new Promise((resolve,reject)=>{
   pending.set(request,{resolve,reject})
   parent.postMessage({method,args,request},'*')
  })
 }
 window.onmessage=e=>{
  if(e.source!==parent)return
  const m=e.data
  if(m.request){
   const callback=pending.get(m.request)
   pending.delete(m.request)
   if(m.error)callback?.reject(Error(m.error))
   else callback?.resolve(m.value)
  }else if(m.focus){if(!document.hidden)(cmd.hidden?(editing?draft:keys):cmd).focus({preventScroll:true})}
  else if(m.save)save()
  else handlers[m.type]?.(m.data)
 }
 window.addEventListener('DOMContentLoaded',()=>send('ready'))
 return {on:(type,f)=>handlers[type]=f,document:a=>send('document',a),close:()=>send('close'),
  draft:(_,changed)=>send('draft',changed),input:data=>send('input',data),run:code=>send('run',code),
  save:(l,a)=>invoke('save',l,a),build:()=>invoke('build')}
})()
