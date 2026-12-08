/* IRIS Web: consent-first, local guided commercial assistance for REMAEP. */
(()=>{
"use strict";
const allowed=new Set(["remaep.com","www.remaep.com"]);
const categories={a1:"Profesionales y técnicos",a2:"Diplomaturas y capacitaciones",a3:"Estudiantes",a4:"Formadores e instructores"};
const answers={
 home:{text:"¡Hola! Soy IRIS, el asistente de orientación de REMAEP. ¿En qué podemos ayudarte?",choices:[["individual","Quiero matricularme"],["instructor","Soy instructor independiente"],["institution","Tengo un instituto"],["fees","Consultar aranceles vigentes"],["verify","Quiero verificar un certificado"],["human","Hablar con el equipo"]]},
 individual:{text:"La categoría depende de tu formación. La matriculación está sujeta a revisión documental y no reemplaza habilitaciones oficiales.",choices:Object.entries(categories).map(([k,v])=>[k,v]).concat([["orientation","No sé qué categoría me corresponde"]])},
 instructor:{text:"Podemos orientarte sobre la categoría A4 y sobre el programa de certificaciones para tus capacitaciones. No necesitás tener un instituto grande ni dejar de utilizar tu sistema actual.",choices:[["a4","Consultar matriculación A4"],["institution","Digitalizar o complementar mis certificaciones"],["human","Conversar con el equipo"]]},
 institution:{text:"REMAEP ofrece opciones de certificación verificable, gestión de egresados e identidad institucional. Si ya utilizás QR o una plataforma, podemos evaluar servicios complementarios. Las condiciones se revisan según tu actividad.",choices:[["institution-form","Solicitar información institucional"],["institution-program","Ver el programa"],["human","Hablar sobre mi proyecto"]]},
 fees:{text:"Los aranceles se consultan en la sección oficial, donde se muestran los valores vigentes. No se cotizan importes estimados en este chat.",choices:[["fees-route","Ver aranceles oficiales"],["individual","Elegir categoría"]]},
 verify:{text:"Podés usar el validador público del registro. IRIS no comprueba matrículas ni documentos dentro de esta conversación.",choices:[["verify-route","Abrir verificador"],["home","Otra consulta"]]},
 human:{text:"Podés iniciar voluntariamente una conversación con el equipo de REMAEP en WhatsApp. El enlace prepara un mensaje genérico; vos decidís si enviarlo. También podés utilizar los formularios oficiales.",choices:[["whatsapp","Abrir WhatsApp"],["orientation","Orientación individual"],["institution-form","Consulta institucional"]]}
};
for(const [key,label] of Object.entries(categories))answers[key]={text:"La categoría "+key.toUpperCase()+" corresponde a "+label.toLowerCase()+". Podés iniciar el trámite oficial o solicitar orientación si tenés dudas. La categoría definitiva depende de la documentación.",choices:[["enroll","Iniciar trámite"],["fees","Consultar aranceles"],["orientation-"+key,"Solicitar orientación"],["home","Otra consulta"]]};
let mounted=false;
function eligible(){return allowed.has(location.hostname)&&window.tenantSlugActivo==="remaep"&&!!window.tenantConfigGlobal&&typeof window.switchSection==="function";}
function special(){const p=new URLSearchParams(location.search);return ["inscripcion","preautorizadas","promo_hash","mat"].some(k=>p.has(k))||!!location.hash;}
function element(tag,cls,txt){const x=document.createElement(tag);if(cls)x.className=cls;if(txt)x.textContent=txt;return x;}
function init(){
 if(mounted||!eligible())return;mounted=true;
 const style=element("style");style.textContent=`
 #wl-iris-launch{position:fixed;right:16px;bottom:calc(92px + env(safe-area-inset-bottom,0px));z-index:1100;display:flex;align-items:center;gap:9px;min-height:48px;border:1px solid #caa34f;background:linear-gradient(145deg,#12264c,#06142d);color:#fff;border-radius:28px;padding:8px 15px;font:700 14px system-ui;box-shadow:0 8px 24px #0004;cursor:pointer}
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
 @media(min-width:800px){#wl-iris-launch{bottom:24px;right:24px}}
 @media(prefers-reduced-motion:reduce){#wl-iris-dialog *{scroll-behavior:auto!important}}
 `;document.head.append(style);
 const launch=element("button",null);launch.id="wl-iris-launch";launch.type="button";launch.setAttribute("aria-haspopup","dialog");launch.setAttribute("aria-controls","wl-iris-dialog");
 launch.append(element("span","iris-mark","✦"),element("span",null,"Consultá a IRIS"));
 const dialog=element("dialog");dialog.id="wl-iris-dialog";dialog.setAttribute("aria-labelledby","wl-iris-title");
 if(typeof dialog.showModal!=="function")return;
 const head=element("header","iris-head"),brand=element("div"),title=element("strong",null,"IRIS · REMAEP");title.id="wl-iris-title";
 const logo=element("img","iris-logo");logo.alt="";logo.hidden=true;const source=window.tenantConfigGlobal.logo_url;
 if(typeof source==="string"){try{const u=new URL(source,location.href);if(u.protocol==="https:"){logo.src=u.href;logo.hidden=false;logo.onerror=()=>logo.hidden=true;}}catch{}}
 brand.append(title,element("small",null,"Orientación automatizada"));
 const close=element("button","iris-close","×");close.type="button";close.setAttribute("aria-label","Cerrar orientación");head.append(logo,brand,close);
 const body=element("div","iris-body"),reply=element("p","iris-reply"),options=element("div","iris-options");
 reply.setAttribute("role","status");reply.setAttribute("aria-live","polite");options.setAttribute("aria-label","Opciones de consulta");
 const question=element("form"),field=element("input"),ask=element("button","iris-choice","Consultar");field.type="text";field.maxLength=160;field.placeholder="Ej.: cuánto cuesta matricularme";field.setAttribute("aria-label","Consulta de orientación");ask.type="submit";question.append(field,ask);question.style.display="grid";question.style.gap="8px";
 body.append(reply,question,options,element("p","iris-note","Asistente guiado, no una persona. No guarda esta conversación ni solicita datos personales. Las solicitudes se registran únicamente en los formularios oficiales con tu autorización."));
 dialog.append(head,body);document.body.append(launch,dialog);
 let currentCategory="",context="general";
 function closeDialog(){if(dialog.open)dialog.close();}
 function navigate(id,selector){
  closeDialog();window.switchSection(id);
  if(selector)requestAnimationFrame(()=>{const target=document.querySelector(selector);if(target){target.scrollIntoView({block:"start",behavior:"auto"});target.querySelector("input,button,a")?.focus({preventScroll:true});}});
 }
 function orientation(key){const u=new URL("/interes-remaep.html",location.origin);if(categories[key])u.searchParams.set("campaign",key);u.hash="intake";return u.href;}
 function action(key){
  if(key==="fees-route"){navigate("seccion-inicio","#seccion-aranceles");return;}
  if(key==="enroll"){navigate("seccion-inscripcion");return;}
  if(key==="verify-route"){navigate("seccion-verificacion");return;}
  if(key==="institution-form"){navigate("seccion-convenios-b2b","#wl-institute-interest");return;}
  if(key==="institution-program"){navigate("seccion-convenios-b2b");return;}
  if(key==="whatsapp"){return;}
  render(key);
 }
 question.addEventListener("submit",e=>{e.preventDefault();const q=field.value.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase();field.value="";if(!q.trim())return;const cat=q.match(/\ba[1-4]\b/);if(/arancel|precio|cuanto|costo|pago/.test(q))render("fees");else if(/verific|validar/.test(q))render("verify");else if(/instituto|convenio|egresados|certificaci/.test(q))render("institution");else if(cat)render(cat[0]);else if(/instructor|formador/.test(q))render("instructor");else if(/estudiante/.test(q))render("a3");else if(/matricul|requisito|inscri/.test(q))render("individual");else render("human");});
 function render(key){
  const item=answers[key]||answers.home;
  if(categories[key])currentCategory=key;
  if(key==="home"){currentCategory="";context="general";}
  if(key==="instructor"||key==="institution")context="institucional";
  if(key==="individual"){context="individual";currentCategory="";}
  reply.textContent=item.text;options.replaceChildren();
  for(const [id,label] of item.choices){
   let b;
   if(id==="orientation"||id.startsWith("orientation-")||id==="whatsapp"){
    b=element("a","iris-choice",label);
    if(id==="whatsapp"){const msg=context==="institucional"?"Hola, consulté a IRIS en REMAEP y quisiera información sobre el programa para capacitadores.":"Hola, consulté a IRIS en REMAEP y quisiera orientación"+(currentCategory?" sobre la categoría "+currentCategory.toUpperCase():"")+".";
     b.href="https://wa.me/5492213642475?text="+encodeURIComponent(msg);b.target="_blank";b.rel="noopener noreferrer";
    }else b.href=orientation(id.startsWith("orientation-")?id.slice(12):currentCategory);
   }else{b=element("button","iris-choice",label);b.type="button";b.addEventListener("click",()=>action(id));}
   options.append(b);
  }
  if(key!=="home"){const back=element("button","iris-choice","Volver al inicio");back.type="button";back.addEventListener("click",()=>render("home"));options.append(back);}
 }
 function visibility(){const active=document.querySelector(".page-section.active-section")?.id;launch.hidden=!eligible()||special()||["seccion-inscripcion","seccion-portafolio","seccion-tracking"].includes(active);if(launch.hidden)closeDialog();}
 launch.addEventListener("click",()=>{if(!eligible()||special())return;render("home");dialog.showModal();close.focus();});
 close.addEventListener("click",closeDialog);dialog.addEventListener("close",()=>{if(!launch.hidden)launch.focus({preventScroll:true});});
 window.addEventListener("wl:service-change",visibility);window.addEventListener("popstate",visibility);window.addEventListener("hashchange",visibility);
 visibility();
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();