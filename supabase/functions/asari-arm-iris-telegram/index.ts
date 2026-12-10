import {parseUpdate,command,consentNotice,responseText} from "./adapter.js";
const json=(status:number,state:string)=>new Response(JSON.stringify({state}),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
const encoder=new TextEncoder();
function equal(a:string,b:string){const x=encoder.encode(a),y=encoder.encode(b);let d=x.length^y.length;for(let i=0;i<y.length;i++)d|=(x[i]||0)^y[i];return d===0;}
async function hashChat(secret:string,project:string,chat:number){const k=await crypto.subtle.importKey("raw",encoder.encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);const s=await crypto.subtle.sign("HMAC",k,encoder.encode(project+":"+chat));return Array.from(new Uint8Array(s),b=>b.toString(16).padStart(2,"0")).join("");}
Deno.serve(async req=>{
 if(req.method!=="POST")return json(405,"invalid");
 const webhook=Deno.env.get("IRIS_TELEGRAM_WEBHOOK_SECRET")||"",contextSecret=Deno.env.get("IRIS_TELEGRAM_CONTEXT_SECRET")||"",token=Deno.env.get("IRIS_TELEGRAM_BOT_TOKEN")||"",base=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
 if(!/^[A-Za-z0-9_-]{32,256}$/.test(webhook)||contextSecret.length<32||contextSecret===webhook||!/^\d{5,20}:[A-Za-z0-9_-]{20,100}$/.test(token)||!base||!key)return json(503,"unconfigured");
 if(!equal(req.headers.get("X-Telegram-Bot-Api-Secret-Token")||"",webhook))return json(403,"forbidden");
 if(!req.headers.get("content-type")?.startsWith("application/json"))return json(415,"invalid");
 try{
 const reader=req.body?.getReader();if(!reader)return json(400,"invalid");
 let size=0;const chunks:Uint8Array[]=[];for(;;){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>32768){await reader.cancel();return json(413,"invalid");}chunks.push(value);}
 const raw=new Uint8Array(size);let offset=0;for(const chunk of chunks){raw.set(chunk,offset);offset+=chunk.length;}
 const u=parseUpdate(JSON.parse(new TextDecoder().decode(raw)));if(!u)return json(200,"ignored");
 const project="remaep"; // First pilot: fixed trusted mapping; never accept project from a Telegram message.
 const h=await hashChat(contextSecret,project,u.chat),op=command(u.text);
 const headers={Authorization:"Bearer "+key,apikey:key,"Content-Type":"application/json"};
 const session=async(action:string,context:unknown={})=>{const r=await fetch(base+"/rest/v1/rpc/asari_arm_iris_telegram_session",{method:"POST",headers,body:JSON.stringify({p_op:action,p_project:project,p_chat_hash:h,p_update:u.update,p_context:context}),signal:AbortSignal.timeout(8000),redirect:"error"});if(!r.ok)throw Error("session unavailable");return await r.json();};
 const send=async(text:string)=>{const r=await fetch("https://api.telegram.org/bot"+token+"/sendMessage",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({chat_id:u.chat,text,link_preview_options:{is_disabled:true},protect_content:true}),redirect:"error",signal:AbortSignal.timeout(8000)});if(!r.ok)return false;return (await r.json()).ok===true;};
 if(op==="erase"){const x=await session("erase");if(x.state==="erased"&&x.reply_allowed===true)await send("Contexto de IRIS eliminado. Podés borrar tus mensajes desde Telegram. Para iniciar nuevamente, enviá /start.");return json(200,"erased");}
 const claim=await session("claim");if(claim.state!=="ready")return json(200,claim.state==="duplicate"?"duplicate":"disabled");
 let reply:string;
 if(op==="consent"){const x=await session("consent");if(x.state!=="ready")return json(200,"stale");reply="¡Gracias! Soy IRIS. ¿En qué puedo orientarte? Podés consultar categorías, aranceles, requisitos o el programa para instituciones. /nueva · /borrar";}
 else if(op==="start"||op==="help"||op==="unknown"||claim.consented!==true)reply=consentNotice;
 else if(op==="reset"){const x=await session("reset");if(x.state!=="ready")return json(200,"stale");reply="Contexto reiniciado. ¿En qué puedo orientarte?";}
 else{
 const r=await fetch(base+"/functions/v1/asari-arm-iris-core",{method:"POST",headers,body:JSON.stringify({project,query:u.text,session:claim.context}),redirect:"error",signal:AbortSignal.timeout(10000)});
 if(!r.ok)return json(200,"core_unavailable");
 const result=await r.json(),answer=responseText(result);if(!answer||result.project!==project||result.session?.project!==project)return json(200,"core_unavailable");
 const saved=await session("finish",result.session);if(saved.state!=="ready")return json(200,"stale");reply=answer;
 }
 // No background outreach. Recheck policy and claim ownership before any external response.
 const guard=await session("authorize");if(guard.state!=="ready")return json(200,"disabled");
 return json(200,await send(reply)?"replied":"delivery_unconfirmed");
 }catch{return json(503,"unavailable");}
});
