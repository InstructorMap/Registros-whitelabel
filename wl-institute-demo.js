/* Local-only interactive institutional demo. Never emits or queries a real certificate. */
(() => {
"use strict";
let installed=false;
function init(){
 if(installed||window.tenantSlugActivo!=="remaep"||!window.tenantConfigGlobal||!document.documentElement.classList.contains("wl-b2b-pilot"))return;
 const portal=document.querySelector(".wl-b2b-portal"), actions=portal?.querySelector(".wl-b2b-actions"), adhesion=actions?.querySelector(".wl-b2b-primary");
 if(!portal||!actions||!adhesion)return;
 installed=true;
 const section=document.createElement("section");section.id="wl-institute-demo";section.className="wl-demo";section.setAttribute("aria-labelledby","wl-demo-heading");
 section.innerHTML=`<h2 id="wl-demo-heading">Probá la experiencia institucional</h2>
 <p>Personalizá una muestra y recorré el proceso de validación. No necesitás registrarte.</p>
 <p class="wl-demo-notice">Demostración local · Sin validez documental · No se guardan ni envían los datos ingresados.</p>
 <div class="wl-demo-layout">
 <form class="wl-demo-form"><label>Nombre de tu institución<input name="instituto" maxlength="80" placeholder="Nombre de tu instituto" autocomplete="off"></label>
 <label>Nombre de la capacitación<input name="curso" maxlength="80" placeholder="Ej.: Primeros auxilios" autocomplete="off"></label>
 <button type="submit">Actualizar muestra</button><button type="reset">Restablecer</button></form>
 <div class="wl-demo-preview"><div class="wl-demo-certificate"><p class="wl-demo-watermark">MUESTRA · SIN VALIDEZ</p><p data-demo="instituto">Tu institución</p><h3>Certificado de formación</h3><p>Participante de demostración</p><strong data-demo="curso">Tu capacitación</strong><p>Identificador de prueba: DEMO-REMAEP</p><p class="wl-demo-watermark">NO ES UN CERTIFICADO EMITIDO</p></div>
 <div class="wl-demo-credential"><p class="wl-demo-watermark">CREDENCIAL DE MUESTRA</p><strong data-demo="instituto">Tu institución</strong><p>Participante de demostración</p><p data-demo="curso">Tu capacitación</p><small>Sin validez · DEMO-REMAEP</small></div></div></div>
 <div class="wl-demo-verify"><h3>Experimentá el validador</h3><p>Comprobá cómo se presenta el resultado de una consulta de certificado.</p><label for="wl-demo-code">Código de demostración</label><div class="wl-demo-verify-row"><input id="wl-demo-code" value="DEMO-REMAEP" maxlength="40" autocomplete="off" spellcheck="false"><button type="button" data-action="verify">Verificar muestra</button></div><div class="wl-demo-result" role="status" aria-live="polite" hidden></div>
 <p><a class="wl-demo-real" href="certificado.html?tenant=remaep">Ir al validador real (requiere un código auténtico)</a></p></div>
 <a class="wl-b2b-primary wl-demo-cta" data-cta="institutos-demo-adhesion">Consultar adhesión institucional</a>`;
 section.querySelector(".wl-demo-cta").href=adhesion.href;
 const form=section.querySelector("form");
 const result=section.querySelector(".wl-demo-result");
 const code=section.querySelector("#wl-demo-code");
 let state={instituto:"Tu institución",curso:"Tu capacitación"};
 const clean=(value,fallback)=>String(value||"").replace(/\s+/g," ").trim().slice(0,80)||fallback;
 function render(){
  for(const key of ["instituto","curso"])section.querySelectorAll('[data-demo="'+key+'"]').forEach(el=>el.textContent=state[key]);
  result.hidden=true;result.textContent="";
 }
 form.addEventListener("submit",e=>{e.preventDefault();const d=new FormData(form);state={instituto:clean(d.get("instituto"),"Tu institución"),curso:clean(d.get("curso"),"Tu capacitación")};render();});
 form.addEventListener("reset",()=>{state={instituto:"Tu institución",curso:"Tu capacitación"};code.value="DEMO-REMAEP";render();});
 section.querySelector('[data-action="verify"]').addEventListener("click",()=>{
  result.replaceChildren();const title=document.createElement("strong"), copy=document.createElement("p");
  const match=code.value.trim().toUpperCase()==="DEMO-REMAEP";
  title.textContent=match?"Muestra localizada — simulación":"Código de muestra no reconocido";
  copy.textContent=match?state.instituto+" · "+state.curso+". Este resultado no acredita ninguna formación real.":"Usá DEMO-REMAEP para probar el circuito. No se consultó el registro real.";
  result.append(title,copy);result.dataset.state=match?"sample":"unknown";result.hidden=false;
 });
 const launch=document.createElement("button");launch.type="button";launch.className="wl-b2b-secondary";launch.dataset.cta="institutos-abrir-demo";launch.textContent="Probar demostración";
 launch.addEventListener("click",()=>{section.querySelector("input").focus({preventScroll:true});section.scrollIntoView({block:"start",behavior:matchMedia("(prefers-reduced-motion: reduce)").matches?"auto":"smooth"});});
 actions.append(launch);portal.append(section);
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();