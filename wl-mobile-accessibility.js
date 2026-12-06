/* Accessible mobile menu enhancement for the compact-home pilot. */
(() => {
"use strict";
let installed=false;
function init(){
 if(installed||window.tenantSlugActivo!=="remaep"||!document.documentElement.classList.contains("wl-compact-home"))return;
 const menu=document.getElementById("mobile-menu"), overlay=document.getElementById("mobile-overlay"), trigger=document.querySelector('#navbar button[onclick="toggleMobileMenu()"]');
 if(!menu||!overlay||!trigger)return;
 installed=true;
 trigger.setAttribute("aria-controls",menu.id);
 trigger.setAttribute("aria-haspopup","dialog");
 menu.setAttribute("role","dialog");menu.setAttribute("aria-label","Menú principal");
 const groups=[["Servicios principales",["seccion-inscripcion","seccion-convenios-b2b","seccion-verificacion","legajo.html","seccion-tracking"]],["Información institucional",["seccion-institucional","seccion-mapa","seccion-categorias","seccion-comite"]],["Recursos y formación",["seccion-portal-divulgacion","seccion-biblioteca","test-perfil.html","desafio-forense.html"]]];
 const controls=Array.from(menu.children).filter(x=>x.matches("button,a")&&!x.matches('[aria-label="Cerrar menú"]'));
 for(const [index,[label,keys]] of groups.entries()){
  const matches=keys.flatMap(key=>controls.filter(x=>(x.getAttribute("onclick")||"").includes("'"+key+"'")||x.getAttribute("href")?.split("?")[0]===key));
  if(!matches.length)continue;
  const d=document.createElement("details");d.className="wl-mobile-group";d.open=index===0;
  const summary=document.createElement("summary");summary.textContent=label;d.append(summary);
  matches.forEach(x=>d.append(x));menu.append(d);
 }
 const focusables=()=>Array.from(menu.querySelectorAll("button,a[href],summary,[tabindex]")).filter(el=>!el.disabled&&el.tabIndex!==-1&&el.getClientRects().length>0);
 let wasOpen=false,previousFocus=null;
 function sync(){
  const open=menu.classList.contains("open");
  trigger.setAttribute("aria-expanded",String(open));menu.inert=!open;menu.setAttribute("aria-hidden",String(!open));
  overlay.setAttribute("aria-hidden","true");
  if(open){menu.setAttribute("aria-modal","true");document.documentElement.classList.add("wl-menu-open");if(!wasOpen){previousFocus=document.activeElement;focusables()[0]?.focus();}}
  else{menu.removeAttribute("aria-modal");document.documentElement.classList.remove("wl-menu-open");if(wasOpen&&previousFocus instanceof HTMLElement&&previousFocus.getClientRects().length)previousFocus.focus();}
  wasOpen=open;
 }
 new MutationObserver(sync).observe(menu,{attributes:true,attributeFilter:["class"]});
 menu.addEventListener("keydown",e=>{
  if(e.key!=="Tab"||!menu.classList.contains("open"))return;
  const items=focusables();if(!items.length){e.preventDefault();return;}
  if(e.shiftKey&&document.activeElement===items[0]){e.preventDefault();items.at(-1).focus();}
  else if(!e.shiftKey&&document.activeElement===items.at(-1)){e.preventDefault();items[0].focus();}
 });
 const wide=matchMedia("(min-width:1280px)");
 wide.addEventListener("change",e=>{if(e.matches&&menu.classList.contains("open")){menu.classList.remove("open");overlay.classList.remove("open");}});
 sync();
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();