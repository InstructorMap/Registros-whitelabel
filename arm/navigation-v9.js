(()=>{
"use strict";
const el=id=>document.getElementById(id);
const dashboard=el("dashboard"),nav=el("arm-navigation"),global=el("arm-global-project"),note=el("arm-global-note");
const targets={"inicio":"metrics-project","regulus":"plan-project","atlas":"atlas-project","orion":"orion-project","hermes":"hermes-project","iris":"iris-project","midas":"midas-project","argos":"argos-project","cross":"cross-project","equipo":"project-filter"};
let active="inicio",project="remaep",signature="";
function sync(force=false){if(dashboard.hidden)return;const base=el("metrics-project");const options=[...base.options];if(!options.length)return;const sig=options.map(o=>o.value+":"+o.textContent).join("|");if(sig!==signature||!global.options.length){signature=sig;global.replaceChildren();for(const item of options){const o=document.createElement("option");o.value=item.value;o.textContent=item.textContent;global.append(o);}if(!options.some(o=>o.value===project))project=options[0].value;global.value=project;}
 const section=document.querySelector('[data-module="'+active+'"]'),id=targets[active],select=id?el(id):null;note.textContent="";
 if(section&&select){const available=[...select.options].some(o=>o.value===project);if(!available){section.hidden=true;note.textContent="Este módulo todavía no está disponible para el proyecto seleccionado.";return;}section.hidden=false;if(select.value!==project||force||active==="argos"||active==="cross"){select.value=project;select.dispatchEvent(new Event("change"));}}
}
function show(view,scroll=true){if(![...nav.querySelectorAll("button[data-view]")].some(b=>b.dataset.view===view))return;active=view;for(const b of nav.querySelectorAll("button[data-view]")){if(b.dataset.view===view)b.setAttribute("aria-current","page");else b.removeAttribute("aria-current");}for(const section of dashboard.querySelectorAll("[data-module]"))section.hidden=section.dataset.module!==view;sync();if(scroll)window.scrollTo({top:0,behavior:"auto"});}
nav.addEventListener("click",e=>{const b=e.target.closest("button[data-view]");if(b)show(b.dataset.view);});
global.addEventListener("change",()=>{project=global.value;sync(true);});
const observer=new MutationObserver(()=>{if(dashboard.hidden){global.replaceChildren();signature="";return;}show(active,false);});
observer.observe(dashboard,{attributes:true,attributeFilter:["hidden"]});observer.observe(el("metrics-project"),{childList:true});
show("inicio",false);
})();