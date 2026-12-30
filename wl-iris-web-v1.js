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
 field.addEventListener("input",()=>{voiceController?.stop();setVisual(field.value.trim()?"escuchando":"reposo");});
 const voiceTools=element("div","iris-voice-tools"),mic=element("button","iris-choice","🎙 Hablar"),voiceStatus=element("p","iris-note");
 mic.type="button";mic.setAttribute("aria-pressed","false");voiceStatus.setAttribute("role","status");voiceTools.append(mic);
 const suggestionPreference=element("button","iris-preferences","Desactivar sugerencias de IRIS");suggestionPreference.type="button";suggestionPreference.setAttribute("aria-pressed","false");suggestionPreference.hidden=!settings.proactive||settings.max_suggestions===0;
 body.append(visual,contextHint,reply,voiceTools,voiceStatus,question,options,suggestionPreference,element("p","iris-note","Asistente automatizado. Recuerda únicamente el tema y la categoría consultada mientras esta página esté abierta. No conserva mensajes ni solicita datos personales. Podés reiniciar la orientación en cualquier momento."));
 dialog.append(head,body);document.body.append(launch,dialog);
 let currentCategory="",context="general",queryTimer=0,closeTimer=0,session=freshSession();
 const voiceController=globalThis.IRISVoice?.create({
 enabled:settings.voice_available,
 isActive:()=>dialog.open&&!closeTimer,
 onState:({active,state,message})=>{mic.textContent=active?"Volver a escribir":"🎙 Hablar";mic.setAttribute("aria-pressed",String(active));voiceStatus.textContent=message;if(state==="listening")setVisual("escuchando");else if(state==="speaking")setVisual("respondiendo");else if(state==="thinking")setVisual("pensando");else if(state==="idle"||state==="waiting")setVisual("reposo");},
 onTranscript:text=>submitQuery(text,true)
 });
 mic.hidden=!voiceController?.available;
 voiceStatus.textContent=voiceController?.available?"Elegí Hablar para conversar ida y vuelta, o escribí tu consulta.":"La orientación escrita está disponible. La conversación por voz requiere un navegador compatible.";
 function stopListening(){voiceController?.pause();}
 function stopSpeech(){voiceController?.pause();}
 function speakResponse(text){voiceController?.speak(text);}
 mic.addEventListener("click",()=>{if(!voiceController?.available||!dialog.open)return;if(voiceController.isActive()){voiceController.stop();return;}if(queryTimer||closeTimer)return;if(!window.confirm("El navegador puede procesar audio y texto mediante sus servicios de voz. No compartas DNI, contraseñas ni datos personales. IRIS volverá a escuchar después de responder, hasta que elijas Volver a escribir o cierres el chat. ¿Iniciar conversación?"))return;voiceController.start();});
 document.addEventListener("visibilitychange",()=>{if(document.hidden)voiceController?.stop();});
 window.addEventListener("pagehide",()=>voiceController?.stop());
 function cancelQuery(){clearTimeout(queryTimer);queryTimer=0;ask.disabled=false;field.readOnly=false;}
 function closeDialog(){voiceController?.stop();cancelQuery();clearTimeout(closeTimer);closeTimer=0;if(dialog.open)dialog.close();}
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

 function submitQuery(raw,fromVoice=false){
  if(queryTimer||closeTimer||!dialog.open)return;if(!fromVoice)voiceController?.stop();else voiceController?.pause();
  const q=String(raw).normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim();if(!q)return;
  if(/como sigo|que hago ahora|siguiente paso/.test(q)){field.value="";reply.textContent=dialog.irisGuide();setVisual("orientando",2500);if(fromVoice)speakResponse(reply.textContent);return}
  field.value="";ask.disabled=true;field.readOnly=true;setVisual("pensando");reply.textContent="Estoy buscando la orientación adecuada…";options.replaceChildren();
  queryTimer=setTimeout(()=>{cancelQuery();if(!dialog.open)return;const key=resolveContext(q,session);signal(key==="unrecognized"?"query-unrecognized":"query-recognized");session=prepareContext(q,session,key);render(key);},motion.matches?0:350);
 }
 question.addEventListener("submit",e=>{e.preventDefault();submitQuery(field.value,false);});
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
 function visibility(){if(!eligible()){session=freshSession();currentCategory="";context="general";clearGuide();clearFeedback();}const active=document.querySelector(".page-section.active-section")?.id;launch.hidden=!eligible()||special();document.documentElement.classList.toggle("wl-iris-contact-active",!launch.hidden);if(launch.hidden)closeDialog();const help=document.getElementById("wl-iris-inline-help");if(help){help.hidden=special()||!eligible();if(help.hidden)help.open=false;}scheduleSuggestion();}
 launch.addEventListener("click",()=>{if(!eligible()||special()||launch.hidden)return;const topic=suggestedTopic;signal("open");cancelSuggestion();render(topic|| (session.topic==="home"?"home":"resume"));dialog.showModal();close.focus();});
 close.addEventListener("click",()=>{
  if(closeTimer)return;voiceController?.stop();cancelQuery();setVisual("despedida");reply.textContent="¡Hasta pronto! Estoy disponible cuando me necesites.";options.replaceChildren();closeTimer=setTimeout(()=>{closeTimer=0;closeDialog();},motion.matches?0:850);
 });
 dialog.addEventListener("close",()=>{voiceController?.stop();cancelQuery();clearTimeout(closeTimer);closeTimer=0;clearTimeout(visualTimer);visualTimer=0;character.classList.remove("iris-arrival");character.removeAttribute("src");visualState="reposo";visualStatus.textContent=labels.reposo;field.value="";if(!launch.hidden)launch.focus({preventScroll:true});scheduleSuggestion();});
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
 irisStage({dlg:dialog,launch,body,head,title,close,face:character,mini:avatar,reply,options,form:question,mic,status:voiceStatus,stop:()=>voiceController?.stop(),logo,contact:()=>contactHref("float-wpp"),rest:asset("reposo"),guide:()=>{
 const id=document.querySelector(".page-section.active-section")?.id||"seccion-inicio";
 const task=guidanceTargets[id];
 if(id==="seccion-tracking")return ["Revisá el estado de tu trámite en la sección de seguimiento. No compartas tu DNI con IRIS.","Volver al seguimiento",closeDialog];
 if(id==="seccion-portafolio")return ["Consultá tus documentos en el portafolio.","Volver al portafolio",closeDialog];
 if(task)return [task.text,"Mostrar dónde seguir",()=>navigate(id)];
 return ["¿Qué trámite querés realizar?","Explorar categorías",()=>navigate("seccion-categorias")]
 }});
 visibility();
}
function irisStage({dlg,launch,body,head,title,close,face,mini,reply,options,form,mic,status,stop,guide,contact,rest,picker,logo}){
 const style=document.createElement("style");style.textContent="button.irisOrb.irisOrb{position:fixed;z-index:999;right:12px;bottom:calc(var(--dock,70px) + 12px + env(safe-area-inset-bottom));border-radius:50%;background:#03262c;padding:0;width:60px;height:60px;border:2px solid #ebc47b;overflow:hidden;box-shadow:0 4px 15px #0005;cursor:pointer}button.irisOrb.irisOrb img{width:100%;height:100%;object-fit:cover}button.irisOrb.irisOrb:hover{transform:scale(1.05)}.iris-open,.iris-open body{overflow:hidden}dialog.irisStage.irisStage[open]{display:flex;flex-direction:column;position:fixed;inset:0;width:100vw;height:100dvh;max-width:none;max-height:none;box-sizing:border-box;margin:0;padding:env(safe-area-inset-top) 0 env(safe-area-inset-bottom);overflow:auto;background:radial-gradient(ellipse at 50% 29%,#084047,#00191f 65%);color:white;border:none;border-radius:0;font:16px/1.4 system-ui;color-scheme:dark}\ndialog.irisStage.irisStage *{box-sizing:border-box}dialog.irisStage.irisStage [hidden]{display:none!important}dialog.irisStage.irisStage :is(main,header,footer,nav){display:flex;position:static;background:none;border:none;align-items:center;margin:0 auto;padding:0 16px;width:100%;max-width:620px;box-shadow:none;flex:none;height:auto;min-height:0}\ndialog.irisStage.irisStage button,dialog.irisStage.irisStage a{display:inline-flex;justify-content:center;align-items:center;gap:4px;cursor:pointer;min-height:44px;min-width:44px;width:auto;margin:0;padding:6px;border:none;background:none;color:#f6d28c;font:500 16px system-ui;text-decoration:none;box-shadow:none}\ndialog.irisStage.irisStage header{justify-content:space-between;padding-block:6px}dialog.irisStage.irisStage header button{font-size:28px}dialog.irisStage.irisStage b{display:flex;align-items:center;gap:9px;font:bold 25px Georgia}dialog.irisStage.irisStage b img{width:36px;height:36px}\ndialog.irisStage.irisStage main{flex-direction:column;justify-content:safe center;flex:1 0 auto;text-align:center}\ndialog.irisStage.irisStage .irFace{height:min(37dvh,85vw,380px);width:auto;max-width:100%;object-fit:contain;mask-image:radial-gradient(ellipse 65% 68% at 50% 42%,black 54%,transparent 96%);margin-bottom:-2vh}\ndialog.irisStage.irisStage strong{font:bold 32px Georgia;letter-spacing:3px;color:#f7cf81;position:relative}\ndialog.irisStage.irisStage #ir-log{max-height:24dvh;overflow:auto;width:100%;scrollbar-width:thin}dialog.irisStage.irisStage p{color:#cbdadd;font:16px/1.4 system-ui;margin:8px auto;max-width:480px}dialog.irisStage.irisStage p:last-child{color:white;font:clamp(21px,3.1dvh,30px)/1.22 Georgia}dialog.irisStage.irisStage p:last-child:not(:first-child){font:19px/1.4 system-ui}\ndialog.irisStage.irisStage #ir-next{text-decoration:underline;text-underline-offset:4px}dialog.irisStage.irisStage section{display:flex;flex-wrap:wrap;justify-content:center;gap:5px;padding:5px;max-height:26dvh;overflow:auto}dialog.irisStage.irisStage section button{border:1px solid #d7bc8055;border-radius:22px;padding:8px 12px;font-size:14px}dialog.irisStage.irisStage form{display:flex;width:100%;gap:6px;margin:6px auto}dialog.irisStage.irisStage input{min-width:0;flex:1;background:#ffffff10;border:1px solid #ffffff80;border-radius:14px;color:white;font:16px system-ui;padding:12px}\ndialog.irisStage.irisStage footer{flex-direction:column;padding-bottom:8px}dialog.irisStage.irisStage nav{justify-content:space-around;margin:10px auto 2px}dialog.irisStage.irisStage nav>*{color:white;flex-direction:column;min-width:80px;font-size:14px}dialog.irisStage.irisStage .irMic{background:linear-gradient(120deg,#ffe9a8,#d89b41);color:#00222b;border-radius:50%;width:clamp(68px,10dvh,94px);min-width:0;aspect-ratio:1;border:2px solid #ffdd99}.irMic svg{width:52%;height:52%}.irMic[aria-pressed=true]{box-shadow:0 0 0 6px #edbc542f}.irMic:disabled{opacity:.4}\ndialog.irisStage.irisStage small{font:italic 15px system-ui;color:white;text-align:center}#ir-wave{display:flex;gap:5px;align-items:center;height:34px}#ir-wave i{width:4px;border-radius:8px;background:#efc36e;transform:scaleY(.35)}dialog.irisStage.irisStage:is([data-phase=listening],[data-phase=speaking]) #ir-wave i{animation:irisPulse .65s infinite alternate}dialog.irisStage.irisStage[data-phase=speaking] .irFace{animation:irisGlow 1s infinite alternate}@keyframes irisPulse{to{transform:scaleY(1.2)}}@keyframes irisGlow{to{filter:brightness(1.12)}}\ndialog.irisStage.irisStage.expanded .irFace{height:12dvh;margin:0}dialog.irisStage.irisStage.expanded strong{font-size:20px}dialog.irisStage.irisStage.expanded #ir-wave{display:none}\n@media(max-height:620px){dialog.irisStage.irisStage .irFace{height:18dvh}dialog.irisStage.irisStage.expanded .irFace,dialog.irisStage.irisStage.expanded strong,dialog.irisStage.irisStage #ir-wave{display:none}dialog.irisStage.irisStage nav{margin:2px auto}dialog.irisStage.irisStage .irMic{width:54px}}\n@media(prefers-reduced-motion:reduce){dialog.irisStage.irisStage *{animation:none!important}}@media print{dialog.irisStage.irisStage,button.irisOrb.irisOrb{display:none!important}}"+`
 dialog.irisStage.irisStage[open]{max-height:100dvh!important;max-width:100vw!important;width:100vw!important;height:100dvh!important;margin:0!important;padding:env(safe-area-inset-top) 0 env(safe-area-inset-bottom)!important;border:0!important;border-radius:0!important;position:fixed!important;inset:0!important;background:radial-gradient(ellipse at 50% 29%,#084047,#00191f 65%)!important;color:white!important}
 dialog.irisStage:not([open]),.irisStage [hidden],button.irisOrb[hidden],button.irisOrb span{display:none!important}
 body button.irisOrb.irisOrb{padding:0!important;border-radius:50%!important;width:60px!important;height:60px!important;min-width:0!important;display:block;background:#062932!important;border:2px solid #f2c976!important;bottom:calc(80px + env(safe-area-inset-bottom))!important;right:12px!important;z-index:1150}
 button.irisOrb.irisOrb img{width:100%!important;height:100%!important;object-fit:cover!important;border:0!important}
 .irisStage .irFace{width:auto!important;height:min(36dvh,80vw,360px)!important;mask-image:linear-gradient(black 75%,transparent)!important;object-fit:contain!important}
 .irisStage.expanded .irFace{height:11dvh!important}
 .irisStage #ir-log p{margin:6px auto!important;color:white!important;background:transparent!important;border:none!important;padding:0!important;white-space:pre-line}
 .irisStage #ir-log p:not(:first-child){font:17px/1.45 system-ui!important}
 .irisStage #ir-log p:first-child{font:clamp(20px,3dvh,28px)/1.25 Georgia!important}
 .irisStage header b{font-size:clamp(15px,3vw,24px)!important;text-align:center;overflow-wrap:anywhere}
 .irisStage .irDrawer{width:100%;overflow:auto;max-height:35dvh;color:#daf0ee;display:grid;gap:8px;padding:5px}
 .irisStage .irDrawer>div,.irisStage .irDrawer>form{display:flex;flex-wrap:wrap;justify-content:center;gap:6px}
 .irisStage .irDrawer details{background:white;color:#162f46;padding:10px;border-radius:12px;text-align:left}
 .irisStage .irDrawer button,.irisStage .irDrawer a{border:1px solid #b99b65!important;background:#0c3039!important;color:#ffdf9d!important;border-radius:18px!important;font:15px system-ui!important;padding:8px!important}
 .irisStage .irDrawer select{max-width:100%;padding:9px;font:16px system-ui}
 .irisStage footer small{color:white!important;max-width:440px}
 .irisStage .irMic{font-size:0!important;padding:6px!important;display:grid!important;place-items:center}
 .irisStage .irMic svg{width:34px;height:34px}
 .irisStage .irMic[aria-pressed=true]{box-shadow:0 0 0 6px #efc36e40}
 .irisStage #ir-next{color:#ffda8e!important;font-size:15px!important}
 .irisStage .irEntry{display:flex!important;flex-wrap:nowrap!important;width:100%;gap:6px}
 .irisStage .irEntry input{min-width:0!important;flex:1;color:#123!important;background:white!important}
 .irisStage .irEntry[hidden],.irisStage .irMic[hidden],body button.irisOrb.irisOrb[hidden]{display:none!important}
 dialog.irisStage .irDrawer details *{max-width:100%}dialog.irisStage .irDrawer details input{background:white!important;color:#123!important}dialog.irisStage .irDrawer p{color:inherit!important}dialog.irisStage .irDrawer details p{color:#123!important}dialog.irisStage .irDrawer summary{cursor:pointer}dialog.irisStage .irDrawer>div{background:transparent}dialog.irisStage .irDrawer .iris-note,dialog.irisStage .irDrawer .acsa-iris-note{color:#cfdfe4!important}html.iris-open{overflow:hidden!important}
 `;
 style.textContent=style.textContent.replaceAll("dialog.irisStage.irisStage","#"+dlg.id+".irisStage").replaceAll("button.irisOrb.irisOrb","#"+launch.id+".irisOrb");
 document.head.append(style);
 dlg.classList.add("irisStage");launch.classList.add("irisOrb");launch.setAttribute("aria-label","Consultá a IRIS");face.classList.add("irFace");form.classList.add("irEntry");
 const make=(tag,t)=>{const x=document.createElement(tag);if(t)x.textContent=t;return x};
 const h=make("header"),b=make("b"),main=make("main"),foot=make("footer"),read=make("button"),guideBtn=make("button"),drawer=make("div"),log=make("div"),more=make("button"),notice=make("small");
 if(logo)b.append(logo);title.textContent=title.textContent.replace(/^IRIS · /,"");b.append(title);title.style.cssText="font:inherit;letter-spacing:normal;color:white";close.textContent="←";close.setAttribute("aria-label","Volver");read.setAttribute("aria-label","Leer respuesta");h.append(close,b,read);
 log.id="ir-log";log.append(reply);guideBtn.id="ir-next";drawer.className="irDrawer";drawer.hidden=true;form.hidden=true;
 const extra=[...body.children].filter(x=>x!==options&&x!==form&&x!==picker&&x!==status&&x!==mic&&!x.contains(mic)&&!x.classList.contains("iris-visual")&&!x.classList.contains("acsa-iris-visual"));
 body.replaceChildren();if(picker)drawer.append(picker);drawer.append(options,...extra);
 main.append(face,make("strong","IRIS"),log,guideBtn,form,drawer);
 foot.innerHTML='<div id="ir-wave" aria-hidden="true"></div><nav><button id="ir-text">Escribir</button><a target="_blank" rel="noopener noreferrer">WhatsApp</a></nav>';
 const el=id=>foot.querySelector("#ir-"+id),nav=foot.querySelector("nav"),wa=nav.querySelector("a"),micBtn=make("button");
 micBtn.className="irMic";micBtn.hidden=mic.hidden;mic.hidden=true;nav.insertBefore(micBtn,wa);nav.before(notice);foot.append(more);dlg.replaceChildren(h,main,foot);
 const icon=d=>'<svg width="26" height="26" viewBox="0 0 24 24" stroke="currentColor" fill="none" stroke-width="1.8" stroke-linejoin="round" stroke-linecap="round"><path d="'+d+'"/></svg>';
 read.innerHTML=icon("M3 9H7L12 5V19L7 15H3Z M16 8Q20 12 16 16 M19 5Q26 12 19 19");
 micBtn.innerHTML=icon("M9 5a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0Z M5 10v1a7 7 0 0 0 14 0v-1 M12 18v4m-4 0h8");
 el("text").insertAdjacentHTML("afterbegin",icon("M14 4H4v16h16V10 M10 14l1-4 8-8 3 3-8 8Z"));
 wa.insertAdjacentHTML("afterbegin",icon("M4 17a10 10 0 1 1 4 4l-6 1Z M8 7q-2 5 5 9t3-3l-2 1-4-4 1-2Z"));
 el("wave").innerHTML=Array.from({length:21},(_,i)=>'<i style="height:'+(5+Math.round(22*Math.abs(Math.cos(i*1.32))*(1-Math.abs(i-10)/11)))+'px;animation-delay:-'+i*97+'ms"></i>').join("");

 const reduced=matchMedia("(prefers-reduced-motion: reduce)");if(!reduced.matches)mini.src=rest;
 function expand(on){drawer.hidden=!on;more.textContent=on?"Cerrar opciones":"⊞　Ver opciones";more.setAttribute("aria-expanded",String(on));dlg.classList.toggle("expanded",on||!form.hidden)}
 function sync(){const active=mic.getAttribute("aria-pressed")==="true";micBtn.setAttribute("aria-pressed",String(active));micBtn.setAttribute("aria-label",active?"Detener voz":"Hablar con IRIS");notice.textContent=active?status.textContent:micBtn.hidden?"Podés escribir tu consulta":status.textContent.match(/autoriz|no pude|disponible\.|interrump/i)?status.textContent:"Tocá el micrófono para hablar";dlg.dataset.phase=active?(/respondiendo/i.test(status.textContent)?"speaking":"listening"):"idle";const url=contact();wa.hidden=!url;if(url)wa.href=url}
 let reading=false;const quiet=()=>{if(reading)window.speechSynthesis?.cancel();reading=false};
 read.hidden=!window.speechSynthesis;read.onclick=()=>{if(reading){quiet();return}stop();const u=new SpeechSynthesisUtterance(reply.textContent);u.lang="es-AR";reading=true;u.onend=u.onerror=()=>{reading=false;sync()};dlg.dataset.phase="speaking";speechSynthesis.speak(u)};
 micBtn.onclick=()=>{quiet();form.hidden=true;expand(false);mic.click();sync()};
 el("text").onclick=()=>{quiet();stop();form.hidden=!form.hidden;expand(false);if(!form.hidden)form.querySelector("input").focus()};
 more.onclick=()=>expand(drawer.hidden);wa.onclick=()=>{stop();quiet()};
 const observer=new MutationObserver(sync);observer.observe(status,{subtree:true,childList:true,characterData:true});observer.observe(mic,{attributes:true,attributeFilter:["aria-pressed"]});
 new MutationObserver(()=>{log.scrollTop=0;sync()}).observe(reply,{childList:true,characterData:true,subtree:true});
 drawer.addEventListener("click",e=>{if(e.target.closest("button")&&options.contains(e.target)&&!e.target.closest('[data-iris-question="team"]'))expand(false)});
 dlg.irisGuide=()=>{const [hint,label]=guide();return [hint,label].filter(Boolean).join(" · ")};const again=make("button","Cómo sigo");again.onclick=()=>{stop();reply.textContent=dlg.irisGuide();expand(false)};drawer.prepend(again);function refresh(){const [hint,label,act]=guide();guideBtn.textContent=label;guideBtn.onclick=act;guideBtn.title=hint;return hint}
 new MutationObserver(()=>{if(dlg.open){document.documentElement.classList.add("iris-open");form.hidden=true;expand(false);sync();const hint=refresh();if(hint)reply.textContent=hint;dlg.scrollTop=0}}).observe(dlg,{attributes:true,attributeFilter:["open"]});
 dlg.addEventListener("close",()=>{quiet();document.documentElement.classList.remove("iris-open");form.reset()});
 expand(false);sync();
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();