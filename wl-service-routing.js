/* Shared service routing, enabled only after the tenant is resolved. */
(() => {
"use strict";
const routes=Object.freeze({inicio:"seccion-inicio",profesionales:"seccion-categorias",institutos:"seccion-convenios-b2b",matriculacion:"seccion-inscripcion",validacion:"seccion-verificacion",legajo:"seccion-portafolio",seguimiento:"seccion-tracking",institucional:"seccion-institucional",directorio:"seccion-mapa",biblioteca:"seccion-biblioteca",portal:"seccion-portal-divulgacion"});
const reverse=new Map(Object.entries(routes).map(([k,v])=>[v,k]));
let installed=false,restoring=false;
function special(){
 const p=new URLSearchParams(location.search),h=new URLSearchParams(location.hash.slice(1));
 return ["preautorizadas","inscripcion","promo_hash","mat"].some(k=>p.has(k))||["preautorizacion","seguimiento_preautorizado"].some(k=>h.has(k))||!!location.hash;
}
function urlFor(key){const u=new URL(location.href);if(key==="inicio")u.searchParams.delete("servicio");else u.searchParams.set("servicio",key);return u;}
function init(){
 if(installed||window.tenantSlugActivo!=="remaep"||!window.tenantConfigGlobal||!document.documentElement.classList.contains("wl-compact-home")||typeof window.switchSection!=="function")return;
 installed=true;
 if(special())return;
 const prior=window.switchSection;
 function reflect(){
  const active=document.querySelector(".page-section.active-section");
  const key=reverse.get(active?.id)||"inicio";
  document.querySelectorAll("[data-wl-service]").forEach(a=>{if(a.dataset.wlService===key)a.setAttribute("aria-current","page");else a.removeAttribute("aria-current");});
 }
 window.switchSection=function(id){
  const result=prior.apply(this,arguments),key=reverse.get(id);
  if(key&&!restoring&&!special()){
   const u=urlFor(key);if(u.href!==location.href)history.pushState(null,"",u.href);
  }
  reflect();window.dispatchEvent(new Event("wl:service-change"));return result;
 };
 function restore(){
  if(special())return;
  const key=new URLSearchParams(location.search).get("servicio")||"inicio";
  const id=Object.prototype.hasOwnProperty.call(routes,key)?routes[key]:routes.inicio;
  if(!document.getElementById(id))return;
  restoring=true;try{window.switchSection(id);}finally{restoring=false;}
 }
 const nav=document.createElement("nav");nav.className="wl-service-nav";nav.setAttribute("aria-label","Navegación de servicios");
 for(const [key,label] of [["inicio","Inicio"],["profesionales","Profesionales"],["institutos","Institutos"],["validacion","Validar"],["legajo","Mi legajo"]]){
  const a=document.createElement("a");a.href=urlFor(key).href;a.dataset.wlService=key;a.textContent=label;
  a.addEventListener("click",e=>{if(e.button!==0||e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return;e.preventDefault();window.switchSection(routes[key]);});nav.append(a);
 }
 const home=document.getElementById(routes.inicio);home.before(nav);
 window.addEventListener("popstate",restore);
 if(new URLSearchParams(location.search).has("servicio"))restore();else reflect();
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();