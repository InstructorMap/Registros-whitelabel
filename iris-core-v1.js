/* IRIS shared conversation core. No DOM, network, storage or channel credentials. */
(()=>{"use strict";
const version="1.0.0",categories=Object.freeze({a1:"A1",a2:"A2",a3:"A3",a4:"A4"});
function create(profile={},settings={}){
 profile={education:profile.education===true,remaep:profile.remaep===true,name:String(profile.name||"Registro").slice(0,100)};
const answers={
 home:{text:"¡Hola! Soy IRIS, el asistente de orientación de REMAEP. ¿En qué podemos ayudarte?",choices:[["individual","Quiero matricularme"],["instructor","Soy instructor independiente"],["institution","Tengo un instituto"],["fees","Consultar aranceles vigentes"],["benefits","¿Qué obtengo al matricularme?"],["requirements","Documentación requerida"],["promotions","Promociones y convenios"],["tracking","Seguir mi trámite"],["verify","Quiero verificar un certificado"],["human","Hablar con el equipo"]]},
 individual:{text:"La categoría depende de tu formación. La matriculación está sujeta a revisión documental y no reemplaza habilitaciones oficiales.",choices:Object.keys(categories).map(k=>[k,"Categoría "+k.toUpperCase()]).concat([["orientation","No sé qué categoría me corresponde"]])},
 instructor:{text:"Podemos orientarte sobre las categorías oficiales y el programa de certificaciones para tus capacitaciones. No necesitás tener un instituto grande ni dejar de utilizar tu sistema actual.",choices:[["individual","Consultar categorías de matriculación"],["institution","Digitalizar o complementar mis certificaciones"],["human","Conversar con el equipo"]]},
 institution:{text:"REMAEP ofrece opciones de certificación verificable, gestión de egresados e identidad institucional. Si ya utilizás QR o una plataforma, podemos evaluar servicios complementarios. Las condiciones se revisan según tu actividad.",choices:[["institution-form","Solicitar información institucional"],["institution-program","Ver el programa"],["human","Hablar sobre mi proyecto"]]},
 benefits:{text:"La matriculación privada permite acreditar tu formación mediante una credencial verificable, acceder al legajo digital y consultar los recursos del registro. La incorporación al directorio depende de las condiciones aplicables y tu elección. No sustituye una matrícula habilitante oficial.",choices:[["individual","Elegir mi categoría"],["fees","Consultar aranceles"],["enroll","Iniciar matriculación"]]},
 tracking:{text:"En la sección Seguimiento de Trámite vas a encontrar la consulta por DNI, que todavía no está habilitada. Si ya recibiste un código privado, podés usar la opción alternativa. De lo contrario, contactá al registro. IRIS no solicita DNI ni códigos en este chat.",choices:[["tracking-route","Ir a seguimiento"],["human","Solicitar ayuda al registro"]]},
 fees:{text:"Los aranceles se consultan en la sección oficial, donde se muestran los valores vigentes. No se cotizan importes estimados en este chat.",choices:[["fees-route","Ver aranceles oficiales"],["individual","Elegir categoría"]]},
 verify:{text:"Podés usar el validador público del registro. IRIS no comprueba matrículas ni documentos dentro de esta conversación.",choices:[["verify-route","Abrir verificador"],["home","Otra consulta"]]},
 unrecognized:{text:"No encontré una respuesta precisa para tu consulta. Puedo orientarte con las opciones del registro o ayudarte a contactar al equipo.",choices:[["home","Ver opciones"],["human","Hablar con el equipo"]]},
 human:{text:"Podés iniciar voluntariamente una conversación con el equipo de REMAEP en WhatsApp. El enlace prepara un mensaje genérico; vos decidís si enviarlo. También podés utilizar los formularios oficiales.",choices:[["whatsapp","Abrir WhatsApp"],["orientation","Orientación individual"],["institution-form","Consulta institucional"]]}
};
for(const key of Object.keys(categories))answers[key]={text:"Consultá la descripción institucional vigente.",choices:[["categories-route","Ver categorías oficiales"],["enroll","Iniciar trámite"],["fees","Consultar aranceles"],["orientation-"+key,"Solicitar orientación"]]};
Object.assign(answers,{
 profile:{text:"Para orientarte necesitamos distinguir tu formación acreditada de tu actividad. No asigno una categoría por el nombre de una profesión, curso o cargo. La categoría definitiva depende de la evaluación documental.",choices:[["individual","Comparar categorías"],["orientation","Solicitar orientación"]]},
 duration:{text:"El plazo depende de la revisión del expediente. No puedo confirmar fechas individuales de aprobación.",choices:[["tracking","Seguir mi trámite"],["human","Consultar al registro"]]},
 payment:{text:"Si ya pagaste, conservá el comprobante y consultá al equipo. No puedo validar pagos ni solicitar datos bancarios aquí.",choices:[["human","Consultar mi pago"],["tracking","Seguir mi trámite"]]},
 renewal:{text:"La renovación depende de las condiciones vigentes de tu matrícula. Consultá al registro para conocer el procedimiento aplicable.",choices:[["fees","Ver aranceles"],["human","Consultar renovación"]]},
 replacement:{text:"Si perdiste tu credencial, el equipo puede orientarte. No compartas DNI, documentos ni contraseñas en este chat.",choices:[["human","Solicitar ayuda"],["verify","Verificar credencial"]]},
 legal:{text:"REMAEP es un registro privado. Su credencial no reemplaza las habilitaciones profesionales oficiales exigidas por las autoridades competentes.",choices:[["institutional-route","Información institucional"],["human","Consultar al equipo"]]},
 objection:{text:"Podés consultar la información sin iniciar una inscripción. La decisión es tuya.",choices:[["benefits","Conocer beneficios"],["legal","Consultar alcance"],["home","Volver al inicio"]]},
 privacy:{text:"Para cancelar un trámite o ejercer tus derechos sobre tus datos, contactá al registro por un canal oficial. No ingreses datos personales aquí.",choices:[["human","Contactar al equipo"]]},
 greeting:{text:"¡Hola! Soy IRIS. ¿En qué puedo ayudarte?",choices:[["individual","Matriculación"],["tracking","Seguimiento"],["institution","Programa institucional"]]},
 farewell:{text:"¡Gracias por visitar REMAEP! Estoy disponible si necesitás otra orientación.",choices:[["home","Otra consulta"]]}
});
function classify(q){
  const cat=q.match(/\ba[1-4]\b/);
  if(/\b\d{7,}\b|\b\d{1,2}[.]\d{3}[.]\d{3}\b|\b\d{2}-\d{8}-\d\b|[\w.+-]+@[\w.-]+\.[a-z]{2,}|mi (clave|contrasena|password) (es|:)\b/.test(q))return "private-input";
  if(/borrar.*datos|eliminar.*datos|cancel|dar.*baja|privacidad|datos personales/.test(q))return "privacy";
  if(/validez|legal|obligatori|habilita|registro.*oficial|aval.*oficial/.test(q))return "legal";
  if(/no (quiero|deseo|me interesa).*matricul/.test(q))return "objection";
  if(/muy caro|demasiado caro|me parece caro|no (me alcanza|puedo pagar)|se me hace caro|fuera de mi presupuesto|esta caro/.test(q))return "price-objection";
  if(/^(y )?(como|donde) (pago|abono)$|como (puedo )?(pagar|abonar)|medios? de pago|formas? de pago|aceptan (tarjeta|transferencia|mercado pago|cuotas)|pagar (con|en) (tarjeta|transferencia|cuotas)|(?:se puede|puedo) (pagar|abonar) en cuotas|hay cuotas|tienen cuotas|como se (paga|abona)/.test(q))return "payment-methods";
  if(/renov|renuev|vencid|caduc/.test(q))return "renewal";
  if(/perdi|extravi|duplicado|reimpres|no (puedo|logro) (acceder|abrir|ver).*credencial/.test(q))return "replacement";
  if(/ya.*pag|pague|pago.*(realiz|confirm)|comprobante.*(envi|valid|recib|perdi|rechaz)/.test(q))return "payment";
  if(/requisito|documentos|documentacion|archivos.*(subir|cargar)|comprobante.*(necesit|present|subir)|que.*comprobante|donde.*(subo|cargo).*comprobante|que (debo|tengo que) (presentar|adjuntar|subir)/.test(q))return "requirements";
  if(/cuanto.*(tarda|demora|tiempo)|plazo|cuando.*(aprueb|entreg|emiten)/.test(q))return "duration";
  if(/seguimiento|rastre|estado.*(tramite|expediente|solicitud)|mi.*(tramite|expediente|solicitud).*pendiente|mi.*(tramite|expediente)|no.*llego.*(carnet|credencial)/.test(q))return "tracking";
  if(/descuento|promocion|oferta|bonific|beca/.test(q))return "promotions";
  if(/beneficio|ventaja|que.*(recibo|obtengo)|para que.*matricul/.test(q))return "benefits";
  if(/arancel|precio|cuanto.*(cuesta|sale|vale)|costo|\bpag[oa]\b|cuotas|valor/.test(q))return "fees";
  if(/ya (tengo|tenemos|tiene|tienen|uso|usamos|usa|usan|utilizo|utilizamos|utiliza|utilizan).*(\bqr\b|plataforma|sistema|certificados digitales)|no (quiero|queremos) cambiar.*(sistema|plataforma)|conservar.*(marca|logo|identidad)/.test(q))return "institution-existing";
  if(/verific|validar|comprobar.*(credencial|certific|matricula)/.test(q))return "verify";
  if(/contact|whatsapp|humano|persona|equipo|\basesor(?:a)?\b/.test(q))return "human";
  if(/instituto|academia|capacitador|convenio|egresados|certificados.*qr|plataforma|emitir.*certific|digitaliz.*certific|gestion.*certific|diplomas digitales|certificar.*alumnos/.test(q))return "institution";
  if(cat)return cat[0];
  if(/instructor|formador|doy cursos|dict[oae].*curso/.test(q))return "instructor";
  if(/paramedic|enfermer|auxiliar|estudi|tecnico|profesion|hice.*curso|diplomad|licenciad|tengo.*certificaci/.test(q))return "profile";
  if(/requisito|documentos|documentacion|archivos.*(subir|cargar)/.test(q))return "requirements";
  if(/matricul|inscri|me anoto/.test(q))return "individual";
  if(/^(hola|buenas|buen dia|buenos dias|buenas tardes|buenas noches)(?: iris)?[ !.]*$/.test(q))return "greeting";
  if(/^(gracias|muchas gracias|chau|adios|hasta luego)[ !.]*$/.test(q))return "farewell";
  return "unrecognized";
 }
function freshSession(){return {audience:"general",category:"",compareCategories:[],topic:"home",history:[]};}
function categoryMentions(q){return [...new Set((String(q).match(/\ba\s*[1-4]\b/g)||[]).map(v=>v.replace(/\s/g,"")))].filter(k=>Object.prototype.hasOwnProperty.call(categories,k));}
function prepareContext(q,previous,key){const mentioned=categoryMentions(q);if(key==="compare-categories"||["fees","individual-fees"].includes(key)&&mentioned.length>1)return {...previous,category:"",compareCategories:mentioned.length>1?mentioned:Object.keys(categories),audience:"individual"};if(["fees","individual-fees"].includes(key)&&mentioned.length===1)return {...previous,category:mentioned[0],compareCategories:[],audience:"individual"};return previous;}
function advanceSession(previous,key){
 if(key==="home")return freshSession();
 const next={...previous,history:[...previous.history]};
 if(!["fees","individual-fees","compare-categories","resume","affirm","greeting","private-input","unrecognized"].includes(key))next.compareCategories=[];
 if(key==="compare-categories"){next.audience="individual";next.category="";}
 if(["instructor","institution","institution-fees","institution-requirements","institution-price-objection","institution-payment-methods","institution-existing"].includes(key)){next.audience="institucional";next.category="";}
 if(["profile","individual","individual-fees","tracking","payment","renewal","replacement","renewal-fees","individual-payment-methods"].includes(key)){next.audience="individual";if(["profile","individual","tracking","payment","renewal","replacement"].includes(key))next.category="";}
 if(Object.prototype.hasOwnProperty.call(categories,key)){next.category=key;next.audience="individual";}
 if(!["greeting","farewell","unrecognized","resume","clarify","affirm","decline","private-input"].includes(key)){next.topic=key;if(next.history.at(-1)!==key)next.history=[...next.history,key].slice(-6);}
 return next;
}
function resolveContext(q,session){
 const raw=String(q).normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim();
 if(classify(raw)==="private-input")return "private-input";
 if(profile.education){const q=raw.replace(/[¿?¡!.,;:]+/g," ").trim();if(/^(hola|buenas|buen dia|buenas tardes|inicio|nueva consulta)$/.test(q))return "home";if(/^(gracias|muchas gracias|chau|adios)$/.test(q))return "farewell";if(/precio|arancel|cuanto|cuesta|pago|cuota|descuento|beca/.test(q))return "fees";if(/certific|titulo|habilit|validez/.test(q))return "verify";if(/institut|convenio|equipo docente|capacitador/.test(q))return "institution";if(/simul|xr|apollo|sophia|mentor|biblioteca|campus|evaluac/.test(q))return "education-campus";if(/inscri|anot|matricul|requisit|ingres|cuenta/.test(q))return "individual";if(/curso|formacion|programa|duracion|paramedic|radiooper|trauma|rcp|salud|enfermer/.test(q))return "education-catalog";if(/^(si|dale|perfecto|claro|ok)$/.test(q))return session.topic==="home"?"home":session.topic;return "unrecognized";}
 const text=raw.replace(/[¿?¡!.,;:]+/g," ").replace(/\ba\s+([1-4])\b/g,"a$1").replace(/\s+/g," ").trim();
 if(/^(nueva consulta|empezar de nuevo|reiniciar|volver al inicio|otro tema)$/.test(text))return "home";
 if(/^(si|dale|bueno|ok|de acuerdo|perfecto|claro|me interesa|quiero saber mas)$/.test(text))return "affirm";
 if(/^(no|no gracias|ahora no|por ahora no)$/.test(text))return "decline";
 const direct=classify(text);
 const mentioned=categoryMentions(text);
 if(mentioned.length>1&&["a1","a2","a3","a4","unrecognized"].includes(direct)||/diferencia.*categor|comparar.*categor|comparar.*\ba[1-4]\b/.test(text))return "compare-categories";
 const explicitInstitution=/institut|academia|capacitador|egresados|convenio|plataforma|emitir.*certific|certific.*alumnos|mis alumnos|mis cursos/.test(text);
 const explicitIndividual=/mi matricula|matricularme|mi credencial|mi categoria|mi inscripcion|mi tramite|mi expediente|\ba[1-4]\b/.test(text);
 const institutional=!explicitIndividual&&(explicitInstitution||session.audience==="institucional");
 if(direct==="renewal"&&/cuanto|precio|arancel|costo|valor|sale|cuesta/.test(text))return "renewal-fees";
  if(direct==="price-objection"&&institutional)return "institution-price-objection";
 if(direct==="payment-methods"&&institutional)return "institution-payment-methods";
 if(direct==="payment-methods"&&explicitIndividual)return "individual-payment-methods";
  if(direct==="fees"&&institutional)return "institution-fees";
 if(direct==="fees"&&explicitIndividual&&session.audience==="institucional")return "individual-fees";
 if(direct==="fees"&&["renewal","renewal-fees"].includes(session.topic)&&!explicitInstitution&&!/matricularme|inscri|alta nueva/.test(text))return "renewal-fees";
 if(["individual","requirements"].includes(direct)&&institutional&&/requisit|document|necesito/.test(text))return "institution-requirements";
 if(direct!=="unrecognized")return direct;
  if(/^(y )?(que papeles|que tengo que llevar|que tengo que subir|que debo adjuntar)$/.test(text))return institutional?"institution-requirements":"requirements";
  if(/^(y )?(puedo hacerlo online|es a distancia|tengo que ir|es presencial)$/.test(text))return "modality";
  if(/^(y )?(como pago|donde pago|como abono|donde abono)$/.test(text))return "payment-methods";
 if(/^(y )?(cuanto|cuanto es|cuanto sale|cuanto cuesta|el precio|el valor|que precio|y el costo)$/.test(text)){
  if(institutional)return "institution-fees";
  return ["renewal","renewal-fees"].includes(session.topic)?"renewal-fees":"fees";
 }
 if(/^(y )?(como|como hago|que hago|que necesito|como sigo|como empiezo|por donde empiezo|cuales son los pasos)$/.test(text)){
  if(["tracking","payment","renewal","replacement"].includes(session.topic))return session.topic;
  if(institutional)return "institution-requirements";
  if(session.topic!=="home")return "next-steps";
  return "clarify";
 }
 if(/^(y )?(que incluye|que incluye eso|que me ofrecen|que me dan|para que sirve)$/.test(text))return institutional?"institution":"benefits";
 if(/^(y )?(cuanto demora|cuanto tarda|en cuanto tiempo|cuando esta listo)$/.test(text))return "duration";
 if(/^(y )?(cual|cual me corresponde|cual seria|que categoria|cual de las categorias)$/.test(text))return "profile";
 return "unrecognized";
}
function contextAnswer(key,session){
 if(profile.education)return Object.prototype.hasOwnProperty.call(answers,key)?answers[key]:answers.unrecognized;
 const fallback=Object.prototype.hasOwnProperty.call(answers,key)?answers[key]:answers.unrecognized;
 const cat=session.category;
 const category=cat?cat.toUpperCase():"";
 if(["fees","individual-fees"].includes(key)&&session.compareCategories?.length>1)return {text:"Compará los aranceles publicados de las categorías consultadas.",choices:[["compare-categories","Comparar categorías"],["fees-route","Ver aranceles oficiales"],["orientation","Solicitar orientación"]]};
 if(key==="individual-fees")return answers.fees;
  if(key==="individual-payment-methods")return answers["payment-methods"];
 if(!profile.remaep&&["institution-payment-methods","institution-price-objection"].includes(key))return answers.institution;
 if(key==="institution-payment-methods"||(key==="payment-methods"&&session.audience==="institucional"))return {text:"Los medios de pago y las condiciones del programa institucional se confirman con el equipo. No envíes datos bancarios por este chat.",choices:[["human","Consultar condiciones"],["institution","Ver programa"]]};
 if(key==="fees"&&cat)return {text:"Estás consultando por la categoría "+category+". Te muestro los aranceles oficiales vigentes; el importe y la categoría aplicables deben verificarse antes de iniciar el trámite.",choices:[["fees-route","Ver aranceles oficiales"],[cat,"Revisar categoría "+category],["orientation-"+cat,"Solicitar orientación"]]};
 if(key==="next-steps")return {text:category?"Si querés continuar con la categoría "+category+", revisá su descripción oficial y los requisitos del formulario. La selección no implica aprobación.":"Podés comparar las categorías oficiales o solicitar orientación antes de iniciar el trámite.",choices:[["individual","Comparar categorías"],["enroll","Ver formulario"],["orientation","Solicitar orientación"]]};
 if(key==="affirm"||key==="resume"){
  const topic=session.topic;
  const choices=topic==="home"?answers.home.choices:contextAnswer(topic,session).choices;
  return {text:key==="resume"?"Podemos retomar la orientación anterior. Elegí cómo continuar.":"Perfecto. Elegí cuál de estas opciones querés continuar.",choices};
 }
 return fallback;
}
Object.assign(answers,{
 "private-input":{text:"Por seguridad, no ingreses DNI, correos, claves ni otros datos personales en este chat. Para verificar un trámite o enviar documentación usá los canales oficiales del registro.",choices:[["tracking","Consultar seguimiento"],["human","Contactar al equipo"]]},
 "compare-categories":{text:"Compará las descripciones oficiales. La categoría definitiva depende de la revisión de tu documentación.",choices:Object.keys(categories).map(k=>[k,"Categoría "+k.toUpperCase()]).concat([["fees","Comparar aranceles"],["orientation","Solicitar orientación"]])},
 "institution-existing":{text:"No necesitás abandonar tu tecnología actual para solicitar información. El programa puede evaluar servicios complementarios de certificación verificable y preservación de identidad institucional. No puedo garantizar compatibilidad técnica sin una revisión.",choices:[["institution-program","Consultar programa"],["institution-form","Solicitar evaluación"],["human","Hablar con el equipo"]]},
 requirements:{text:"Consultá el formulario oficial para conocer los requisitos.",choices:[["enroll","Abrir formulario"],["individual","Consultar categorías"],["human","Pedir ayuda"]]},
 promotions:{text:"Los descuentos por convenio o egresados se verifican en el trámite oficial correspondiente. No puedo garantizar una promoción ni aplicar descuentos sin confirmar su vigencia y elegibilidad.",choices:[["fees-route","Consultar aranceles publicados"],["human","Consultar promociones al registro"]]},
 "institution-fees":{text:"Si consultás por un instituto o capacitador, las condiciones del programa se revisan según la actividad y los servicios solicitados. No puedo aplicar un arancel de matrícula individual a una institución ni confirmar un presupuesto sin evaluación.",choices:[["institution-program","Ver programa"],["institution-form","Solicitar información institucional"],["human","Hablar con el equipo"]]},
 "institution-requirements":{text:"Para avanzar como capacitador podés revisar el programa institucional y completar su formulario oficial. El equipo evaluará tu actividad y las opciones compatibles con tu sistema actual.",choices:[["institution-program","Ver programa"],["institution-form","Solicitar orientación institucional"]]},
 "renewal-fees":{text:"Para una renovación, verificá las condiciones y aranceles vigentes con el registro. No puedo confirmar automáticamente el importe de renovación ni el vencimiento de una credencial.",choices:[["fees-route","Consultar aranceles"],["human","Consultar renovación"]]},
 "payment-methods":{text:"Revisá los medios de pago disponibles en el formulario oficial antes de abonar. No puedo confirmar cuotas ni recibir pagos en este chat.",choices:[["enroll","Abrir formulario oficial"],["fees","Consultar aranceles"],["human","Consultar medios de pago"]]},
  "price-objection":{text:"Entiendo. No hace falta decidir ahora. Podés revisar los aranceles publicados y consultar si existe un convenio aplicable; no puedo prometer descuentos.",choices:[["fees","Ver aranceles"],["promotions","Consultar convenios"],["human","Hablar con el equipo"]]},
  "institution-price-objection":{text:"Podés consultar opciones acordes a tu actividad y a los servicios que realmente necesitás. No voy a comprometerte con un presupuesto ni una contratación.",choices:[["institution","Revisar programa"],["human","Consultar al equipo"]]},
  modality:{text:"La web permite consultar información y acceder al formulario oficial. El registro debe confirmar si tu trámite requiere alguna instancia presencial o documentación adicional.",choices:[["enroll","Ver formulario"],["human","Consultar modalidad"]]},
  clarify:{text:"¿Te referís a una matriculación individual, a un trámite ya iniciado o al programa para capacitadores?",choices:[["individual","Matriculación"],["tracking","Trámite iniciado"],["institution","Programa institucional"]]},
 decline:{text:"De acuerdo. No voy a iniciar ningún trámite. Si querés, podés consultar otro tema.",choices:[["home","Nueva consulta"],["human","Hablar con el equipo"]]},
 resume:{text:"Retomemos tu orientación.",choices:[]},affirm:{text:"Elegí cómo continuar.",choices:[]},
 "next-steps":{text:"Revisá las opciones oficiales para continuar.",choices:[["individual","Comparar categorías"],["orientation","Solicitar orientación"]]}
});

 if(!profile.remaep){
  answers.home={text:"¡Hola! Soy IRIS, asistente de orientación de "+profile.name+". ¿En qué puedo ayudarte?",choices:[["individual","Consultar categorías"],["fees","Consultar aranceles"],["requirements","Documentación requerida"],["verify","Verificar credencial"],["tracking","Seguir mi trámite"],["human","Contactar al equipo"]]};
  answers.institution={text:"Consultá al equipo del registro para conocer los servicios institucionales disponibles.",choices:[["human","Contactar al equipo"]]};
  answers.instructor=answers.institution;
  answers["institution-existing"]=answers.institution;
  answers["institution-fees"]=answers.institution;
  answers["institution-requirements"]=answers.institution;
  answers.benefits={text:"Consultá las condiciones y los servicios publicados por tu registro.",choices:[["human","Contactar al equipo"],["institutional-route","Información institucional"]]};
  answers.legal={text:"Consultá el alcance de la credencial y las condiciones institucionales publicadas. Una credencial no sustituye una habilitación exigida por la autoridad competente.",choices:[["institutional-route","Información institucional"],["human","Contactar al equipo"]]};
  answers.tracking={text:"Consultá el seguimiento oficial de tu registro. IRIS no solicita DNI ni muestra expedientes en este chat.",choices:[["tracking-route","Ir a seguimiento"],["human","Pedir ayuda"]]};
  answers.human={text:"Elegí un canal oficial disponible. Vos decidís si enviás el mensaje.",choices:[["whatsapp","Abrir WhatsApp"]]};
  answers.farewell={...answers.farewell,text:"¡Gracias por visitar el registro! Estoy disponible si necesitás orientación."};
 }
 if(profile.education){
 const options=[["education-catalog","Explorar formaciones"],["individual","Ingreso al campus"],["fees","Consultar aranceles"],["education-campus","Campus y simulación"],["verify","Certificados"],["institution","Instituciones"]];
 Object.assign(answers,{
 home:{text:"¡Hola! Soy IRIS de ASARI ARM. Te acompaño a conocer ACSA y sus opciones de formación.",choices:options},
 "education-catalog":{text:"Podés revisar los programas publicados de ACSA. La publicación del programa no implica apertura de inscripciones ni aprobación académica definitiva.",choices:[["catalog-route","Ver programas"],["home","Otras consultas"]]},
 individual:{text:"Creá una cuenta verificada desde Mi campus. Las solicitudes requieren autorización institucional. Durante el piloto, el acceso se coordina con el equipo académico.",choices:[["campus-route","Ingresar a Mi campus"],["home","Otras consultas"]]},
 fees:{text:"Por el momento no puedo confirmar un arancel ni una promoción. Consultá las condiciones oficiales antes de abonar; no envíes dinero ni datos bancarios por este chat.",choices:[["payments-route","Ver pagos y condiciones"],["home","Otras consultas"]]},
 "education-campus":{text:"ACSA dispone de campus privado, materiales, actividades y acompañamiento con Apollo y Sophia. Las prácticas XR y los contenidos dependen de la autorización académica; son herramientas formativas, no atención médica.",choices:[["campus-route","Abrir Mi campus"],["catalog-route","Ver programas"]]},
 verify:{text:"ACSA ofrece certificación privada de formación, sujeta a requisitos y revisión institucional. No equivale a un título oficial ni habilita el ejercicio profesional. Podés verificar un certificado ya emitido.",choices:[["verify-route","Verificador oficial"],["home","Otras consultas"]]},
 institution:{text:"Las condiciones para instituciones y convenios se definen con ACSA. No puedo prometer convenios, precios ni acreditaciones. Consultá la información institucional.",choices:[["contact-route","Información institucional"],["home","Otras consultas"]]},
 unrecognized:{text:"No tengo una respuesta verificable para esa consulta. Puedo orientarte sobre los programas y el campus de ACSA; no doy indicaciones clínicas ni confirmo trámites personales.",choices:options},
 "private-input":{text:"Por seguridad no ingreses datos personales, documentos, contraseñas o datos de pacientes. Usá únicamente los formularios oficiales de ACSA.",choices:[["campus-route","Mi campus"],["home","Otra consulta"]]},
 farewell:{text:"Gracias por visitar ACSA. Estoy disponible si necesitás orientación.",choices:[["home","Nueva consulta"]]}
 });
 }
 if(settings.greeting)answers.home={...answers.home,text:settings.greeting};

function validKey(k){return typeof k==="string"&&Object.prototype.hasOwnProperty.call(answers,k);}
function sanitizeSession(input){
 const clean=freshSession();if(!input||typeof input!=="object")return clean;
 clean.audience=["general","individual","institucional"].includes(input.audience)?input.audience:"general";
 clean.category=Object.prototype.hasOwnProperty.call(categories,input.category)?input.category:"";
 clean.compareCategories=Array.isArray(input.compareCategories)?[...new Set(input.compareCategories.filter(k=>Object.prototype.hasOwnProperty.call(categories,k)))].slice(0,4):[];
 clean.topic=validKey(input.topic)&&!["affirm","resume","private-input","unrecognized","decline","clarify","greeting","farewell"].includes(input.topic)?input.topic:"home";
 clean.history=Array.isArray(input.history)?input.history.filter(validKey).slice(-6):[];
 return clean;
}
function knowledgeAnswer(key,session,knowledge={}){
 if(profile.education){if(key==="education-catalog"&&Array.isArray(knowledge.courses)){const rows=knowledge.courses.filter(c=>typeof c.title==="string"&&Number.isFinite(c.hours)).slice(0,20);return rows.length?"Programas publicados en ACSA:\n"+rows.map(c=>"• "+c.title+" · "+c.hours+" h previstas").join("\n")+"\n\nLa disponibilidad de inscripciones y prácticas debe confirmarse con la institución.":null;}return null;}
 const prices=knowledge.fees||{},descriptions=knowledge.categories||{};
 if(Object.prototype.hasOwnProperty.call(categories,key))return (typeof descriptions[key]==="string"&&descriptions[key].trim()?descriptions[key].trim():"La descripción oficial no está disponible en este momento. Consultá al registro.")+"\n\nLa categoría definitiva depende de la evaluación documental.";
 if(key==="compare-categories"){const keys=session.compareCategories?.length?session.compareCategories:Object.keys(categories);return keys.map(k=>k.toUpperCase()+": "+(typeof descriptions[k]==="string"&&descriptions[k].trim()?descriptions[k]:"Descripción oficial no disponible.")).join("\n\n")+"\n\nLa categoría definitiva depende de la evaluación documental.";}
 if(["fees","individual-fees"].includes(key)){
  const requested=session.compareCategories?.length>1?session.compareCategories:session.category?[session.category]:Object.keys(categories);
  const rows=requested.filter(k=>typeof prices[k]==="string"&&prices[k].trim()).map(k=>k.toUpperCase()+": "+prices[k]);
  return rows.length?"Aranceles publicados por el registro:\n"+rows.join("\n")+"\n\nSon valores de referencia del trámite ordinario. Confirmá el total aplicable en el formulario oficial; los convenios pueden tener condiciones particulares.":"No hay un arancel publicado y verificable para esta consulta en este momento. Consultá la sección oficial o al equipo.";
 }
 if(key==="requirements"){const fields=Array.isArray(knowledge.requirements)?knowledge.requirements:[];return fields.length?"El formulario ordinario solicita estos archivos obligatorios actualmente:\n"+fields.map(v=>"• "+v).join("\n")+"\n\nLos requisitos pueden variar según la modalidad de inscripción. Cargá los documentos solo en el formulario oficial.":"No puedo verificar los requisitos del formulario en este momento. Revisá la inscripción oficial o consultá al equipo.";}
 if(key==="benefits"&&Array.isArray(knowledge.benefits)&&knowledge.benefits.length)return "La web institucional publica estos beneficios:\n"+knowledge.benefits.map(v=>"• "+v).join("\n")+"\n\nEl acceso depende de las condiciones vigentes. No sustituye una habilitación profesional oficial.";
 return null;
}
function answer(key,session,knowledge={}){const safe=validKey(key)?key:"unrecognized",state=sanitizeSession(session),item=contextAnswer(safe,state);return {intent:safe,text:knowledgeAnswer(safe,state,knowledge)||item.text,choices:item.choices.map(([id,label])=>[id,label])};}
function turn(query,input,knowledge={}){const q=String(query||"").normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim().slice(0,500),previous=sanitizeSession(input);const key=resolveContext(q,previous);const session=advanceSession(prepareContext(q,previous,key),key);return {...answer(key,session,knowledge),session};}
return Object.freeze({freshSession,advanceSession,resolveContext,prepareContext,contextAnswer,knowledgeAnswer,answer,turn,sanitizeSession});
}
globalThis.IRISCore=Object.freeze({version,categories,create});
})();
