const {contextBridge,ipcRenderer:i}=require('electron')
const api={}
for(const key of ['preambles','document','folder','list','closeTab','save','build'])api[key]=(...args)=>i.invoke(key,...args)
for(const key of ['draft','input','run','ready'])api[key]=(...args)=>i.send(key,...args)
api.on=(name,f)=>{if(['event','meta','shortcut'].includes(name))i.on(name,(_,data)=>f(data))}
contextBridge.exposeInMainWorld('host',api)
