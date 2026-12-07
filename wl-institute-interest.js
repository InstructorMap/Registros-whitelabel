/* Public interest form; formal adhesion remains independent. */
(() => {
"use strict";
let installed=false;
function init(){
 if(installed||window.tenantSlugActivo!=="remaep"||!window.tenantConfigGlobal||!document.documentElement.classList.contains("wl-b2b-pilot")||!["remaep.com","www.remaep.com"].includes(location.hostname))return;
 const portal=document.querySelector(".wl-b2b-portal"),actions=portal?.querySelector(".wl-b2b-actions"),adhesion=actions?.querySelector(".wl-b2b-primary");
 if(!portal||!actions||!adhesion)return;
 installed=true;
 const section=document.createElement("section");section.id="wl-institute-interest";section.className="wl-demo wl-interest";section.setAttribute("aria-labelledby","wl-interest-title");
 section.innerHTML=`<h2 id="wl-interest-title">¿Querés conocer las opciones para tu instituto?</h2><p>Dejanos un contacto y podremos orientarte. No implica contratar ni aceptar aranceles.</p>
 <form class="wl-interest-form"><label>Nombre del instituto<input name="institution" required minlength="2" maxlength="120" autocomplete="organization"></label>
 <label>Tu nombre<input name="name" required minlength="2" maxlength="100" autocomplete="name"></label>
 <label>Medio de contacto<select name="kind"><option value="whatsapp">WhatsApp</option><option value="email">Correo electrónico</option></select></label>
 <label>Dato de contacto<input name="contact" type="tel" required maxlength="160" autocomplete="tel" placeholder="+54 ..."></label>
 <label>¿Qué te interesa?<select name="interest"><option value="informacion">Recibir información</option><option value="certificados">Certificados digitales</option><option value="visibilidad">Visibilidad institucional</option><option value="ambos">Ambos servicios</option></select></label>
 <div hidden aria-hidden="true"><label>No completar<input name="website" tabindex="-1" autocomplete="off"></label></div>
 <label class="wl-interest-consent"><input name="consent" type="checkbox" required> Autorizo a REMAEP a guardar estos datos y contactarme por el medio elegido para responder esta consulta. Puedo solicitar que se eliminen o que dejen de contactarme a través del canal de atención del registro.</label>
 <button type="submit" data-cta="institutos-enviar-interes">Solicitar información</button>
 <p class="wl-interest-status" role="status" aria-live="polite"></p></form>
 <p class="wl-calc-hint">No solicitamos DNI, documentos ni pagos en este formulario.</p><p><a class="wl-demo-real wl-interest-adhesion">Si ya estás decidido, iniciar adhesión formal</a></p>`;
 section.querySelector(".wl-interest-adhesion").href=adhesion.href;
 const form=section.querySelector("form"),kind=form.elements.kind,contact=form.elements.contact,submit=form.querySelector("button"),status=section.querySelector(".wl-interest-status");
 function update(){const email=kind.value==="email";contact.type=email?"email":"tel";contact.autocomplete=email?"email":"tel";contact.placeholder=email?"nombre@instituto.com":"+54 ...";contact.setCustomValidity("");}
 kind.addEventListener("change",update);contact.addEventListener("input",()=>contact.setCustomValidity(""));
 let busy=false;
 form.addEventListener("submit",async e=>{
 e.preventDefault();if(busy||!form.reportValidity())return;
 const d=new FormData(form);const value=String(d.get("contact")).trim();
 if(kind.value==="whatsapp"&&!/^\+?[0-9]{8,15}$/.test(value.replace(/[\s().-]/g,""))){contact.setCustomValidity("Ingresá un teléfono válido con código de área.");contact.reportValidity();return;}
 busy=true;submit.disabled=true;status.textContent="Enviando consulta…";
 try{
 const response=await fetch("https://udvpgthitdxtkicenits.supabase.co/functions/v1/wl-institution-lead",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({institution:d.get("institution"),name:d.get("name"),kind:d.get("kind"),contact:value,interest:d.get("interest"),consent:d.get("consent")==="on",website:d.get("website")}),signal:AbortSignal.timeout(15000)});
 const result=await response.json();
 if(!response.ok||result.ok!==true){status.textContent=response.status===429?"Hay demasiadas consultas en este momento. Intentá más tarde.":"No pudimos registrar tu consulta. Revisá los datos o intentá nuevamente.";return;}
 form.reset();update();status.textContent="Consulta recibida. Gracias por tu interés. Conservamos tu contacto para responderte.";window.dispatchEvent(new Event("wl:institution-lead-accepted"));
 }catch{status.textContent="No pudimos confirmar el envío. Podés volver a intentarlo.";}finally{busy=false;submit.disabled=false;}
 });
 const launch=document.createElement("button");launch.type="button";launch.className="wl-b2b-secondary";launch.dataset.cta="institutos-abrir-consulta";launch.textContent="Solicitar información";launch.addEventListener("click",()=>{section.querySelector("input").focus({preventScroll:true});section.scrollIntoView({block:"start",behavior:"auto"});});
 actions.insertBefore(launch,actions.firstChild);const top=portal.querySelector(".wl-b2b-top");if(top)top.after(section);else portal.prepend(section);
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();