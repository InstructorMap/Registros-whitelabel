// Run: node tests/iris-regression.cjs
const fs=require("node:fs");
const path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"..","wl-iris-web-v1.js"),"utf8");
new Function(source);
function extract(start,end){const a=source.indexOf(start),b=source.indexOf(end,a);if(a<0||b<0)throw Error("Missing test boundary: "+start);return source.slice(a,b);}
const categories={a1:"A1",a2:"A2",a3:"A3",a4:"A4"};
const api=new Function("const categories="+JSON.stringify(categories)+";const answers={};"+extract("function classify(q)","Object.assign(answers,{")+";return {freshSession,advanceSession,resolveContext};")();
const states=["bienvenida","reposo","escuchando","pensando","respondiendo","orientando","credencial","documentacion","invitando","celebrando","preocupacion","despedida","confirmacion","advertencia","agradecimiento"];
const visual=new Function("const visualStates=new Set("+JSON.stringify(states.slice(0,12))+");const neutralStates="+JSON.stringify(states)+";"+extract("function validNeutralManifest(","async function approvedNeutralPack")+";return {validNeutralManifest,reactionFor};")();
const settings=new Function(extract("function normalizeIrisSettings(","let mounted=")+";return normalizeIrisSettings;")();
const kb=new Function("const categories="+JSON.stringify(categories)+";"+extract("function publishedFees(","function contactHref(")+";return {publishedFees,knowledgeAnswer};")();
let count=0;
function check(name,ok){if(!ok)throw Error("FAIL: "+name);count++;}
const sequences=[
 [["tengo un instituto","institution"],["estado de mi tramite","tracking"],["como hago","tracking"]],
 [["tengo un instituto","institution"],["como renuevo","renewal"],["y cuanto","renewal-fees"]],
 [["categoria a2","a2"],["perdi mi credencial","replacement"],["como hago","replacement"]],
 [["tengo un instituto","institution"],["ya pague","payment"],["como hago","payment"]],
 [["soy paramedico","profile"],["cual me corresponde","profile"]],
 [["tengo un instituto","institution"],["y cuanto","institution-fees"],["que necesito","institution-requirements"]],
 [["categoria a3","a3"],["cuanto cuesta","fees"],["nueva consulta","home"]],
 [["quiero cancelar mi inscripcion","privacy"]],
 [["que documentos necesito","requirements"]]
];
for(const sequence of sequences){let state=api.freshSession();for(const [q,want] of sequence){const actual=api.resolveContext(q,state);check(q,actual===want);state=api.advanceSession(state,actual);}}
const manifest={approved:true,style:"photorealistic-institutional",brandNeutral:true,format:"animated-webp",staticFallback:"iris-avatar.webp",states};
check("valid manifest",visual.validNeutralManifest(manifest));check("pending manifest rejected",!visual.validNeutralManifest({...manifest,approved:false}));check("incomplete pack rejected",!visual.validNeutralManifest({...manifest,states:states.slice(0,14)}));check("wrong style rejected",!visual.validNeutralManifest({...manifest,style:"cartoon"}));check("branded pack rejected",!visual.validNeutralManifest({...manifest,brandNeutral:false}));check("legacy reaction",visual.reactionFor("advertencia",true)==="preocupacion");check("new reaction",visual.reactionFor("advertencia",false)==="advertencia");
check("voice off",settings({voice_available:false}).voice_available===false);check("no suggestions",settings({max_suggestions:0}).max_suggestions===0);check("invalid delay",settings({dwell_seconds:1}).dwell_seconds===12);
const card=(name,price,unit)=>({querySelector:q=>q==="h3"?{textContent:name}:q===".font-mono"?{textContent:price,nextElementSibling:{textContent:unit}}:null});
const fixture={querySelectorAll:q=>q.includes("price-card")?[card("Categoría A1","$12.345","ARS / año"),card("Categoría A2","$0","ARS / año")]:[],getElementById:()=>null};
check("published fee",kb.publishedFees(fixture).a1==="$12.345 ARS por año");check("zero fee not invented",!kb.publishedFees(fixture).a2);check("unknown fee fallback",kb.knowledgeAnswer("fees",{category:"a2"},fixture).includes("No hay"));
console.log(count+" regression checks passed");
