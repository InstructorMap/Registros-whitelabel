/* REMAEP pilot: public service metadata, canonical URLs and private-route indexing controls. */
(() => {
"use strict";
const base="https://remaep.com/";
const pages=Object.freeze({
 inicio:["Registro profesional e institucional","Conocé REMAEP, sus servicios de registro profesional, credenciales digitales y herramientas para instituciones."],
 profesionales:["Registro de profesionales y categorías","Consultá las categorías y los requisitos de matriculación privada de REMAEP."],
 institutos:["Certificados digitales para institutos de capacitación","Digitalizá certificados, gestioná egresados y ofrecé verificación pública mediante QR con REMAEP."],
 matriculacion:["Inscripción al registro profesional","Consultá los requisitos e iniciá tu solicitud de matriculación privada en REMAEP."],
 validacion:["Validación pública de matrículas","Consultá la autenticidad de credenciales emitidas por REMAEP."],
 institucional:["Información institucional","Conocé el registro, su propósito y sus procedimientos institucionales."],
 directorio:["Directorio profesional","Consultá el directorio público de REMAEP."],
 biblioteca:["Biblioteca institucional","Explorá los recursos de formación disponibles en REMAEP."],
 portal:["Portal científico","Consultá publicaciones y novedades del registro."],
 legajo:["Legajo digital","Acceso al legajo digital de matriculados."],
 seguimiento:["Seguimiento de trámites","Consultá el estado de una solicitud."]
});
const privateKeys=new Set(["legajo","seguimiento"]);
let installed=false;
function meta(name,value,property=false){
 const attr=property?"property":"name";
 let el=document.head.querySelector('meta['+attr+'="'+name+'"]');
 if(!el){el=document.createElement("meta");el.setAttribute(attr,name);document.head.append(el);}
 el.content=value;
}
function canonical(url){
 let el=document.head.querySelector('link[rel="canonical"]');
 if(!url){el?.remove();return;}
 if(!el){el=document.createElement("link");el.rel="canonical";document.head.append(el);}
 el.href=url;
}
function refresh(){
 const q=new URLSearchParams(location.search);
 const restricted=["preautorizadas","inscripcion","promo_hash","mat"].some(k=>q.has(k))||!!location.hash;
 const requested=q.get("servicio")||"inicio";
 const known=Object.prototype.hasOwnProperty.call(pages,requested);
 const key=known?requested:"inicio";
 const [heading,description]=pages[key];
 const noindex=restricted||privateKeys.has(key)||!known;
 const title=(restricted?"Acceso a trámite":heading)+" | REMAEP";
 const desc=restricted?"Acceso al servicio de registro.":description;
 const url=new URL(base);if(key!=="inicio")url.searchParams.set("servicio",key);
 document.title=title;meta("description",desc);
 meta("robots",noindex?"noindex, nofollow":"index, follow");
 canonical(noindex?null:url.href);
 meta("og:title",title,true);meta("og:description",desc,true);meta("og:type","website",true);meta("og:site_name","REMAEP",true);meta("og:url",noindex?base:url.href,true);
 meta("twitter:card","summary");meta("twitter:title",title);meta("twitter:description",desc);
}
function init(){
 if(installed||window.tenantSlugActivo!=="remaep"||!window.tenantConfigGlobal||!["remaep.com","www.remaep.com"].includes(location.hostname))return;
 installed=true;refresh();
 window.addEventListener("popstate",refresh);
 window.addEventListener("hashchange",refresh);
 window.addEventListener("wl:service-change",refresh);
}
function ready(){if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else queueMicrotask(init);}
window.addEventListener("tenantReady",ready);window.addEventListener("load",init,{once:true});ready();
})();