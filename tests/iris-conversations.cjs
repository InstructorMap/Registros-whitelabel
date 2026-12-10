const fs=require("node:fs"),path=require("node:path"),assert=require("node:assert/strict");
const source=fs.readFileSync(path.join(__dirname,"..","arm","console-v30.js"),"utf8");
new Function(source);
const a=source.indexOf("function irisSearchMatch("),b=source.indexOf("function renderIrisAgenda(",a);
assert(a>=0&&b>a);
const create=new Function("rpc", "let seq=1,irisSeq=1,snapshot=true,project='remaep';const el=()=>({value:project});const commercialRpc=rpc;const line=(root,text)=>root.rows.push(text);const commercialCard=(row,key,rates,view)=>({row,key,rates,view});"+source.slice(a,b)+";return {irisSearchMatch,loadIrisResponses,switchProject:()=>{project='other';irisSeq++},logout:()=>{seq++;snapshot=false}};");
(async()=>{
let n=0;function check(ok){assert(ok,"Check "+(++n));}
const api=create(async()=>({state:"ready",items:[],rates_available:true}));
check(api.irisSearchMatch({institution:"Instituto Médico"},"medico"));
check(api.irisSearchMatch({institution:"Academia del Sur"}," ACADEMIA "));
check(!api.irisSearchMatch({institution:"Academia del Sur"},"norte"));
check(api.irisSearchMatch({institution:"A"},""));
check(!api.irisSearchMatch({},"abc"));
const root=()=>({isConnected:true,rows:[],replaceChildren(){this.rows=[]},append(x){this.rows.push(x)}});
let note={},r=root();await api.loadIrisResponses("remaep",note,r);check(note.textContent.startsWith("0 respuestas")&&r.rows.length===1);
note={};r=root();await create(async()=>({state:"blocked",items:[]})).loadIrisResponses("remaep",note,r);check(note.textContent==="Conector comercial no disponible.");
note={};r=root();await create(async()=>({state:"ready",items:[{candidate_id:"fixture"}],rates_available:true})).loadIrisResponses("remaep",note,r);check(r.rows[0].view==="iris"&&r.rows[0].key==="remaep");
for(const action of ["switchProject","logout"]){let resolve;const p=new Promise(r=>resolve=r),x=create(()=>p);note={};r=root();const pending=x.loadIrisResponses("remaep",note,r);x[action]();resolve({state:"ready",items:[{candidate_id:"fixture"}]});await pending;check(r.rows.length===0);}
console.log(n+" IRIS conversation checks passed");
})().catch(e=>{console.error(e);process.exitCode=1});
