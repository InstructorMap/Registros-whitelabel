// Run: node tests/iris-regression.cjs
const fs=require("node:fs");
const path=require("node:path");
const source=fs.readFileSync(path.join(__dirname,"..","wl-iris-web-v1.js"),"utf8");
new Function(source);
function extract(start,end){const a=source.indexOf(start),b=source.indexOf(end,a);if(a<0||b<0)throw Error("Missing test boundary: "+start);return source.slice(a,b);}
const categories={a1:"A1",a2:"A2",a3:"A3",a4:"A4"};
const coreSource=fs.readFileSync(path.join(__dirname,"..","iris-core-v1.js"),"utf8");
const core=new Function(coreSource+";return globalThis.IRISCore;")();
const api=core.create({remaep:true,name:"REMAEP"});
const states=["bienvenida","reposo","escuchando","pensando","respondiendo","orientando","credencial","documentacion","invitando","celebrando","preocupacion","despedida","confirmacion","advertencia","agradecimiento"];
const visual=new Function("const visualStates=new Set("+JSON.stringify(states.slice(0,12))+");const neutralStates="+JSON.stringify(states)+";"+extract("function validNeutralManifest(","async function approvedNeutralPack")+";return {validNeutralManifest,reactionFor};")();
const packSelector=new Function(extract("function selectVisualPack(","async function approvedNeutralPack")+";return selectVisualPack;")();
const settings=new Function(extract("function normalizeIrisSettings(","let mounted=")+";return normalizeIrisSettings;")();
const publishedFees=new Function("const categories="+JSON.stringify(categories)+";"+extract("function publishedFees(","function publishedRequirements(")+";return publishedFees;")();
const kb={publishedFees,knowledgeAnswer:(key,session,doc)=>api.knowledgeAnswer(key,session,{fees:publishedFees(doc)})};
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
for(const remaep of [true,false])for(const approved of [true,false]){const p=packSelector({remaep,slug:remaep?"remaep":"other",tenantId:"test"},approved);check("visual pack availability "+remaep+"/"+approved,p.ready===(remaep||approved));check("visual pack path "+remaep+"/"+approved,p.directory===(approved||!remaep?"assets/iris/white-label/":""));check("visual pack identity "+remaep+"/"+approved,p.remaep===remaep&&p.neutral===approved&&p.tenantId==="test");}
const manifest={approved:true,style:"photorealistic-institutional",brandNeutral:true,format:"animated-webp",staticFallback:"iris-avatar.webp",states};
check("valid manifest",visual.validNeutralManifest(manifest));check("pending manifest rejected",!visual.validNeutralManifest({...manifest,approved:false}));check("incomplete pack rejected",!visual.validNeutralManifest({...manifest,states:states.slice(0,14)}));check("wrong style rejected",!visual.validNeutralManifest({...manifest,style:"cartoon"}));check("branded pack rejected",!visual.validNeutralManifest({...manifest,brandNeutral:false}));check("legacy reaction",visual.reactionFor("advertencia",true)==="preocupacion");check("new reaction",visual.reactionFor("advertencia",false)==="advertencia");
check("voice off",settings({voice_available:false}).voice_available===false);check("no suggestions",settings({max_suggestions:0}).max_suggestions===0);check("invalid delay",settings({dwell_seconds:1}).dwell_seconds===12);
const card=(name,price,unit)=>({querySelector:q=>q==="h3"?{textContent:name}:q===".font-mono"?{textContent:price,nextElementSibling:{textContent:unit}}:null});
const fixture={querySelectorAll:q=>q.includes("price-card")?[card("Categoría A1","$12.345","ARS / año"),card("Categoría A2","$0","ARS / año")]:[],getElementById:()=>null};
check("published fee",kb.publishedFees(fixture).a1==="$12.345 ARS por año");check("zero fee not invented",!kb.publishedFees(fixture).a2);check("unknown fee fallback",kb.knowledgeAnswer("fees",{category:"a2"},fixture).includes("No hay"));
// Additional release checks: ambiguous requirements, profile and current package status.
for(const [q,want] of [["que comprobante necesito","requirements"],["donde subo el comprobante","requirements"],["comprobante enviado","payment"],["tengo una certificacion en rcp","profile"],["quiero emitir certificados","institution"],["soy auxiliar de enfermeria","profile"]])check(q,api.resolveContext(q,api.freshSession())===want);
const officialManifest=JSON.parse(fs.readFileSync(path.join(__dirname,"..","assets/iris/white-label/manifest.json"),"utf8"));
check("manifest has 15 distinct states",new Set(officialManifest.states).size===15);
check("manifest compatible when approved",visual.validNeutralManifest({...officialManifest,approved:true}));
const portal=fs.readFileSync(path.join(__dirname,"..","index.html"),"utf8");
if(portal.includes("La consulta pública por DNI todavía no está habilitada")){check("pending input disabled",/id="track-dni" disabled/.test(portal));check("pending button disabled",/disabled[^>]*id="btn-buscar-track"/.test(portal));}
check("analytics bridge present",portal.includes('window.addEventListener("wl:iris-analytics"'));
for(const [q,want] of [["hola iris","greeting"],["cuanto vale la matricula","fees"],["quiero hablar con un asesor","human"],["no puedo acceder a mi credencial","replacement"],["que debo presentar","requirements"]])check(q,api.resolveContext(q,api.freshSession())===want);

