/* IRIS Web: tenant-scoped, consent-first institutional guidance. */
(()=>{
"use strict";
const legacyHosts=new Set(["remaep.com","www.remaep.com"]);
const assetBase=new URL(".",document.currentScript?.src||location.href);
const visualStates=new Set(["bienvenida","reposo","escuchando","pensando","respondiendo","orientando","credencial","documentacion","invitando","celebrando","preocupacion","despedida"]);
const neutralStates=[...visualStates,"confirmacion","advertencia","agradecimiento"];
let profile=null;
function tenantProfile(slug,host,config){
 const remaep=slug==="remaep"&&legacyHosts.has(host);
 return {remaep,slug,tenantId:config?.id||null,name:remaep?"REMAEP":String(config?.nombre_institucion||"Registro").trim().slice(0,100),directory:remaep?"":"assets/iris/white-label/",ready:remaep,neutral:false};
}
const asset=(state)=>new URL((profile?.directory||"")+"iris-"+state+".webp",assetBase).href;
function validNeutralManifest(pack){
 return !!pack&&pack.approved===true&&pack.style==="photorealistic-institutional"&&pack.brandNeutral===true&&pack.format==="animated-webp"&&pack.staticFallback==="iris-avatar.webp"&&Array.isArray(pack.states)&&pack.states.length===neutralStates.length&&neutralStates.every(state=>pack.states.includes(state));
}
function reactionFor(state,remaep){
 if(visualStates.has(state))return state;
 if(neutralStates.includes(state)&&!remaep)return state;
 return ({confirmacion:"respondiendo",advertencia:"preocupacion",agradecimiento:"despedida"})[state]||"reposo";
}
function selectVisualPack(candidate,approved){
 return {...candidate,neutral:approved===true,directory:approved===true?"assets/iris/white-label/":candidate.remaep?"":"assets/iris/white-label/",ready:approved===true||candidate.remaep};
}
async function approvedNeutralPack(){
 try{
  const url=new URL("assets/iris/white-label/manifest.json",assetBase);
  if(url.origin!==location.origin)return false;
  const response=await fetch(url,{cache:"no-cache",signal:AbortSignal.timeout(5000)});
  if(!response.ok)return false;
  const pack=await response.json();
  return validNeutralManifest(pack);
 }catch{return false;}
}
if(!globalThis.IRISCore||globalThis.IRISCore.version!=="1.0.0")return;
const categories=globalThis.IRISCore.categories;
function categoryInfo(key){const v=window.__categoriasDescripciones?.[key.toUpperCase()];return typeof v==="string"&&v.trim()?v.trim().replace(/\\n/g,"\n"):null;}
function categoryLabel(key){const h=categoryInfo(key)?.split("\n").map(x=>x.trim()).find(Boolean);return "Categoría "+key.toUpperCase()+(h?" · "+h.replace(/^CATEGOR[IÍ]A\s*A\.?[1-4]\s*[·:—-]?\s*/i,""):"");}
// Read only published information; never inspect form values or personal records.
function publishedFees(doc=document){
 const entries={};
 for(const card of doc.querySelectorAll("#grid-aranceles-publicos .price-card")){
  const key=card.querySelector("h3")?.textContent?.trim().match(/\bA[1-4]\b/i)?.[0]?.toLowerCase();
  const raw=card.querySelector(".font-mono")?.textContent?.trim();
  if(!key||!Object.prototype.hasOwnProperty.call(categories,key)||!raw||!/^\$\s*[\d.]+(?:,\d{1,2})?$/.test(raw))continue;
  const amount=Number(raw.replace(/[^\d.,]/g,"").replace(/\./g,"").replace(",","."));
  const unit=card.querySelector(".font-mono")?.nextElementSibling?.textContent?.trim();
  if(Number.isFinite(amount)&&amount>0&&unit==="ARS / año")entries[key]=raw+" ARS por año";
 }
 return entries;
}
function publishedRequirements(doc=document){
 const fields=[["file-foto","Foto de perfil"],["file-dni-frente","DNI frente"],["file-dni-dorso","DNI dorso"],["file-diplomas","Títulos y certificados"],["file-pago","Comprobante de pago"]];
 return fields.filter(([id])=>{const field=doc.getElementById(id);return field?.required&&!field.disabled;}).map(([,label])=>label);
}
function publishedBenefits(doc=document){
 return [...doc.querySelectorAll(".benefit-premium h3")].map(el=>el.textContent.trim()).filter(Boolean).slice(0,12);
}
function publishedKnowledge(doc=document){return {fees:publishedFees(doc),requirements:publishedRequirements(doc),benefits:publishedBenefits(doc),categories:Object.fromEntries(Object.keys(categories).map(k=>[k,categoryInfo(k)]))};}
function contactHref(id){const el=document.getElementById(id);const raw=el?.getAttribute("href");if(!el||el.hidden||el.style.display==="none"||!raw||raw==="#")return null;try{const u=new URL(raw,location.href);if(id==="float-wpp"){if(u.protocol!=="https:"||!["wa.me","api.whatsapp.com","web.whatsapp.com"].includes(u.hostname))return null;const phone=u.hostname==="wa.me"?u.pathname.replace(/^\//,""):u.searchParams.get("phone");return /^\+?\d{7,15}$/.test(phone||"")?u.href:null;}if(id==="float-mail")return u.protocol==="mailto:"&&u.pathname.includes("@")?u.href:null;return u.protocol==="https:"?u.href:null;}catch{return null;}}
function preferredVoice(voices){
 const es=voices.filter(v=>/^es(?:[-_]|$)/i.test(v.lang||""));
 const feminine=v=>/female|mujer|femenin|paulina|monica|m[oó]nica|luciana|helena|laura|sabina|elvira|sofia|sofía|valentina/i.test(v.name||"");
 const ar=v=>/^es[-_]AR$/i.test(v.lang||"");
 const latam=v=>/^es[-_](?:419|MX|UY|CL|CO|PE|US)$/i.test(v.lang||"");
 return es.find(v=>ar(v)&&feminine(v))||es.find(v=>latam(v)&&feminine(v))||es.find(ar)||es.find(feminine)||es.find(v=>v.localService)||es[0]||null;
}
function spokenText(text){return String(text).replace(/\bA([1-4])\b/g,"A $1").replace(/\bDNI\b/g,"D N I").replace(/\bQR\b/g,"cu erre").replace(/\bARS\b/g,"pesos argentinos").replace(/•\s*/g,"").replace(/\n+/g,". ").slice(0,2400);}
 const guidanceTargets={
 "seccion-categorias":{target:"#seccion-categorias",text:"Compará las categorías y sus requisitos oficiales."},
 "seccion-institucional":{target:"#seccion-institucional",text:"Acá podés consultar la información institucional del registro."},
 "seccion-tracking":{target:"#tracking-dni-status",text:"La consulta por DNI todavía no está habilitada. Si ya tenés un código privado, abrí la opción alternativa; si no, contactá al registro."},
 "seccion-aranceles":{target:"#grid-aranceles-publicos",text:"Acá están publicados los aranceles de las categorías."},
 "seccion-inscripcion":{target:"#form-inscripcion",text:"Completá el formulario oficial. Revisá los datos antes de enviarlos."},
 "seccion-verificacion":{target:"#search-input",text:"Utilizá el buscador oficial para verificar una credencial."},
 "seccion-convenios-b2b":{target:"#seccion-convenios-b2b",text:"Acá podés conocer el programa para instituciones."},
 "wl-institute-interest":{target:"#wl-institute-interest",text:"Este es el formulario de orientación institucional. Completalo únicamente si querés solicitar información."}
};
const proactiveTopics={
 individual:{label:"¿Qué categoría te corresponde?",target:"#seccion-categorias"},
 fees:{label:"¿Dudas sobre los aranceles?",target:"#seccion-aranceles"},
 institution:{label:"¿Tenés un instituto?",target:"#seccion-convenios-b2b"},
 benefits:{label:"¿Qué incluye tu matrícula?",target:".benefit-premium"},
 verify:{label:"¿Cómo verificar una credencial?",target:"#seccion-verificacion"}
};
function canSuggest(state){
 return state.eligible&&!state.special&&!state.hidden&&!state.dialogOpen&&!state.documentHidden&&!state.editing&&!state.guiding&&!state.disabled&&state.count<3;
}
function pickSuggestion(candidates,viewportHeight){
 if(!(viewportHeight>0))return null;
 return candidates.filter(x=>Object.prototype.hasOwnProperty.call(proactiveTopics,x.key)&&x.active&&x.height>=Math.min(160,viewportHeight*.28)).sort((a,b)=>b.height-a.height)[0]?.key||null;
}
function normalizeIrisSettings(raw){
 const row=raw||{};
 return {enabled:row.enabled!==false,proactive:row.proactive!==false,voice_available:row.voice_available!==false,greeting:typeof row.greeting==="string"?row.greeting.trim().slice(0,300):"",dwell_seconds:Number.isInteger(row.dwell_seconds)&&row.dwell_seconds>=8&&row.dwell_seconds<=60?row.dwell_seconds:12,max_suggestions:Number.isInteger(row.max_suggestions)&&row.max_suggestions>=0&&row.max_suggestions<=3?row.max_suggestions:3};
}
let mounted=false,mounting=false;
function eligible(){return !!window.tenantConfigGlobal&&!!window.currentTenantId&&window.tenantConfigGlobal.id===window.currentTenantId&&typeof window.switchSection==="function"&&(!profile||(profile.slug===window.tenantSlugActivo&&profile.tenantId===window.currentTenantId))&&(!legacyHosts.has(location.hostname)||window.tenantSlugActivo==="remaep");}
function special(){const p=new URLSearchParams(location.search);return ["inscripcion","preautorizadas","promo_hash","mat"].some(k=>p.has(k))||!!location.hash;}
function element(tag,cls,txt){const x=document.createElement(tag);if(cls)x.className=cls;if(txt)x.textContent=txt;return x;}
async function init(){
 if(mounted||mounting||!eligible()||!window.currentTenantId||!window.db)return;mounting=true;
 let settings,dataRowPresent=false;
 const tenant=window.currentTenantId;
 try{const {data,error}=await window.db.from("wl_iris_settings").select("enabled,proactive,voice_available,greeting,dwell_seconds,max_suggestions").eq("tenant_id",tenant).maybeSingle();if(error){mounting=false;return;}dataRowPresent=!!data;settings=normalizeIrisSettings(data);}catch{mounting=false;return;}
 mounting=false;if(!eligible()||tenant!==window.currentTenantId||!settings.enabled)return;
 const candidate=tenantProfile(window.tenantSlugActivo,location.hostname,window.tenantConfigGlobal);
 if(!candidate.remaep&&(!dataRowPresent||!candidate.slug))return;
 mounting=true;const approved=await approvedNeutralPack();mounting=false;
 const selected=selectVisualPack(candidate,approved);
 if(!selected.ready||tenant!==window.currentTenantId||selected.slug!==window.tenantSlugActivo||!eligible())return;
 profile=selected;mounted=true;
 const engine=globalThis.IRISCore.create(profile,settings);
 const {freshSession,advanceSession,resolveContext,prepareContext}=engine;
 const style=element("style");style.textContent=`
 #wl-iris-launch{position:fixed;right:12px;bottom:calc(12px + env(safe-area-inset-bottom,0px));z-index:1100;display:flex;align-items:center;gap:9px;min-height:54px;max-width:calc(100vw - 24px);border:1px solid #caa34f;background:linear-gradient(145deg,#12264c,#06142d);color:#fff;border-radius:30px;padding:4px 13px 4px 4px;font:700 14px system-ui;box-shadow:0 8px 24px #0004;cursor:pointer}
 html.wl-iris-contact-active #floatingMenu{display:none!important}
 #wl-iris-launch .iris-avatar{width:48px;height:48px;border-radius:50%;object-fit:cover;object-position:center 18%;background:#192c50;border:1px solid #caa34f}
 #wl-iris-launch .iris-launch-label{display:grid;text-align:left;line-height:1.15}
 #wl-iris-launch .iris-launch-label small{color:#f2c86d;font-size:10px;font-weight:600}
 #wl-iris-dialog .iris-visual{display:grid;grid-template-columns:112px minmax(0,1fr);align-items:center;gap:12px;padding:10px 12px;background:linear-gradient(130deg,#0a1a39,#213a62);color:white;border-radius:14px;overflow:hidden}
 #wl-iris-dialog .iris-character{width:112px;height:112px;object-fit:contain;object-position:bottom}
 #wl-iris-dialog .iris-visual strong{color:#f2c86d;display:block;font-size:17px}
 #wl-iris-dialog .iris-visual small{color:#e2e9f4}
 #wl-iris-dialog input{box-sizing:border-box;width:100%;min-height:44px;padding:10px;border:1px solid #b9c5d8;border-radius:10px;background:white;color:#15233b;font:inherit;font-size:16px}
 #wl-iris-dialog .iris-choice:disabled{opacity:.65;cursor:wait}
 #wl-iris-dialog .iris-character{aspect-ratio:1}
 @keyframes iris-visual-arrival{from{opacity:.70}to{opacity:1}}
 #wl-iris-dialog .iris-character.iris-arrival{animation:iris-visual-arrival 180ms ease-out both}
 @media(prefers-reduced-motion:reduce){#wl-iris-dialog .iris-character.iris-arrival{animation:none}}
 @media(max-width:600px){#wl-iris-dialog{width:calc(100vw - 16px);max-height:calc(100dvh - 24px - env(safe-area-inset-top,0px) - env(safe-area-inset-bottom,0px));overscroll-behavior:contain}#wl-iris-dialog .iris-body{padding:12px;gap:9px}#wl-iris-dialog .iris-head{padding:10px 12px}#wl-iris-launch{max-width:calc(100vw - 24px)}}
 @media(max-height:460px){#wl-iris-dialog .iris-visual{grid-template-columns:64px minmax(0,1fr)}#wl-iris-dialog .iris-character{width:64px;height:64px}}
 @media(max-width:360px){#wl-iris-dialog .iris-visual{grid-template-columns:84px minmax(0,1fr)}#wl-iris-dialog .iris-character{width:84px;height:84px}}
 #wl-iris-launch[hidden]{display:none!important}
 #wl-iris-launch .iris-mark{width:29px;height:29px;display:grid;place-items:center;border-radius:50%;background:#f2c86d;color:#14213d;font-size:16px}
 #wl-iris-dialog{width:min(420px,calc(100vw - 24px));max-height:min(78vh,640px);max-height:min(78dvh,640px);margin:auto;border:1px solid #caa34f;border-radius:18px;padding:0;background:#f7f9fd;color:#15233b;box-shadow:0 18px 60px #0006;font:15px/1.45 system-ui;overflow:auto}
 #wl-iris-dialog::backdrop{background:#0007}
 #wl-iris-dialog .iris-head{display:flex;align-items:center;gap:10px;position:sticky;top:0;padding:13px 15px;background:#0a1a39;color:white;z-index:1}
 #wl-iris-dialog .iris-logo{width:40px;height:40px;object-fit:contain;background:white;border-radius:8px;padding:3px}
 #wl-iris-dialog .iris-head strong{display:block;color:#f2c86d}
 #wl-iris-dialog .iris-head small{color:#d8e0ee}
 #wl-iris-dialog .iris-close{margin-left:auto;border:1px solid #8492ae;background:transparent;color:white;border-radius:9px;width:40px;height:40px;font-size:22px;cursor:pointer}
 #wl-iris-dialog .iris-body{padding:15px;display:grid;gap:11px}
 #wl-iris-dialog .iris-reply{margin:0;padding:12px;border:1px solid #dbe2ee;border-radius:12px;background:white;color:#15233b;white-space:pre-wrap}
 #wl-iris-dialog .iris-options{display:grid;gap:8px}
 #wl-iris-dialog .iris-choice{min-height:44px;padding:10px 12px;border:1px solid #b9c5d8;border-radius:10px;text-align:left;background:white;color:#15233b;font-weight:650;font-size:14px;cursor:pointer;text-decoration:none}
 #wl-iris-dialog .iris-choice:hover{border-color:#b58a39;background:#fff8e6}
 #wl-iris-dialog .iris-choice:focus-visible,#wl-iris-dialog .iris-close:focus-visible,#wl-iris-launch:focus-visible{outline:3px solid #e0ab38;outline-offset:2px}
 #wl-iris-dialog .iris-note{font-size:11px;color:#53637b;margin:0}
 #wl-iris-dialog .iris-voice-tools{display:flex;flex-wrap:wrap;gap:6px}
 #wl-iris-dialog .iris-voice-tools button{flex:1 1 125px;text-align:center;font-size:13px}
 #wl-iris-dialog .iris-voice-tools button[aria-pressed=true]{background:#122542;color:#fff;border-color:#caa34f}
 .wl-iris-guided{outline:3px solid #caa34f!important;outline-offset:5px;scroll-margin-top:108px}
 #wl-iris-guide{position:fixed;right:12px;bottom:calc(78px + env(safe-area-inset-bottom,0px));z-index:1102;width:min(335px,calc(100vw - 24px));box-sizing:border-box;background:#0a1a39;color:white;border:1px solid #caa34f;border-radius:14px;padding:12px;display:flex;align-items:center;gap:10px;box-shadow:0 8px 24px #0004;font:14px/1.4 system-ui}
 #wl-iris-guide img{width:58px;height:58px;object-fit:contain;flex:none}
 #wl-iris-guide strong{color:#f2c86d}#wl-iris-guide p{margin:4px 0}
 #wl-iris-guide button{min-height:44px;min-width:44px;background:transparent;color:#fff;border:1px solid #8492ae;border-radius:8px;cursor:pointer;font-size:18px}
 #wl-iris-dialog .iris-voice-tools [hidden]{display:none!important}
 #wl-iris-launch .iris-launch-label{max-width:210px;overflow-wrap:anywhere}
 #wl-iris-launch[data-suggestion] .iris-launch-label small{color:#fff0c5;font-size:11px;line-height:1.25}
 #wl-iris-dialog .iris-preferences{font-size:12px;background:transparent;border:0;text-decoration:underline;color:#435675;min-height:36px;cursor:pointer;text-align:left}
 #wl-iris-inline-help{border:1px solid #caa34f;border-radius:12px;background:#f8fafc;color:#182943;padding:10px 14px;margin:0 0 14px;font:14px/1.45 system-ui}
 #wl-iris-inline-help summary{min-height:36px;cursor:pointer;font-weight:700;display:flex;align-items:center;gap:8px}
 #wl-iris-inline-help summary img{width:34px;height:34px;border-radius:50%;object-fit:cover;background:#122542}
 #wl-iris-inline-help p{margin:8px 0}#wl-iris-inline-help ul{margin:8px 0;padding-left:20px;list-style:disc}
 #wl-iris-inline-help[hidden]{display:none!important}
 .iris-event-feedback{position:fixed;right:12px;bottom:calc(76px + env(safe-area-inset-bottom,0px));z-index:1101;display:flex;align-items:center;gap:10px;width:min(350px,calc(100vw - 24px));box-sizing:border-box;border:1px solid #caa34f;border-radius:16px;padding:10px;background:#0a1a39;color:white;box-shadow:0 8px 24px #0004;font:14px/1.35 system-ui}
 .iris-event-feedback img{width:72px;height:72px;object-fit:contain;flex:none}
 .iris-event-feedback strong{color:#f2c86d}.iris-event-feedback p{margin:4px 0 0}
 .iris-event-feedback button{align-self:flex-start;flex:none;background:transparent;color:white;border:1px solid #8492ae;border-radius:8px;width:44px;height:44px;font-size:22px;cursor:pointer}
 @media(min-width:800px){#wl-iris-launch{bottom:24px;right:24px}}
 @media(prefers-reduced-motion:reduce){#wl-iris-dialog *{scroll-behavior:auto!important}}
 `;document.head.append(style);
 const launch=element("button",null);launch.id="wl-iris-launch";launch.type="button";launch.setAttribute("aria-haspopup","dialog");launch.setAttribute("aria-controls","wl-iris-dialog");
 const avatar=element("img","iris-avatar");avatar.alt="";avatar.src=asset("avatar");avatar.onerror=()=>{avatar.hidden=true;};const launchLabel=element("span","iris-launch-label"),launchHint=element("small",null,"Asistente virtual");launchLabel.append(element("span",null,"Consultá a IRIS"),launchHint);launch.append(avatar,launchLabel);
 const dialog=element("dialog");dialog.id="wl-iris-dialog";dialog.setAttribute("aria-labelledby","wl-iris-title");
 if(typeof dialog.showModal!=="function")return;
 const head=element("header","iris-head"),brand=element("div"),title=element("strong",null,"IRIS · "+profile.name);title.id="wl-iris-title";
 const logo=element("img","iris-logo");logo.alt="";logo.hidden=true;const source=window.tenantConfigGlobal.logo_url;
 if(typeof source==="string"){try{const u=new URL(source,location.href);if(u.protocol==="https:"){logo.src=u.href;logo.hidden=false;logo.onerror=()=>logo.hidden=true;}}catch{}}
 brand.append(title,element("small",null,"Orientación automatizada"));
 const close=element("button","iris-close","×");close.type="button";close.setAttribute("aria-label","Cerrar orientación");head.append(logo,brand,close);
 const body=element("div","iris-body"),reply=element("p","iris-reply"),options=element("div","iris-options"),contextHint=element("p","iris-note","Nueva orientación");
 reply.setAttribute("role","status");reply.setAttribute("aria-live","polite");options.setAttribute("aria-label","Opciones de consulta");
 const question=element("form"),field=element("input"),ask=element("button","iris-choice","Consultar");field.type="text";field.maxLength=160;field.placeholder="Ej.: cuánto cuesta matricularme";field.setAttribute("aria-label","Consulta de orientación");ask.type="submit";question.append(field,ask);question.style.display="grid";question.style.gap="8px";
 const visual=element("div","iris-visual"),character=element("img","iris-character"),visualText=element("div"),visualStatus=element("small",null,"Disponible para orientarte");
 character.alt="";character.decoding="async";visualText.append(element("strong",null,"Soy IRIS"),visualStatus);visual.append(character,visualText);
 const motion=window.matchMedia("(prefers-reduced-motion: reduce)");let visualState="reposo",visualTimer=0;
 const labels={bienvenida:"¡Bienvenido al registro!",reposo:"Disponible para orientarte",escuchando:"Te leo",pensando:"Procesando tu consulta",respondiendo:"Te cuento",orientando:"Te muestro cómo continuar",credencial:"Credenciales verificables",documentacion:"Orientación documental",invitando:"Conocé nuestras opciones",celebrando:"Solicitud recibida",preocupacion:"Estoy para ayudarte",despedida:"Hasta pronto",confirmacion:"De acuerdo",advertencia:"Revisá la información",agradecimiento:"Gracias por tu consulta"};
 function refreshVisual(){const url=asset(motion.matches||document.hidden?"avatar":visualState);character.hidden=false;if(character.src!==url){character.classList.remove("iris-arrival");character.src=url;}}
 function setVisual(state,settle=0){state=reactionFor(state,!profile.neutral);clearTimeout(visualTimer);visualTimer=0;visualState=state;visualStatus.textContent=labels[state];refreshVisual();if(settle)visualTimer=setTimeout(()=>setVisual("reposo"),settle);}
 character.onload=()=>{if(!motion.matches&&!document.hidden){character.classList.remove("iris-arrival");void character.offsetWidth;character.classList.add("iris-arrival");}};
 character.onerror=()=>{if(character.src!==asset("avatar")){character.classList.remove("iris-arrival");character.src=asset("avatar");}else character.hidden=true;};motion.addEventListener?.("change",()=>{if(dialog.open)refreshVisual();});document.addEventListener("visibilitychange",()=>{if(dialog.open)refreshVisual();});
 field.addEventListener("input",()=>{stopSpeech();setVisual(field.value.trim()?"escuchando":"reposo");});
 const voiceTools=element("div","iris-voice-tools"),mic=element("button","iris-choice","🎙 Hablar"),voice=element("button","iris-choice","🔈 Activar voz"),repeat=element("button","iris-choice","Escuchar respuesta"),voiceStatus=element("p","iris-note");
 for(const b of [mic,voice,repeat])b.type="button";
 mic.setAttribute("aria-pressed","false");voice.setAttribute("aria-pressed","false");voiceStatus.setAttribute("role","status");voiceTools.append(mic,voice,repeat);
 const suggestionPreference=element("button","iris-preferences","Desactivar sugerencias de IRIS");suggestionPreference.type="button";suggestionPreference.setAttribute("aria-pressed","false");suggestionPreference.hidden=!settings.proactive||settings.max_suggestions===0;
 body.append(visual,contextHint,reply,voiceTools,voiceStatus,question,options,suggestionPreference,element("p","iris-note","Asistente automatizado. Recuerda únicamente el tema y la categoría consultada mientras esta página esté abierta. No conserva mensajes ni solicita datos personales. Podés reiniciar la orientación en cualquier momento."));
 dialog.append(head,body);document.body.append(launch,dialog);
 let currentCategory="",context="general",queryTimer=0,closeTimer=0,session=freshSession();
 const Recognition=window.SpeechRecognition||window.webkitSpeechRecognition;
 const synthesis=window.speechSynthesis;
 const canListen=settings.voice_available&&!!Recognition&&window.isSecureContext;
 const canSpeak=settings.voice_available&&!!synthesis&&typeof window.SpeechSynthesisUtterance==="function";
 let recognition=null,listening=false,voiceEnabled=false,speechGeneration=0,utterance=null;
 mic.hidden=!canListen;voice.hidden=!canSpeak;repeat.hidden=!canSpeak;
 voiceStatus.textContent=!settings.voice_available?"La orientación está disponible por escrito.":canListen?"El micrófono es opcional. El navegador puede procesar el audio en línea. No dictes datos personales.":"Podés escribir tu consulta. El micrófono no está disponible en este navegador.";
 function stopListening(){
  const active=recognition;recognition=null;listening=false;mic.setAttribute("aria-pressed","false");mic.textContent="🎙 Hablar";
  if(active)try{active.abort();}catch{}
 }
 function stopSpeech(){
  speechGeneration++;if(utterance&&canSpeak)try{synthesis.cancel();}catch{}
  utterance=null;
 }
 function speakResponse(text,state="respondiendo",manual=false){
  if(!canSpeak||(!voiceEnabled&&!manual)||!dialog.open||document.hidden)return;
  stopListening();stopSpeech();const token=speechGeneration;
  const u=new SpeechSynthesisUtterance(spokenText(text));utterance=u;
  const selected=preferredVoice(synthesis.getVoices());if(selected)u.voice=selected;
  u.lang=selected?.lang||"es-AR";u.rate=.96;u.pitch=1.02;
  u.onstart=()=>{if(token===speechGeneration&&dialog.open&&!document.hidden)setVisual("respondiendo");};
  u.onend=()=>{if(token===speechGeneration){utterance=null;if(dialog.open)setVisual("reposo");}};
  u.onerror=()=>{if(token===speechGeneration){utterance=null;voiceStatus.textContent="No se pudo reproducir la voz. La respuesta sigue disponible por escrito.";if(dialog.open)setVisual("reposo");}};
  try{synthesis.speak(u);}catch{utterance=null;voiceStatus.textContent="La voz no está disponible en este dispositivo.";if(dialog.open)setVisual(state,4200);}
 }
 voice.addEventListener("click",()=>{voiceEnabled=!voiceEnabled;voice.setAttribute("aria-pressed",String(voiceEnabled));voice.textContent=voiceEnabled?"🔇 Silenciar voz":"🔈 Activar voz";if(voiceEnabled)speakResponse(reply.textContent,visualState,true);else{stopSpeech();setVisual("reposo");}});
 repeat.addEventListener("click",()=>speakResponse(reply.textContent,visualState,true));
 mic.addEventListener("click",()=>{
  if(!canListen||!dialog.open||queryTimer||closeTimer)return;
  if(listening){stopListening();setVisual("reposo");voiceStatus.textContent="Micrófono detenido.";return;}
  if(!window.confirm("El reconocimiento de voz puede enviar audio al servicio de tu navegador. No dictes DNI, contraseñas ni otros datos personales. ¿Querés activar el micrófono para esta consulta?"))return;
  stopSpeech();stopListening();
  let rec;try{rec=new Recognition();}catch{voiceStatus.textContent="No se pudo iniciar el micrófono. Escribí tu consulta.";return;}
  recognition=rec;rec.lang="es-AR";rec.continuous=false;rec.interimResults=false;rec.maxAlternatives=1;
  listening=true;mic.textContent="Detener micrófono";mic.setAttribute("aria-pressed","true");setVisual("escuchando");voiceStatus.textContent="Escuchando…";
  rec.onresult=e=>{if(recognition!==rec||!dialog.open)return;const transcript=e.results?.[0]?.[0]?.transcript;if(typeof transcript==="string"){field.value=transcript.slice(0,160);voiceStatus.textContent="Revisá el texto reconocido y presioná Consultar.";field.focus();}};
  rec.onerror=e=>{if(recognition!==rec)return;voiceStatus.textContent=e.error==="not-allowed"?"Permiso de micrófono no concedido. Podés escribir tu consulta.":"No se pudo reconocer la voz. Podés intentar nuevamente o escribir.";};
  rec.onend=()=>{if(recognition!==rec)return;recognition=null;listening=false;mic.textContent="🎙 Hablar";mic.setAttribute("aria-pressed","false");if(dialog.open)setVisual(field.value.trim()?"escuchando":"reposo");if(voiceStatus.textContent==="Escuchando…")voiceStatus.textContent="Micrófono detenido.";};
  try{rec.start();}catch{stopListening();setVisual("reposo");voiceStatus.textContent="No se pudo iniciar el reconocimiento. Usá el texto.";}
 });
 document.addEventListener("visibilitychange",()=>{if(document.hidden){stopListening();stopSpeech();if(dialog.open&&!queryTimer&&!closeTimer)setVisual(field.value.trim()?"escuchando":"reposo");}});
 window.addEventListener("pagehide",()=>{stopListening();stopSpeech();});
 function cancelQuery(){clearTimeout(queryTimer);queryTimer=0;ask.disabled=false;field.readOnly=false;}
 function closeDialog(){stopListening();stopSpeech();cancelQuery();clearTimeout(closeTimer);closeTimer=0;if(dialog.open)dialog.close();}
 let guideTimer=0,guideTarget=null,guideFrame=0;
 function clearGuide(){cancelAnimationFrame(guideFrame);clearTimeout(guideTimer);guideTarget?.classList.remove("wl-iris-guided");guideTarget=null;document.getElementById("wl-iris-guide")?.remove();}
 function navigate(id,selector){
  if(!document.getElementById(id)){render("human");return;}
  const guideKey=selector?selector.slice(1):id;
  const guide=guidanceTargets[guideKey]||guidanceTargets[id];
  const guideText=!profile.remaep&&id==="seccion-tracking"?"Consultá las opciones oficiales de seguimiento de tu registro.":guide?.text;
  closeDialog();clearGuide();window.switchSection(id);
  if(!guide)return;
  guideFrame=requestAnimationFrame(()=>{
   const target=document.querySelector(guide.target)||document.getElementById(id);
   if(!target||!target.closest(".page-section.active-section"))return;
   guideTarget=target;target.classList.add("wl-iris-guided");
   target.scrollIntoView({block:"start",behavior:"auto"});
   const box=element("div");box.id="wl-iris-guide";box.setAttribute("role","status");
   const image=element("img");image.alt="";image.src=asset(motion.matches?"avatar":"orientando");image.onerror=()=>{image.hidden=true;};
   const content=element("div");content.append(element("strong",null,"IRIS"),element("p",null,guideText));
   const dismiss=element("button",null,"×");dismiss.type="button";dismiss.setAttribute("aria-label","Cerrar guía de IRIS");dismiss.addEventListener("click",clearGuide);
   box.append(image,content,dismiss);document.body.append(box);guideTimer=setTimeout(clearGuide,12000);
  });
 }
 function orientation(key){if(!profile.remaep)return null;const u=new URL("/interes-remaep.html",location.origin);if(categories[key])u.searchParams.set("campaign",key);u.hash="intake";return u.href;}
 // Only coarse allowlisted events, no text, contact details or identifiers.
 const handoffs={enroll:0,institution:0};
 function signal(target){if(profile.remaep&&eligible()&&!special())window.dispatchEvent(new CustomEvent("wl:iris-analytics",{detail:{target}}));}
 function recordHandoff(kind){handoffs[kind]=Date.now();signal("handoff-"+kind);}
 function recentHandoff(kind){const time=handoffs[kind];handoffs[kind]=0;return time>0&&Date.now()-time<1800000;}
 function action(key){
  if(!profile.remaep&&["institution-form","institution-program"].includes(key)){render("human");return;}
  if(key==="categories-route"){navigate("seccion-categorias");return;}
  if(key==="institutional-route"){navigate("seccion-institucional");return;}
  if(key==="tracking-route"){navigate("seccion-tracking");return;}
  if(key==="fees-route"){navigate("seccion-inicio","#seccion-aranceles");return;}
  if(key==="enroll"){recordHandoff("enroll");navigate("seccion-inscripcion");return;}
  if(key==="verify-route"){navigate("seccion-verificacion");return;}
  if(key==="institution-form"){recordHandoff("institution");navigate("seccion-convenios-b2b","#wl-institute-interest");return;}
  if(key==="institution-program"){navigate("seccion-convenios-b2b");return;}
  if(key==="whatsapp"){return;}
  render(key);
 }

 question.addEventListener("submit",e=>{
  e.preventDefault();if(queryTimer||closeTimer)return;stopListening();stopSpeech();
  const q=field.value.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim();if(!q)return;
  field.value="";ask.disabled=true;field.readOnly=true;setVisual("pensando");reply.textContent="Estoy buscando la orientación adecuada…";options.replaceChildren();
  // Brief visual transition for the local rules, not a remote AI request.
  queryTimer=setTimeout(()=>{cancelQuery();if(!dialog.open)return;const key=resolveContext(q,session);signal(key==="unrecognized"?"query-unrecognized":"query-recognized");session=prepareContext(q,session,key);render(key);},motion.matches?0:350);
 });
 function render(key){
  cancelQuery();stopListening();stopSpeech();
  session=advanceSession(session,key);
  currentCategory=session.category;context=session.audience;
  const item=engine.answer(key,session,publishedKnowledge());
  contextHint.textContent=session.topic==="home"?"Nueva orientación":session.audience==="institucional"?"Orientación a capacitadores":currentCategory?"Consulta de categoría "+currentCategory.toUpperCase():"Orientación en curso";
  reply.textContent=item.text;options.replaceChildren();
  const state=key==="affirm"?"confirmacion":key==="farewell"?"agradecimiento":["privacy","private-input","replacement","payment","price-objection","institution-price-objection"].includes(key)?"advertencia":key==="home"?"bienvenida":key==="institution"||key==="instructor"?"invitando":key==="verify"||key==="benefits"?"credencial":categories[key]||key==="individual"||key==="requirements"?"documentacion":["fees","individual-fees","institution-fees","renewal-fees","tracking","next-steps","institution-requirements","resume","payment-methods","institution-payment-methods","individual-payment-methods","modality"].includes(key)?"orientando":key==="unrecognized"?"preocupacion":"respondiendo";
  setVisual(state,4200);if(dialog.open)speakResponse(reply.textContent,state);
  for(const [id,originalLabel] of item.choices){
   const label=categories[id]?categoryLabel(id):originalLabel;
   if(!profile.remaep&&(id==="orientation"||id.startsWith("orientation-")||["institution-form","institution-program"].includes(id))){const contact=element("button","iris-choice","Consultar al equipo del registro");contact.type="button";contact.addEventListener("click",()=>render("human"));if(!options.querySelector("[data-iris-contact]")){contact.dataset.irisContact="1";options.append(contact);}continue;}
   let b;
   if(id==="orientation"||id.startsWith("orientation-")||id==="whatsapp"){
    b=element("a","iris-choice",label);
    if(id==="whatsapp"){const msg=context==="institucional"?"Hola, consulté a IRIS en "+profile.name+" y quisiera información institucional.":"Hola, consulté a IRIS en "+profile.name+" y quisiera orientación"+(currentCategory?" sobre la categoría "+currentCategory.toUpperCase():"")+".";
     const configured=contactHref("float-wpp");let contact=null;try{if(configured&&configured!=="#"){const u=new URL(configured,location.href);if(u.protocol==="https:"&&["wa.me","api.whatsapp.com","web.whatsapp.com"].includes(u.hostname)){u.searchParams.set("text",msg);contact=u.href;}}}catch{}
     if(!contact)continue;else{b.href=contact;b.target="_blank";b.rel="noopener noreferrer";}
    }else b.href=orientation(id.startsWith("orientation-")?id.slice(12):currentCategory);
    b.addEventListener("click",e=>{if(e.isTrusted)signal(id==="whatsapp"?"handoff-whatsapp":"handoff-orientation");});
   }else{b=element("button","iris-choice",label);b.type="button";b.addEventListener("click",()=>action(id));}
   options.append(b);
  }
  if(key==="human"){for(const [id,label] of [["float-mail","Enviar correo electrónico"],["float-fb","Visitar Facebook"],["float-ig","Visitar Instagram"]]){const href=contactHref(id);if(!href)continue;try{const u=new URL(href,location.href);if(!["https:","mailto:"].includes(u.protocol))continue;const link=element("a","iris-choice",label);link.href=u.href;if(u.protocol==="https:"){link.target="_blank";link.rel="noopener noreferrer";}options.append(link);}catch{}}}
  if(key!=="home"){const back=element("button","iris-choice","Nueva consulta · borrar contexto");back.type="button";back.addEventListener("click",()=>render("home"));options.append(back);}
 }
 // Proactive guidance is local, bounded and never opens the assistant or speaks automatically.
 let suggestedTopic=null,pendingTopic=null,suggestionTimer=0,suggestionFrame=0,suggestionCount=0,suggestionsDisabled=false;
 const shownTopics=new Set();
 function resetSuggestion(){suggestedTopic=null;launch.removeAttribute("data-suggestion");launchHint.textContent="Asistente virtual";}
 function cancelSuggestion(){clearTimeout(suggestionTimer);suggestionTimer=0;pendingTopic=null;resetSuggestion();}
 function suggestionAllowed(keepVisible=false){
  const count=suggestionCount-(keepVisible&&suggestedTopic?1:0);
  if(!settings.proactive||settings.max_suggestions===0||count>=settings.max_suggestions)return false;
  const editing=document.activeElement?.matches?.("input,textarea,select,[contenteditable=true]")||false;
  return canSuggest({eligible:eligible(),special:special(),hidden:launch.hidden,dialogOpen:dialog.open,documentHidden:document.hidden,editing,guiding:!!guideTarget||!!document.getElementById("wl-iris-feedback")||!!document.getElementById("mobile-menu")?.classList.contains("open")||!!document.querySelector("dialog[open]")||document.documentElement.classList.contains("wl-demo-doc-visible"),disabled:suggestionsDisabled,count});
 }
 function visibleTopic(){
  const h=window.innerHeight||document.documentElement.clientHeight;
  const candidates=[];
  for(const [key,item] of Object.entries(proactiveTopics)){
   if(!profile.remaep&&key==="institution")continue;
   let height=0,active=false;
   for(const node of document.querySelectorAll(item.target)){
    if(!node.closest(".page-section.active-section"))continue;
    const rect=node.getBoundingClientRect();
    if(rect.width<=0||rect.height<=0)continue;
    const overlap=Math.max(0,Math.min(h,rect.bottom)-Math.max(0,rect.top));
    height=Math.max(height,overlap);active=true;
   }
   if(active)candidates.push({key,height,active});
  }
  return pickSuggestion(candidates,h);
 }
 function evaluateSuggestion(){
  suggestionFrame=0;
  if(!suggestionAllowed(true)){cancelSuggestion();return;}
  const key=visibleTopic();
  if(suggestedTopic===key&&key)return;
  if(suggestedTopic)resetSuggestion();
  if(pendingTopic===key&&key)return;
  clearTimeout(suggestionTimer);suggestionTimer=0;pendingTopic=null;
  if(!suggestionAllowed()||!key||shownTopics.has(key))return;
  pendingTopic=key;
  suggestionTimer=setTimeout(()=>{
   suggestionTimer=0;pendingTopic=null;
   if(!suggestionAllowed()||visibleTopic()!==key||shownTopics.has(key))return;
   shownTopics.add(key);suggestionCount++;suggestedTopic=key;signal("suggestion-"+key);
   launch.dataset.suggestion=key;launchHint.textContent=proactiveTopics[key].label;
  },settings.dwell_seconds*1000);
 }
 function scheduleSuggestion(){if(!suggestionFrame)suggestionFrame=requestAnimationFrame(evaluateSuggestion);}
 suggestionPreference.addEventListener("click",()=>{
  suggestionsDisabled=!suggestionsDisabled;suggestionPreference.setAttribute("aria-pressed",String(suggestionsDisabled));
  suggestionPreference.textContent=suggestionsDisabled?"Activar sugerencias de IRIS":"Desactivar sugerencias de IRIS";
  cancelSuggestion();
 });
 function mountFormHelp(){
  const form=document.getElementById("form-inscripcion");if(!form||document.getElementById("wl-iris-inline-help"))return;
  const help=element("details");help.id="wl-iris-inline-help";
  const summary=element("summary"),image=element("img");image.alt="";image.src=asset("avatar");image.onerror=()=>{image.hidden=true;};
  summary.append(image,element("span",null,"¿Necesitás ayuda con la inscripción? IRIS"));
  const desc=element("div");
  help.addEventListener("toggle",()=>{
   if(!help.open)return;desc.replaceChildren();
   desc.append(element("p",null,"Revisá las categorías oficiales antes de elegir. La categoría definitiva se determina mediante evaluación documental."));
   const files=publishedRequirements();
   if(files.length){desc.append(element("p",null,"Archivos que solicita el formulario:"));const ul=element("ul");for(const file of files)ul.append(element("li",null,file));desc.append(ul);}
   desc.append(element("p",null,"Completá los pasos del formulario y revisá la información antes de enviarla. No necesitás compartir documentación con IRIS."));
  });
  help.append(summary,desc);help.hidden=special();form.before(help);
 }
 mountFormHelp();
 window.addEventListener("scroll",scheduleSuggestion,{passive:true});
 window.addEventListener("resize",scheduleSuggestion,{passive:true});
 document.addEventListener("focusin",scheduleSuggestion);
 document.addEventListener("focusout",scheduleSuggestion);
 document.addEventListener("visibilitychange",scheduleSuggestion);
 window.addEventListener("pagehide",()=>{cancelAnimationFrame(suggestionFrame);cancelSuggestion();});
 function visibility(){if(!eligible()){session=freshSession();currentCategory="";context="general";clearGuide();clearFeedback();}const active=document.querySelector(".page-section.active-section")?.id;launch.hidden=!eligible()||special()||["seccion-inscripcion","seccion-portafolio","seccion-tracking"].includes(active);document.documentElement.classList.toggle("wl-iris-contact-active",!launch.hidden);if(launch.hidden)closeDialog();const help=document.getElementById("wl-iris-inline-help");if(help){help.hidden=special()||!eligible();if(help.hidden)help.open=false;}scheduleSuggestion();}
 launch.addEventListener("click",()=>{if(!eligible()||special()||launch.hidden)return;const topic=suggestedTopic;signal("open");cancelSuggestion();render(topic|| (session.topic==="home"?"home":"resume"));dialog.showModal();close.focus();if(voiceEnabled)speakResponse(reply.textContent,visualState);});
 close.addEventListener("click",()=>{
  if(closeTimer)return;stopListening();stopSpeech();cancelQuery();setVisual("despedida");reply.textContent="¡Hasta pronto! Estoy disponible cuando me necesites.";options.replaceChildren();closeTimer=setTimeout(()=>{closeTimer=0;closeDialog();},motion.matches?0:850);
 });
 dialog.addEventListener("close",()=>{stopListening();stopSpeech();cancelQuery();clearTimeout(closeTimer);closeTimer=0;clearTimeout(visualTimer);visualTimer=0;character.classList.remove("iris-arrival");character.removeAttribute("src");visualState="reposo";visualStatus.textContent=labels.reposo;field.value="";if(!launch.hidden)launch.focus({preventScroll:true});scheduleSuggestion();});
 // Transaction feedback is inline, never an obstructive modal or a new write.
 let feedbackTimer=0;
 function clearFeedback(){clearTimeout(feedbackTimer);document.getElementById("wl-iris-feedback")?.remove();}
 function showFeedback(state,message,sectionId){
  if(!eligible()||special()||(!profile.remaep&&sectionId==="seccion-convenios-b2b"))return;
  const section=document.getElementById(sectionId);if(!section||!section.closest(".page-section.active-section"))return;
  clearFeedback();
  const box=element("div","iris-event-feedback");box.id="wl-iris-feedback";box.dataset.section=sectionId;box.setAttribute("role","status");
  const image=element("img");image.alt="";image.src=asset(motion.matches?"avatar":state);image.onerror=()=>{if(image.src!==asset("avatar"))image.src=asset("avatar");else image.hidden=true;};
  const content=element("div");content.append(element("strong",null,"IRIS · "+profile.name),element("p",null,message));
  const dismiss=element("button",null,"×");dismiss.type="button";dismiss.setAttribute("aria-label","Cerrar aviso de IRIS");dismiss.addEventListener("click",clearFeedback);
  box.append(image,content,dismiss);document.body.append(box);feedbackTimer=setTimeout(clearFeedback,12000);
 }
 window.addEventListener("wl-enrollment-complete",()=>{if(recentHandoff("enroll"))signal("accepted-enrollment");showFeedback("celebrando","¡Recibimos tu expediente! Queda pendiente la revisión documental.","seccion-inscripcion");});
 window.addEventListener("wl-enrollment-error",()=>showFeedback("preocupacion","No se pudo completar el envío. Revisá el aviso del formulario e intentá nuevamente.","seccion-inscripcion"));
 window.addEventListener("wl:institution-lead-accepted",()=>{if(recentHandoff("institution"))signal("accepted-institution");showFeedback("celebrando","¡Recibimos tu consulta institucional! El equipo podrá contactarte.","seccion-convenios-b2b");});
 window.addEventListener("wl:service-change",clearFeedback);
 const legacyButton=document.querySelector("#floatingMenu .main-float");legacyButton?.addEventListener("click",e=>{if(!launch.hidden){e.preventDefault();e.stopImmediatePropagation();launch.click();}},true);
 window.addEventListener("wl:service-change",visibility);window.addEventListener("popstate",visibility);window.addEventListener("hashchange",visibility);
 // Section switches are not guaranteed to emit a custom event in every white-label tenant.
 const observer=new MutationObserver(()=>{visibility();if(guideTarget&&!guideTarget.closest(".page-section.active-section"))clearGuide();const feedback=document.getElementById("wl-iris-feedback");if(feedback&&!document.getElementById(feedback.dataset.section)?.closest(".page-section.active-section"))clearFeedback();});for(const section of document.querySelectorAll(".page-section"))observer.observe(section,{attributes:true,attributeFilter:["class"]});
 visibility();
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();