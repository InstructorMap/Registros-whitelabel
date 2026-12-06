/* Shared compact institutional home — opt-in pilot by resolved tenant. */
(() => {
  "use strict";
  let applied=false;
  const enabledTenants=new Set(["remaep"]);
  const routes=[
    ["seccion-inscripcion","user-plus","Soy profesional","Iniciá tu matriculación y conocé los requisitos."],
    ["seccion-convenios-b2b","graduation-cap","Soy una institución","Digitalizá certificados y gestioná tus egresados."],
    ["seccion-verificacion","scan-qr-code","Validar matrícula","Consultá la autenticidad de una credencial."],
    ["seccion-portafolio","folder-check","Mi legajo digital","Accedé a tus credenciales y servicios."]
  ];
  function apply(){
    if(applied||!window.tenantConfigGlobal||!enabledTenants.has(window.tenantSlugActivo)||typeof window.switchSection!=="function")return;
    const home=document.getElementById("seccion-inicio"), b2b=document.getElementById("seccion-convenios-b2b"), hero=home?.querySelector(":scope > header");
    if(!home||!b2b||!hero||!routes.every(([id])=>document.getElementById(id)))return;
    applied=true;
    document.documentElement.classList.add("wl-compact-home");
    const nav=document.createElement("nav");nav.className="wl-home-access";nav.setAttribute("aria-label","Accesos principales");
    for(const [id,icon,title,description] of routes){
      const button=document.createElement("button");button.type="button";button.className="wl-home-card";button.dataset.cta="home-"+id;
      if(id==="seccion-convenios-b2b")button.classList.add("wl-home-b2b");
      const i=document.createElement("i");i.dataset.lucide=icon;i.setAttribute("aria-hidden","true");
      const heading=document.createElement("strong");heading.textContent=title;
      const copy=document.createElement("span");copy.textContent=description;
      button.append(i,heading,copy);button.addEventListener("click",()=>window.switchSection(id));nav.append(button);
    }
    hero.after(nav);
    const wrapper=document.createElement("section");wrapper.id="wl-institutional-resources";wrapper.className="wl-home-resources";
    const h=document.createElement("h2");h.textContent="Conocé nuestro registro";wrapper.append(h);nav.after(wrapper);
    const modules=Array.from(home.children).filter(el=>el.tagName==="SECTION"&&el!==b2b&&el!==wrapper);
    // Retain nodes and their event listeners; avoid regenerating existing content.
    for(const module of modules){
      const details=document.createElement("details");details.className="wl-home-detail";
      const summary=document.createElement("summary");
      const heading=module.querySelector("h2,h3,h4");
      summary.textContent=heading?.textContent?.replace(/\s+/g," ").trim()||"Información institucional";
      details.append(summary);module.before(details);details.append(module);wrapper.append(details);
      details.addEventListener("toggle",()=>{if(details.open)requestAnimationFrame(()=>window.AOS?.refreshHard?.());});
    }
    b2b.classList.add("page-section");home.after(b2b);
    const oldSwitch=window.switchSection;
    window.switchSection=function(id){
      const target=document.getElementById(id);const details=target?.closest("details.wl-home-detail");if(details)details.open=true;
      const result=oldSwitch.apply(this,arguments);requestAnimationFrame(()=>window.AOS?.refreshHard?.());return result;
    };
    // The existing audit shortcut scrolls directly; open its disclosure first.
    document.addEventListener("click",e=>{const b=e.target.closest?.("button");if(b?.getAttribute("onclick")?.includes("bloque-auditoria")){const d=document.getElementById("bloque-auditoria")?.closest("details");if(d)d.open=true;}},true);
    document.querySelectorAll('button[onclick*="seccion-convenios-b2b"]').forEach(b=>{if(b.textContent.trim()==="Convenios") {const node=Array.from(b.childNodes).find(n=>n.nodeType===3&&n.textContent.includes("Convenios"));if(node)node.textContent=node.textContent.replace("Convenios","Institutos");}});
    window.lucide?.createIcons?.();window.AOS?.refreshHard?.();
  }
  function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",apply,{once:true});else apply();}
  window.addEventListener("tenantReady",ready);ready();window.addEventListener("load",apply,{once:true});
})();