// IRIS 7.3: context, commercial objections and speech.
for(const [q,want] of [["cuanto cuesta renovar","renewal-fees"],["como pago","payment-methods"],["muy caro","price-objection"],["es presencial","modality"],["tengo una academia","institution"],["comprobar certificado","verify"]])check(q,api.resolveContext(q,api.freshSession())===want);
const institutionalSession=api.advanceSession(api.freshSession(),"institution");
for(const [q,want] of [["no me alcanza","institution-price-objection"],["que papeles","institution-requirements"],["como pago","institution-payment-methods"]])check(q,api.resolveContext(q,institutionalSession)===want);
const speech=new Function(extract("function preferredVoice(","const guidanceTargets=")+";return {preferredVoice,spokenText};")();
check("Argentine feminine voice",speech.preferredVoice([{name:"Laura",lang:"es-ES"},{name:"Valentina",lang:"es-AR"}]).lang==="es-AR");
check("Latin American feminine voice",speech.preferredVoice([{name:"Laura",lang:"es-ES"},{name:"Paulina",lang:"es-MX"}]).lang==="es-MX");
check("no Spanish voice",speech.preferredVoice([{name:"English",lang:"en-US"}])===null);
check("speak acronyms",speech.spokenText("A2 · DNI · QR · ARS")==="A 2 · D N I · cu erre · pesos argentinos");


// Release 7.4: payment context and commercial phrases.
for(const [q,want] of [["me parece caro","price-objection"],["aceptan cuotas","payment-methods"],["como se paga","payment-methods"],["como pagar el programa del instituto","institution-payment-methods"]])check(q,api.resolveContext(q,api.freshSession())===want);
check("personal payment switches institutional context",api.resolveContext("como pagar mi matricula",institutionalSession)==="individual-payment-methods");
check("institutional payment retains audience",api.advanceSession(api.freshSession(),"institution-payment-methods").audience==="institucional");
check("individual payment switches audience",api.advanceSession(institutionalSession,"individual-payment-methods").audience==="individual");
check("approved pack in main",officialManifest.approved===true&&officialManifest.version===2);
check("consented analytics",portal.includes('localStorage.getItem(key)!=="yes"'));


