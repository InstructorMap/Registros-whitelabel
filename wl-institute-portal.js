/* Institutional acquisition pilot. No new data collection or price claims. */
(() => {
"use strict";
let applied=false;
function init(){
 if(applied||window.tenantSlugActivo!=="remaep"||!window.tenantConfigGlobal||!document.documentElement.classList.contains("wl-compact-home"))return;
 const section=document.getElementById("seccion-convenios-b2b"), existing=document.getElementById("btn-convenio-wpp");
 if(!section||!existing||!section.contains(existing))return;
 applied=true;
 const href=new URL(existing.getAttribute("href"),location.href);
 if(href.origin!==location.origin||!href.pathname.endsWith("/alianzas.html"))return;
 href.searchParams.set("tenant",window.tenantSlugActivo);
 const panel=document.createElement("div");panel.className="wl-b2b-portal";
 panel.innerHTML=`<div class="wl-b2b-top">
 <div><p class="wl-b2b-kicker">Programa para institutos y centros de formación</p>
 <h2>Tu instituto forma profesionales.<br><span>Hacé verificable su formación.</span></h2>
 <p>Conservá tu identidad institucional y conocé las herramientas de certificación, gestión de egresados y verificación de REMAEP.</p>
 <div class="wl-b2b-actions"><a class="wl-b2b-primary" data-cta="institutos-iniciar-adhesion">Iniciar adhesión institucional</a><button type="button" class="wl-b2b-secondary" data-cta="institutos-conocer-programa">Conocer el programa</button></div>
 <p class="wl-b2b-note">Consultá las condiciones de adhesión. Tu institución conserva su nombre y su identidad.</p></div>
 <img src="assets/wl-institutos/certificados.svg" width="800" height="500" decoding="async" alt="Ilustración de certificado digital de muestra, sin validez documental">
 </div><div class="wl-b2b-grid" aria-label="Servicios institucionales">
 <article><img src="assets/wl-institutos/certificados.svg" width="800" height="500" loading="lazy" decoding="async" alt="Ilustración de certificado digital"><h3>Certificados digitales</h3><p>Presentá la formación de tus egresados con identidad institucional y trazabilidad.</p></article>
 <article><img src="assets/wl-institutos/egresados.svg" width="800" height="500" loading="lazy" decoding="async" alt="Ilustración de gestión de egresados"><h3>Gestión de egresados</h3><p>Conocé las herramientas para organizar las emisiones y los datos de formación.</p></article>
 <article><img src="assets/wl-institutos/validacion.svg" width="800" height="500" loading="lazy" decoding="async" alt="Ilustración de verificación digital, código no escaneable"><h3>Verificación pública</h3><p>Facilitá la consulta de autenticidad de las certificaciones emitidas.</p></article></div>
 <p class="wl-b2b-note">Imágenes ilustrativas; no son capturas del sistema ni documentos válidos.</p>`;
 const main=panel.querySelector(".wl-b2b-primary");main.href=href.href;
 const disclosure=document.createElement("details");disclosure.className="wl-b2b-details";disclosure.id="wl-b2b-programa";
 const summary=document.createElement("summary");summary.textContent="Ver el programa institucional completo";disclosure.append(summary);
 // Only move the existing content container, preserving its nodes, links and event listeners.
 const legacy=Array.from(section.children).find(el=>el.contains(existing));
 if(!legacy)return;
 legacy.querySelectorAll("[data-aos]").forEach(el=>{el.removeAttribute("data-aos");el.classList.remove("aos-init","aos-animate");});
 section.append(panel,disclosure);disclosure.append(legacy);
 panel.querySelector(".wl-b2b-secondary").addEventListener("click",()=>{disclosure.open=true;summary.focus({preventScroll:true});disclosure.scrollIntoView({block:"start",behavior:matchMedia("(prefers-reduced-motion: reduce)").matches?"auto":"smooth"});});
 disclosure.addEventListener("toggle",()=>{if(disclosure.open)requestAnimationFrame(()=>window.AOS?.refreshHard?.());});
 document.documentElement.classList.add("wl-b2b-pilot");
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();