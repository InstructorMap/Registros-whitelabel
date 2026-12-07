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
    const key="wl-analytics-consent-remaep-v4";
    const legacyKey="wl-analytics-consent-remaep";
    let consent;try{consent=localStorage.getItem(key);if(consent===null&&(localStorage.getItem(legacyKey)==="no"||localStorage.getItem("wl-analytics-consent-remaep-v2")==="no")){consent="no";localStorage.setItem(key,"no");}}catch{return;}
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
      function send(type,section,once=false,extra={}){
        if(localStorage.getItem(key)!=="yes"||document.visibilityState==="hidden")return;
        try{const s=JSON.parse(sessionStorage.getItem("wl-as-remaep-v2")||"null");if(!s||Date.now()-s.time>=1800000)session=crypto.randomUUID();sessionStorage.setItem("wl-as-remaep-v2",JSON.stringify({id:session,time:Date.now()}));}catch{return;}
        const fresh=seenSession!==session;if(fresh){seenSession=session;seen.clear();} const marker=type+":"+section+":"+(extra.kind||"")+":"+(extra.amount||"")+":"+(extra.target||"")+":"+(extra.stage||"");if(once&&seen.has(marker))return;if(once)seen.add(marker);
        const payload={visitor,session,event:crypto.randomUUID(),type,section,device,source,...extra};
        queue=queue.then(async()=>{if(localStorage.getItem(key)!=="yes")return;const post=p=>fetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(p),keepalive:true,signal:AbortSignal.timeout(7000)});if(fresh&&(type==="engagement"||type==="marketing"))await post({visitor,session:payload.session,event:crypto.randomUUID(),type:"page_view",section:"inicio",device,source});const r=await post(payload);if(!r.ok&&once&&payload.session===seenSession)seen.delete(marker);}).catch(()=>{if(once&&payload.session===seenSession)seen.delete(marker);});
      }
      send("page_view","inicio");
      // First-touch campaign codes are allowlisted; arbitrary UTM text is never transmitted.
      const params=new URLSearchParams(location.search),campaigns=new Set(["remaep-a1","remaep-a2","remaep-a3","remaep-a4","remaep-institutos","remaep-institutos-demo","remaep-institutos-certificados"]),channels=new Set(["whatsapp","facebook","instagram","google","email","arm"]);
      const rawCampaign=params.get("utm_campaign"),rawChannel=(params.get("utm_source")||"").toLowerCase();
      const campaign=campaigns.has(rawCampaign)?rawCampaign:rawCampaign?"otra-campana":"sin-campana",channel=channels.has(rawChannel)?rawChannel:source;
      let variant;try{variant=sessionStorage.getItem("wl-remaep-demo-ab-v1");if(!["A","B"].includes(variant)){variant=crypto.getRandomValues(new Uint8Array(1))[0]<128?"A":"B";sessionStorage.setItem("wl-remaep-demo-ab-v1",variant);}}catch{return;}
      const market=(stage,v=null)=>send("marketing","inicio",true,{stage,campaign,channel,variant:v});
      market("visit");
      const watched=new WeakSet();let exposed=false;
      const mObserver=new IntersectionObserver(entries=>{for(const e of entries){if(!e.isIntersecting)continue;const name=e.target.dataset.wlMarketingStage;if(name==="ab-exposure"){exposed=true;market(name,variant);}else if(name)market(name);}}, {threshold:.15});
      function watchMarketing(){for(const [selector,name] of [["#seccion-convenios-b2b","b2b-view"],["#seccion-inscripcion","b2c-view"],["#wl-institute-calculator","b2b-calculator"],['.wl-b2b-actions [data-cta="institutos-abrir-demo"]',"ab-exposure"]]){const el=document.querySelector(selector);if(!el||watched.has(el))continue;watched.add(el);el.dataset.wlMarketingStage=name;if(name==="ab-exposure")el.textContent=variant==="A"?"Probar mi diploma y credencial":"Ver mis certificados con mi marca";mObserver.observe(el);}}
      const mountObserver=new MutationObserver(watchMarketing);mountObserver.observe(document.body,{childList:true,subtree:true});watchMarketing();
      document.addEventListener("click",e=>{if(!e.isTrusted)return;const button=e.target.closest?.("a,button");if(!button)return;const target=button.dataset.cta;if(target==="institutos-abrir-demo"){if(!exposed)market("ab-exposure",variant);market("ab-click",variant);}if(target==="institutos-demo-verificar")market("b2b-verify-open");if(target==="institutos-demo-whatsapp")market("b2b-whatsapp");if(target==="institutos-abrir-calculadora")market("b2b-calculator");},{passive:true});
      document.addEventListener("input",e=>{if(e.isTrusted&&e.target.closest?.("#wl-institute-demo form")&&["instituto","curso","logo"].includes(e.target.name))market("b2b-demo");},{passive:true});
      window.addEventListener("wl:institution-lead-accepted",()=>market("b2b-lead-accepted"));
      // A/B is measured on CTA exposure/click, not on paid conversions.

      const observer=new IntersectionObserver(entries=>{for(const e of entries){const s=sectionOf(e.target);if(e.isIntersecting&&s)send("section_view",s,true);}},{threshold:0.1,rootMargin:"0px"});
      document.querySelectorAll("section[id]").forEach(el=>observer.observe(el));
      document.addEventListener("click",e=>{const el=e.target.closest?.("a,button");if(!el)return;const section=sectionOf(el.closest("section[id]"));if(section)send("cta_click",section);},{passive:true});
      const ordinary=()=>document.documentElement.dataset.wlSpecialRegistration!=="1";
      const form=document.getElementById("form-inscripcion");
      if(form){form.addEventListener("focusin",e=>{if(ordinary()&&e.isTrusted&&e.target.matches?.("input,select,textarea")){send("form_start","inscripcion",true);market("b2c-start");}});
      for(const step of [2,3])window.addEventListener("wl-enrollment-step-"+step,()=>{if(ordinary())send("section_view","inscripcion-paso-"+step,true);});
      window.addEventListener("wl-enrollment-complete",()=>{if(ordinary()){send("form_complete","inscripcion",true);market("b2c-complete");}});
      window.addEventListener("wl-enrollment-error",()=>{if(ordinary())send("cta_click","inscripcion-error");});}

      // V3: coarse, consented engagement. Never send text, form fields, raw URLs, or coordinates outside public action buttons.
      const targets=new Set(["matricularme","legajo","convenios","verificar","seguir","iniciar-matriculacion","verificar-matricula","empezar-tramite-beneficios","empezar-tramite-proceso","cta-final-matricularme","home-seccion-inscripcion","home-seccion-convenios-b2b","home-seccion-verificacion","home-seccion-portafolio","institutos-iniciar-adhesion","institutos-conocer-programa","institutos-abrir-demo","institutos-demo-actualizar","institutos-demo-verificar","institutos-demo-whatsapp","institutos-demo-adhesion","institutos-abrir-calculadora","institutos-calculadora-adhesion","institutos-abrir-consulta","institutos-enviar-interes","demo-ampliar-qr","demo-copiar-enlace","demo-personalizada","consulta-aceptada","sin-etiqueta"]);
      const zones=[[".wl-demo-verify","demo-validacion"],["#wl-institute-demo","demo-institucional"],["#wl-institute-calculator","calculadora-institucional"],["#wl-institute-interest","consulta-institucional"]];
      function zoneOf(node){for(const [selector,name] of zones){const z=node.closest?.(selector);if(z)return {node:z,name};}const z=node.closest?.("section[id]");const name=sectionOf(z);return name?{node:z,name}:null;}
      const allowed=()=>localStorage.getItem(key)==="yes"&&document.visibilityState==="visible";
      function emit(kind,zone,extra={},once=false){if(!zone||!allowed())return;send("engagement",zone.name,once,{kind,...extra});}
      const actionIds={"wl-demo-enlarge":"demo-ampliar-qr","wl-demo-copy":"demo-copiar-enlace"};
      document.addEventListener("click",e=>{if(!e.isTrusted||!allowed())return;const el=e.target.closest?.("button,a");if(!el)return;const z=zoneOf(el);let target=el.dataset.cta||actionIds[el.id]||"sin-etiqueta";if(!targets.has(target))target="sin-etiqueta";
        // Known navigation controls can be counted outside sections, without a heat cell.
        const zone=z||(target!=="sin-etiqueta"?{name:"inicio",node:null}:null);if(!zone)return;
        if(el.closest("form")&&target==="sin-etiqueta")return;
        const extra={target};if(z&&e.detail>0&&!el.closest("form")&&z.name!=="inscripcion"){const r=z.node.getBoundingClientRect();if(r.width>0&&r.height>0){extra.x=Math.max(0,Math.min(7,Math.floor((e.clientX-r.left)/r.width*8)));extra.y=Math.max(0,Math.min(7,Math.floor((e.clientY-r.top)/r.height*8)));}}
        emit("click",zone,extra);
      },{passive:true});
      let activeAt=Date.now(),lastTick=performance.now(),dwell=0,lastZone="",scrollPending=false;
      for(const name of ["pointerdown","keydown","scroll","touchstart"])document.addEventListener(name,e=>{if(e.isTrusted)activeAt=Date.now();},{passive:true});
      function visibleZone(){const x=Math.max(1,innerWidth/2),ys=[innerHeight*.5,innerHeight*.35,innerHeight*.65];for(const y of ys){const el=document.elementFromPoint(x,y);const z=el&&zoneOf(el);if(z&&z.node.getBoundingClientRect().height>0)return z;}return null;}
      function depth(){if(!allowed())return;const z=visibleZone();if(!z||z.name==="inscripcion")return;const r=z.node.getBoundingClientRect();if(r.height<=0)return;const percent=Math.max(0,Math.min(100,(innerHeight-r.top)/r.height*100));for(const amount of [25,50,75,100])if(percent>=amount-.5)emit("depth",z,{amount},true);}
      function onScroll(){if(scrollPending)return;scrollPending=true;setTimeout(()=>{scrollPending=false;depth();},350);}
      window.addEventListener("scroll",onScroll,{passive:true});document.addEventListener("scroll",onScroll,{passive:true,capture:true});
      document.addEventListener("visibilitychange",()=>{lastTick=performance.now();dwell=0;lastZone="";});
      setInterval(()=>{const now=performance.now(),delta=Math.min(1500,now-lastTick);lastTick=now;if(!allowed()||Date.now()-activeAt>45000){dwell=0;lastZone="";return;}const z=visibleZone();if(!z){dwell=0;lastZone="";return;}if(z.name!==lastZone){lastZone=z.name;dwell=0;}dwell+=delta;if(dwell>=10000){dwell-=10000;emit("dwell",z,{amount:10});}depth();},1000);
      let demoUsed=false;document.addEventListener("input",e=>{if(!e.isTrusted||demoUsed||!e.target.closest?.("#wl-institute-demo form"))return;if(!["instituto","curso","logo"].includes(e.target.name))return;demoUsed=true;emit("click",{name:"demo-institucional"},{target:"demo-personalizada"},true);},{passive:true});
      window.addEventListener("wl:institution-lead-accepted",()=>emit("click",{name:"consulta-institucional"},{target:"consulta-aceptada"},true));

      let lastInteraction=Date.now();
      const activity=e=>{if(e.isTrusted)lastInteraction=Date.now();};
      for(const name of ["pointerdown","keydown","scroll","touchstart"])document.addEventListener(name,activity,{passive:true});
      setInterval(()=>{if(document.visibilityState==="visible"&&Date.now()-lastInteraction<120000)send("heartbeat",sectionOf(document.querySelector(".page-section.active-section"))||"inicio");},60000);
    }
    const control=document.createElement("button");control.type="button";control.textContent="Privacidad de estadísticas";control.style.cssText="font:inherit;font-size:12px;text-decoration:underline;cursor:pointer;background:transparent;color:inherit;border:0;padding:8px;";
    const panel=document.createElement("div");panel.hidden=true;panel.style.cssText="position:fixed;bottom:16px;left:16px;right:16px;max-width:420px;z-index:99999;background:#fff;color:#172033;border:1px solid #cbd5e1;border-radius:12px;padding:16px;box-shadow:0 4px 20px #0002;font:14px system-ui;";
    const msg=document.createElement("p");msg.textContent="¿Aceptás estadísticas de navegación para mejorar el portal? Medimos secciones, botones, tiempo activo, desplazamiento aproximado, campañas identificadas y pruebas de textos de navegación; nunca valores de campos, documentos ni grabaciones de pantalla. Podés cambiar tu elección.";
    panel.append(msg);
    for(const [label,value] of [["Aceptar","yes"],["Rechazar","no"]]){const b=document.createElement("button");b.type="button";b.textContent=label;b.style.cssText="padding:8px 12px;margin:8px 8px 0 0;border:1px solid #64748b;border-radius:6px;background:#fff;color:#172033;cursor:pointer";b.addEventListener("click",()=>{try{const old=localStorage.getItem(key);localStorage.setItem(key,value);localStorage.setItem(legacyKey,value);localStorage.setItem("wl-analytics-consent-remaep-v2",value);if(value==="no"){localStorage.removeItem("wl-av-remaep-v2");sessionStorage.removeItem("wl-as-remaep-v2");sessionStorage.removeItem("wl-remaep-demo-ab-v1");localStorage.removeItem("wl-av-remaep");sessionStorage.removeItem("wl-as-remaep");}panel.hidden=true;if(value==="yes"&&old!=="yes")location.reload();}catch{panel.hidden=true;}});panel.append(b);}
    control.addEventListener("click",()=>{panel.hidden=!panel.hidden;});
    (document.querySelector("footer")||document.body).append(control);document.body.append(panel);
    if(consent==="yes")activate();else if(consent!=="no")panel.hidden=false;
  }
  window.addEventListener("tenantReady",()=>{if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start,{once:true});else start();});
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start,{once:true});else start();
})();