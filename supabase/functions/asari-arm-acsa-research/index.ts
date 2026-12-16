const MODEL="gemini-3.5-flash-lite";
const origins=new Set(["https://instructormap.github.io","https://remaep.com","https://www.remaep.com"]);
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get("origin")||"";
 const headers:Record<string,string>={"Content-Type":"application/json","Cache-Control":"no-store, private","Vary":"Origin","X-Content-Type-Options":"nosniff"};
 if(origins.has(origin)){headers["Access-Control-Allow-Origin"]=origin;headers["Access-Control-Allow-Headers"]="authorization, apikey, x-client-info, content-type";headers["Access-Control-Allow-Methods"]="POST, OPTIONS";}
 const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
 if(origin&&!origins.has(origin))return reply({state:"forbidden"},403);
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply({state:"method_not_allowed"},405);
 const auth=req.headers.get("authorization")||"",base=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY");
 if(!/^Bearer [A-Za-z0-9_.-]+$/.test(auth))return reply({state:"unauthorized"},401);
 if(!base||!anon)return reply({state:"configuration_missing"},503);

 const rpc=async(op:string)=>{
 const res=await fetch(base+"/rest/v1/rpc/asari_arm_acsa_research",{method:"POST",headers:{apikey:anon,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({p_op:op}),signal:AbortSignal.timeout(7000)});
 if(!res.ok)throw Error("access_or_database");return await res.json();};
 try{
 const raw=await req.text();if(raw.length>128)return reply({state:"invalid_request"},400);
 const op=JSON.parse(raw)?.action;
 if(!["status","brave","gemini"].includes(op))return reply({state:"invalid_request"},400);
 const status=await rpc("status");
 if(status.state!=="ready")return reply({state:status.state});
 const bk=Deno.env.get("BRAVE_SEARCH_API_KEY"),gk=Deno.env.get("GEMINI_API_KEY");
 if(op==="status")return reply({...status,brave_key:!!bk,gemini_key:!!gk});
 if(op==="brave"){
 const key=bk;if(!key)return reply({state:"key_missing"});
 const query="Argentina cursos emergencias prehospitalarias paramédico socorrismo capacitación modalidad duración cuotas institutos";
 const reserve=await rpc("brave"); if(reserve.state!=="reserved")return reply({state:reserve.state});
 // Fixed host, no user-supplied URLs, no redirects, no automatic retry.
  const url=new URL("https://api.search.brave.com/res/v1/web/search");
  for(const [k,v] of Object.entries({q:query,country:"AR",search_lang:"es",ui_lang:"es-AR",count:"10",safesearch:"strict",result_filter:"web",text_decorations:"false"}))url.searchParams.set(k,v);
  let upstream:Response;
  try{upstream=await fetch(url,{headers:{Accept:"application/json","X-Subscription-Token":key},redirect:"error",signal:AbortSignal.timeout(10000)});}catch{return reply({state:"provider_unavailable",reserved:true});}
  if(!upstream.ok)return reply({state:"provider_error",provider_status:upstream.status,reserved:true});
  if(!upstream.headers.get("content-type")?.includes("application/json"))return reply({state:"invalid_provider_response",reserved:true});
  const reader=upstream.body?.getReader();if(!reader)return reply({state:"invalid_provider_response",reserved:true});
  let size=0;const chunks:Uint8Array[]=[];
  for(;;){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>524288){await reader.cancel();return reply({state:"response_limit",reserved:true});}chunks.push(value);}
  const bytes=new Uint8Array(size);let i=0;for(const chunk of chunks){bytes.set(chunk,i);i+=chunk.length;}
  let body;try{body=JSON.parse(new TextDecoder().decode(bytes));}catch{return reply({state:"invalid_provider_response",reserved:true});}
  const results:{title:string,url:string}[]=[];const seen=new Set<string>();
  const excluded=["facebook.com","instagram.com","linkedin.com","youtube.com","tiktok.com","x.com","twitter.com","wa.me","whatsapp.com","linktr.ee"];
  for(const item of (Array.isArray(body?.web?.results)?body.web.results:[]).slice(0,10)){
   try{if(typeof item.url!=="string"||typeof item.title!=="string")continue;const u=new URL(item.url);if(u.protocol!=="https:"||u.username||u.password||u.port||u.hostname.length>150||u.href.length>1000||!u.hostname.endsWith(".ar")||excluded.some(d=>u.hostname===d||u.hostname.endsWith("."+d)))continue;u.hash="";u.search="";const domain=u.hostname.replace(/^www\./,"");if(seen.has(domain))continue;seen.add(domain);results.push({title:item.title.slice(0,180),url:u.href});}catch{}
  }
  // Neither response content nor URLs are written to SQL, logs, cache, or analytics.
  return reply({state:"completed",results,month_reserved:reserve.month_reserved,storage:"transient_only",attribution:"Brave Search API"});
 
 }
 const key=gk;if(!key)return reply({state:"key_missing"});
 const reserved=await rpc("gemini");if(reserved.state!=="reserved")return reply({state:reserved.state});
 const outcome=(state:string,provider_status?:number)=>reply({state,provider_status,reserved:true});
 const prompt="Asesor educativo de ACSA en Argentina. Analizá estos conteos de menciones en observaciones públicas de oferta educativa de los últimos treinta días: "+JSON.stringify(reserved.facts)+". Son menciones superpuestas, no cuotas de mercado ni demanda. Sin inferir precios, avales o resultados, sugerí una hipótesis para la oferta de cursos de emergencias de ACSA, una limitación de la muestra y una pregunta para validar con alumnos. Solo JSON en español con summary, limitation y question, una frase por campo de hasta 220 caracteres sin enlaces ni datos personales.";
 let upstream:Response;
 try{upstream=await fetch("https://generativelanguage.googleapis.com/v1beta/models/"+MODEL+":generateContent",{method:"POST",headers:{"x-goog-api-key":key,"Content-Type":"application/json"},body:JSON.stringify({contents:[{role:"user",parts:[{text:prompt}]}],generationConfig:{temperature:0.2,maxOutputTokens:1024,responseMimeType:"application/json",responseSchema:{type:"OBJECT",properties:{summary:{type:"STRING"},limitation:{type:"STRING"},question:{type:"STRING"}},required:["summary","limitation","question"]}}}),redirect:"error",signal:AbortSignal.timeout(20000)});}catch{return outcome("provider_unavailable");}
 if(!upstream.ok)return outcome("provider_error",upstream.status);
 const rawResponse=await upstream.text();if(rawResponse.length>65536)return outcome("invalid_response",200);
 let parsed;try{const body=JSON.parse(rawResponse);const c=body.candidates?.[0];if(c?.finishReason!=="STOP")return outcome("incomplete_response",200);parsed=JSON.parse((c.content?.parts||[]).filter((x:{thought?:boolean;text?:string})=>!x.thought&&typeof x.text==="string").map((x:{text:string})=>x.text).join(""));}catch{return outcome("invalid_response",200);}
 const safe:Record<string,string>={};for(const k of ["summary","limitation","question"]){const v=parsed?.[k];if(typeof v!=="string"||v.length<2||v.length>300||/https?:|@|[<>]/i.test(v))return outcome("invalid_response",200);safe[k]=v;}
 
 return reply({state:"completed",model:MODEL,advice:safe,daily:reserved.daily,monthly:reserved.monthly,notice:"Recomendación consultiva; no cambia evidencia, puntajes ni permisos."});
 }catch{return reply({state:"access_or_database_error"},403);}
});