const {execFile}=require('node:child_process'),fs=require('node:fs/promises'),path=require('node:path')
const run=require('node:util').promisify(execFile)
module.exports=async file=>{
 const cwd=path.dirname(file),name=path.basename(file),pdf='./'+name.slice(0,-4)+'.pdf'
 const opt={cwd,timeout:120000,maxBuffer:8e6}
 try{
 await run('latexmk',['-norc','-lualatex','-interaction=nonstopmode','-halt-on-error','-file-line-error','-latexoption=-no-shell-escape','./'+name],opt)
 const tmp=await fs.mkdtemp(path.join(require('node:os').tmpdir(),'tsedit-'))
 try{
 await run('pdftoppm',['-scale-to','1450','-png',pdf,path.join(tmp,'p')],opt)
 const names=(await fs.readdir(tmp)).sort((a,b)=>a.localeCompare(b,'en',{numeric:true}))
 return await Promise.all(names.map(n=>fs.readFile(path.join(tmp,n),'base64')))
 }finally{await fs.rm(tmp,{recursive:true,force:true})}
 }catch(e){throw Error(((e.stdout||'')+'\n'+(e.stderr||e.message)).slice(-3500))}
}
