const fs=require('node:fs/promises')
const path=require('node:path')
const templates=require('./templates')
const marker='\\begin{document}'
const keys=['japanese','english','beamer']
const defaults=Object.fromEntries(keys.map(key=>[key,templates[key].text.split(marker)[0].trimEnd()]))
function validate(values){
 for(const key of keys){
  const value=values?.[key]
  if(typeof value!=='string'||!/^\s*\\documentclass\b/m.test(value))
   throw Error('\\documentclass を指定してください。')
  if(/^\s*\\(?:begin|end)\s*\{document\}/m.test(value))
   throw Error('\\begin{document} と以降の本文は自動で追加されます。')
 }
}
async function settings(dir,values){
 const file=path.join(dir,'preambles.json')
 if(values!==undefined){
  validate(values)
  const overrides=Object.fromEntries(keys.filter(k=>values[k]!==defaults[k]).map(k=>[k,values[k]]))
  await fs.mkdir(dir,{recursive:true})
  const tmp=file+'.'+require('node:crypto').randomUUID()
  try{
   await fs.writeFile(tmp,JSON.stringify(overrides,null,2),{mode:0o600})
   await fs.rename(tmp,file)
  }finally{await fs.rm(tmp,{force:true})}
  return
 }
 let saved={}
 try{saved=JSON.parse(await fs.readFile(file,'utf8'))}
 catch(e){if(e.code!=='ENOENT')throw e}
 const current={...defaults,...saved}
 validate(current)
 return {defaults,current}
}
async function create(dir,key){
 const text=templates[key].text
 if(!keys.includes(key))return text
 const {current}=await settings(dir)
 return current[key].trimEnd()+'\n\n'+text.slice(text.indexOf(marker))
}
module.exports={settings,create}
