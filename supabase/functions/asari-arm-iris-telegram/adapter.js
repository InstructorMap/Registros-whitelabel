/* Telegram transport only: IRIS Core owns institutional answers. */
export function parseUpdate(u,nowSeconds=Math.floor(Date.now()/1000)){
 const m=u?.message;
 if(!Number.isSafeInteger(u?.update_id)||u.update_id<0||!m||m.chat?.type!=="private"||m.from?.is_bot!==false||!Number.isSafeInteger(m.chat.id)||m.chat.id<=0||m.from.id!==m.chat.id||!Number.isSafeInteger(m.date)||m.date<nowSeconds-600||m.date>nowSeconds+60||typeof m.text!=="string"||m.forward_origin||m.via_bot)return null;
 const text=m.text.trim();if(!text||text.length>500)return null;
 return {update:u.update_id,chat:m.chat.id,text};
}
export function command(text){
 const t=text.trim().toLowerCase();
 if(/^\/start(?:\s+remaep)?$/.test(t))return "start";
 if(t==="/aceptar")return "consent";
 if(t==="/borrar"||t==="/stop")return "erase";
 if(t==="/nueva")return "reset";
 if(t==="/ayuda")return "help";
 if(t.startsWith("/"))return "unknown";
 return "query";
}
export const consentNotice="¡Hola! Soy IRIS, asistente de REMAEP. Para continuar, enviá /aceptar. Guardamos únicamente contexto temático y un identificador seudónimo para evitar duplicados durante 24 horas de inactividad. La limpieza se ejecuta cada hora. No envíes DNI, teléfonos, documentos, datos de salud ni contraseñas. /borrar elimina el contexto de IRIS; los mensajes en Telegram se gestionan allí. /nueva reinicia el tema.";
export function responseText(result){
 if(result?.state!=="ready"||typeof result.text!=="string"||!result.text.trim())return null;
 const extra="\n\nPortal oficial: https://remaep.com/\n/nueva · /borrar · /ayuda";
 return Array.from(result.text.trim()).slice(0,3600).join("")+extra;
}