// IRIS 8.4 — contextual comparisons and privacy.
for(const [q,want] of [["¿Qué diferencia hay entre A1 y A2?","compare-categories"],["cuanto cuesta A 2 y A3","fees"],["ya tenemos QR","institution-existing"],["mi dni es 12345678","private-input"],["mi correo es persona@example.com","private-input"],["¿Qué categoría A 2?","a2"],["DNI 12.345.678","private-input"]])check(q,api.resolveContext(q,api.freshSession())===want);
const compared=api.prepareContext("cuanto cuesta a 2 y a3",api.freshSession(),"fees");
check("multiple categories retained",compared.compareCategories.join(",")==="a2,a3");
check("reset clears comparison",api.advanceSession(compared,"home").compareCategories.length===0);
check("switch category clears comparison",api.advanceSession(compared,"a1").compareCategories.length===0);
check("private input does not replace context",api.advanceSession(api.advanceSession(api.freshSession(),"a2"),"private-input").topic==="a2");
const feeFixture={querySelectorAll:q=>q.includes("price-card")?[card("Categoría A1","$12.345","ARS / año"),card("Categoría A2","$8.000","ARS / año"),card("Categoría A3","$6.000","ARS / año")]:[],getElementById:()=>null};
const quote=kb.knowledgeAnswer("fees",compared,feeFixture);
check("comparison only requested published fees",quote.includes("A2: $8.000")&&quote.includes("A3: $6.000")&&!quote.includes("A1:"));


// IRIS 8.6 release cases: natural third-person requests and multi-turn comparison.
check("existing institute QR in third person",api.resolveContext("mi instituto ya tiene certificados con qr",api.freshSession())==="institution-existing");
const compareSession=api.advanceSession(api.prepareContext("que diferencia hay entre a1 y a2",api.freshSession(),"compare-categories"),"compare-categories");
check("followup plural fees",api.resolveContext("y cuanto cuestan",compareSession)==="fees");
check("followup preserves requested categories",api.prepareContext("y cuanto cuestan",compareSession,"fees").compareCategories.join(",")==="a1,a2");

// Omnichannel core: same state transitions, bounded context, tenant-specific knowledge.
const another=core.create({remaep:false,name:"Registro de prueba"});
check("tenant greeting isolated",another.answer("home",another.freshSession()).text.includes("Registro de prueba"));
check("no REMAEP program leak",!another.turn("tengo un instituto",null).text.includes("REMAEP"));
check("no unrelated institution offer",another.turn("tengo un instituto",null).text.includes("Consultá al equipo"));
const x=api.turn("qué diferencia hay entre A1 y A2",null,{categories:{a1:"Profesionales",a2:"Capacitaciones"}});
const y=api.turn("y cuánto cuestan",x.session,{fees:{a1:"$100 ARS por año",a2:"$200 ARS por año",a3:"$300 ARS por año"}});
check("shared comparative intent",x.intent==="compare-categories");
check("shared comparative answer",x.text.includes("Profesionales")&&x.text.includes("Capacitaciones"));
check("shared fee context",y.text.includes("$100")&&y.text.includes("$200")&&!y.text.includes("$300"));
check("no fabricated fee",api.turn("precio A1",null).text.includes("No hay"));
check("no raw sensitive query retained",!JSON.stringify(api.turn("DNI 12345678",null)).includes("12345678"));
check("session history bounded",api.sanitizeSession({history:Array(20).fill("fees")}).history.length===6);
check("invalid context discarded",api.sanitizeSession({topic:"__proto__",category:"unknown",audience:"invalid"}).topic==="home");
check("web uses shared core",portal.includes('src="iris-core-v1.js"')&&source.includes("globalThis.IRISCore.create(profile,settings)"));

// The deployed adapter bundles the same versioned engine, not a separate implementation.
const serverCore=fs.readFileSync(path.join(__dirname,"..","supabase","functions","asari-arm-iris-core","iris-core-v1.js"),"utf8");
const serverAdapter=fs.readFileSync(path.join(__dirname,"..","supabase","functions","asari-arm-iris-core","index.ts"),"utf8");
check("web/server source parity",coreSource===serverCore);
check("server uses shared turn",serverAdapter.includes('import "./iris-core-v1.js"')&&serverAdapter.includes("engine.turn(b.query,prior"));
check("server context project boundary",serverAdapter.includes("b.session?.project===b.project"));
check("server resolves knowledge internally",serverAdapter.includes("asari_arm_iris_core_knowledge"));
check("private adapter requires service authorization",serverAdapter.includes('req.headers.get("authorization")!=="Bearer "+key'));

console.log(count+" regression checks passed");
