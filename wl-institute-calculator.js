/* Institutional commercial calculator. Published reference rates from alianzas.html; no payment or quote creation. */
(() => {
"use strict";
const tariffs=Object.freeze({remaep:Object.freeze({currency:"ARS",plans:{semestral:{months:6,total:1500000},anual:{months:12,total:2500000}},types:[{id:"seminario",label:"Seminarios",cost:3000},{id:"curso",label:"Cursos",cost:25000},{id:"diplomatura",label:"Diplomaturas",cost:40000},{id:"tecnicatura",label:"Tecnicaturas",cost:80000}]})});
let installed=false;
const integer=(v,max)=>Math.min(max,Math.max(0,Math.floor(Number(v)||0)));
function calculate(plan,rows,other){
 const volume=rows.reduce((n,r)=>n+r.quantity,0);
 const revenue=rows.reduce((n,r)=>n+r.quantity*r.price,0);
 const issuance=rows.reduce((n,r)=>n+r.quantity*r.cost,0);
 const fixed=plan.total/plan.months;
 const margin=revenue-issuance-fixed-other;
 return {volume,revenue,issuance,fixed,margin,periodRevenue:revenue*plan.months,periodCosts:(issuance+other)*plan.months+plan.total,periodMargin:(revenue-issuance-other)*plan.months-plan.total};
}
function init(){
 const config=tariffs[window.tenantSlugActivo];
 if(installed||!config||!window.tenantConfigGlobal||!document.documentElement.classList.contains("wl-b2b-pilot"))return;
 const portal=document.querySelector(".wl-b2b-portal"),actions=portal?.querySelector(".wl-b2b-actions"),adhesion=actions?.querySelector(".wl-b2b-primary");
 if(!portal||!actions||!adhesion)return;
 installed=true;
 const money=n=>new Intl.NumberFormat("es-AR",{style:"currency",currency:config.currency,maximumFractionDigits:0}).format(Math.abs(n)) .replace(/^/ ,n<0?"−":"");
 const section=document.createElement("section");section.id="wl-institute-calculator";section.className="wl-demo wl-calc";section.setAttribute("aria-labelledby","wl-calc-heading");
 section.innerHTML=`<h2 id="wl-calc-heading">Proyectá los números de tu instituto</h2>
 <p>Estimá cuánto invertirías y qué resultado económico podrías obtener según tus propias proyecciones.</p>
 <p class="wl-demo-notice">Aranceles de referencia del programa institucional publicados en alianzas.html. Sujetos a confirmación y actualización según las condiciones vigentes. No es una cotización ni una promesa de ingresos.</p>
 <form class="wl-calc-form">
 <fieldset><legend>Visibilidad institucional</legend><label for="wl-calc-plan">Elegí un plan para simular</label><select id="wl-calc-plan"><option value="semestral">Semestral — 6 meses</option><option value="anual">Anual — 12 meses</option></select><p class="wl-calc-planinfo"></p></fieldset>
 <fieldset><legend>Emisiones e ingresos mensuales</legend><p>Ingresá la cantidad de certificados y el importe que estimás percibir por cada uno. Podés dejar una categoría en cero. No dupliques ingresos ya incluidos en otros conceptos.</p><div class="wl-calc-rows"></div></fieldset>
 <label for="wl-calc-other">Otros costos mensuales estimados (ARS)</label><input id="wl-calc-other" type="number" min="0" max="1000000000" step="1" value="0" inputmode="numeric">
 <p class="wl-calc-hint">Incluí aquí impuestos, comisiones y otros gastos que quieras considerar.</p>
 <button type="reset">Restablecer escenario</button>
 </form>
 <div class="wl-calc-results" aria-live="polite" aria-atomic="true"></div>
 <p class="wl-calc-hint">Se supone un volumen constante durante todo el período. El costo del plan se prorratea para comparar resultados mensuales; el pago real se rige por el convenio. No se envían ni guardan tus estimaciones.</p>
 <div class="wl-b2b-actions"><a class="wl-b2b-primary wl-calc-adhesion" data-cta="institutos-calculadora-adhesion">Solicitar propuesta institucional</a><a class="wl-b2b-secondary wl-calc-tariffs">Ver condiciones y tarifas publicadas</a></div>`;
 const form=section.querySelector("form"),planSelect=section.querySelector("select"),other=section.querySelector("#wl-calc-other"),rows=section.querySelector(".wl-calc-rows"),results=section.querySelector(".wl-calc-results");
 for(const item of config.types){
 const row=document.createElement("div");row.className="wl-calc-row";
 row.innerHTML='<h3></h3><p class="wl-calc-unit"></p><label>Cantidad mensual<input data-field="quantity" type="number" min="0" max="100000" step="1" value="0" inputmode="numeric"></label><label>Ingreso estimado por certificado (ARS)<input data-field="price" type="number" min="0" max="1000000000" step="1" value="0" inputmode="numeric"></label>';
 row.querySelector("h3").textContent=item.label;row.querySelector(".wl-calc-unit").textContent="Costo unitario: "+money(item.cost);rows.append(row);
 }
 function render(){
 const plan=config.plans[planSelect.value]||config.plans.semestral;
 section.querySelector(".wl-calc-planinfo").textContent=money(plan.total)+" por "+plan.months+" meses · "+money(plan.total/plan.months)+" por mes (prorrateo)";
 const values=Array.from(rows.children).map((el,i)=>({quantity:integer(el.querySelector('[data-field="quantity"]').value,100000),price:integer(el.querySelector('[data-field="price"]').value,1000000000),cost:config.types[i].cost}));
 const result=calculate(plan,values,integer(other.value,1000000000));
 const entries=[["Certificados mensuales",String(result.volume)],["Ingresos mensuales estimados",money(result.revenue)],["Costo mensual de emisiones",money(result.issuance)],["Visibilidad mensual prorrateada",money(result.fixed)],["Otros costos mensuales",money(integer(other.value,1000000000))],["Resultado mensual estimado",money(result.margin)],["Ingresos del período",money(result.periodRevenue)],["Costos del período (incluye plan)",money(result.periodCosts)],["Resultado del período",money(result.periodMargin)]];
 results.replaceChildren();
 for(const [i,[label,value]] of entries.entries()){const card=document.createElement("div");card.className="wl-calc-metric";const title=document.createElement("span"),number=document.createElement("strong");title.textContent=label;number.textContent=value;if(i===5||i===8){card.dataset.result=(i===5?result.margin:result.periodMargin)>=0?"positive":"negative";}card.append(title,number);results.append(card);}
 }
 form.addEventListener("submit",e=>e.preventDefault());form.addEventListener("input",render);form.addEventListener("change",render);form.addEventListener("reset",()=>queueMicrotask(render));
 section.querySelector(".wl-calc-adhesion").href=adhesion.href;
 const tariffsUrl=new URL(adhesion.href);tariffsUrl.hash="precios";section.querySelector(".wl-calc-tariffs").href=tariffsUrl.href;
 const launch=document.createElement("button");launch.type="button";launch.className="wl-b2b-secondary";launch.dataset.cta="institutos-abrir-calculadora";launch.textContent="Simular costos e ingresos";launch.addEventListener("click",()=>{planSelect.focus({preventScroll:true});section.scrollIntoView({block:"start",behavior:matchMedia("(prefers-reduced-motion: reduce)").matches?"auto":"smooth"});});
 actions.append(launch);portal.append(section);render();
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();