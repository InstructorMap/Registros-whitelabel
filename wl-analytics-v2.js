/* White Label analytics pilot: opt-in, no form values or raw URLs. */
(() => {
  "use strict";
  let started=false;
  const endpoint="https://udvpgthitdxtkicenits.supabase.co/functions/v1/wl-analytics-ingest";
  const sections=new Set(["inicio","institucional","verificacion","tracking","mapa","categorias","comite","portal-divulgacion","biblioteca","portafolio","inscripcion","convenios-b2b","aranceles","red-empresas","alianzas-estrategicas","auditoria","institutos"]);
  function start(){
    if(started||window.tenantSlugActivo!=="remaep"||!window.tenantConfigGlobal||!["remaep.com","www.remaep.com"].includes(location.hostname))return;
    if(navigator.globalPrivacyControl||navigator.doNotTrack==="1"||navigator.webdriver||/bot|crawler|spider/i.test(navigator.userAgent))return;
    started=true;
    const key="wl-analytics-consent-remaep-v2";
    const legacyKey="wl-analytics-consent-remaep";
    let consent;try{consent=localStorage.getItem(key);if(consent===null&&localStorage.getItem(legacyKey)==="no"){consent="no";localStorage.setItem(key,"no");}}catch{return;}
    function activate(){
      let visitor,session;
      try{
        visitor=localStorage.getItem("wl-av-remaep-v2")||crypto.randomUUID();localStorage.setItem("wl-av-remaep-v2",visitor);
        let s=JSON.parse(sessionStorage.getItem("wl-as-remaep-v2")||"null");
        session=s&&Date.now()-s.time<1800000?s.id:crypto.randomUUID();
        sessionStorage.setItem("wl-as-remaep-v2",JSON.stringify({id:session,time:Date.now()}));
      }catch{return;}
      const device=/iPad|Tablet/i.test(navigator.userAgent)?"tablet":/Mobile|Android/i.test(navigator.userAgent)?"mobile":"desktop";
      let source="direct";try{const h=new URL(document.referrer).hostname;source=/google\.|bing\.|duckduckgo\./i.test(h)?"search":/facebook\.|instagram\.|t\.co|linkedin\./i.test(h)?"social":h===location.hostname?"direct":"referral";}catch{}
      if(new URLSearchParams(location.search).has("utm_source"))source="campaign";
      const sectionOf=el=>{const id=el?.id||"";const s=id.replace(/^(seccion|bloque)-/,"");return sections.has(s)?s:null;};
      let queue=Promise.resolve(),seenSession="",seen=new Set();
      function send(type,section,once=false){
        if(localStorage.getItem(key)!=="yes"||document.visibilityState==="hidden")return;
        try{const s=JSON.parse(sessionStorage.getItem("wl-as-remaep-v2")||"null");if(!s||Date.now()-s.time>=1800000)session=crypto.randomUUID();sessionStorage.setItem("wl-as-remaep-v2",JSON.stringify({id:session,time:Date.now()}));}catch{return;}
        if(seenSession!==session){seenSession=session;seen.clear();} const marker=type+":"+section;if(once&&seen.has(marker))return;if(once)seen.add(marker);
        const payload={visitor,session,event:crypto.randomUUID(),type,section,device,source};
        queue=queue.then(async()=>{if(localStorage.getItem(key)!=="yes")return;await fetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(payload),keepalive:true,signal:AbortSignal.timeout(7000)});}).catch(()=>{});
      }
      send("page_view","inicio");
      const observer=new IntersectionObserver(entries=>{for(const e of entries){const s=sectionOf(e.target);if(e.isIntersecting&&s)send("section_view",s,true);}},{threshold:0.1,rootMargin:"0px"});
      document.querySelectorAll("section[id]").forEach(el=>observer.observe(el));
      document.addEventListener("click",e=>{const el=e.target.closest?.("a,button");if(!el)return;const section=sectionOf(el.closest("section[id]"));if(section)send("cta_click",section);},{passive:true});
      const ordinary=()=>document.documentElement.dataset.wlSpecialRegistration!=="1";
      const form=document.getElementById("form-inscripcion");
      if(form){form.addEventListener("focusin",e=>{if(ordinary()&&e.isTrusted&&e.target.matches?.("input,select,textarea"))send("form_start","inscripcion",true);});
      for(const step of [2,3])window.addEventListener("wl-enrollment-step-"+step,()=>{if(ordinary())send("section_view","inscripcion-paso-"+step,true);});
      window.addEventListener("wl-enrollment-complete",()=>{if(ordinary())send("form_complete","inscripcion",true);});
      window.addEventListener("wl-enrollment-error",()=>{if(ordinary())send("cta_click","inscripcion-error");});}
      let lastInteraction=Date.now();
      const activity=e=>{if(e.isTrusted)lastInteraction=Date.now();};
      for(const name of ["pointerdown","keydown","scroll","touchstart"])document.addEventListener(name,activity,{passive:true});
      setInterval(()=>{if(document.visibilityState==="visible"&&Date.now()-lastInteraction<120000)send("heartbeat",sectionOf(document.querySelector(".page-section.active-section"))||"inicio");},60000);
    }
    const control=document.createElement("button");control.type="button";control.textContent="Privacidad de estadísticas";control.style.cssText="font:inherit;font-size:12px;text-decoration:underline;cursor:pointer;background:transparent;color:inherit;border:0;padding:8px;";
    const panel=document.createElement("div");panel.hidden=true;panel.style.cssText="position:fixed;bottom:16px;left:16px;right:16px;max-width:420px;z-index:99999;background:#fff;color:#172033;border:1px solid #cbd5e1;border-radius:12px;padding:16px;box-shadow:0 4px 20px #0002;font:14px system-ui;";
    const msg=document.createElement("p");msg.textContent="¿Aceptás estadísticas de navegación para mejorar el portal? Registramos únicamente avances generales del trámite, nunca valores de los campos ni documentos. Podés cambiar tu elección.";
    panel.append(msg);
    for(const [label,value] of [["Aceptar","yes"],["Rechazar","no"]]){const b=document.createElement("button");b.type="button";b.textContent=label;b.style.cssText="padding:8px 12px;margin:8px 8px 0 0;border:1px solid #64748b;border-radius:6px;background:#fff;color:#172033;cursor:pointer";b.addEventListener("click",()=>{try{const old=localStorage.getItem(key);localStorage.setItem(key,value);localStorage.setItem(legacyKey,value);if(value==="no"){localStorage.removeItem("wl-av-remaep-v2");sessionStorage.removeItem("wl-as-remaep-v2");localStorage.removeItem("wl-av-remaep");sessionStorage.removeItem("wl-as-remaep");}panel.hidden=true;if(value==="yes"&&old!=="yes")location.reload();}catch{panel.hidden=true;}});panel.append(b);}
    control.addEventListener("click",()=>{panel.hidden=!panel.hidden;});
    (document.querySelector("footer")||document.body).append(control);document.body.append(panel);
    if(consent==="yes")activate();else if(consent!=="no")panel.hidden=false;
  }
  window.addEventListener("tenantReady",()=>{if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start,{once:true});else start();});
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start,{once:true});else start();
})();