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
 const rpc=async(op:string,payload:Record<string,unknown>={})=>{
 const res=await fetch(base+"/rest/v1/rpc/asari_arm_gemini",{method:"POST",headers:{apikey:anon,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({p_op:op,p_payload:payload}),signal:AbortSignal.timeout(7000)});
 if(!res.ok)throw Error("access_or_database");return await res.json();};
 const outcome=(state:string,providerStatus?:number)=>{console.info("ARM_GEMINI_OUTCOME "+JSON.stringify({state,provider_status:providerStatus??null,model:MODEL}));return reply({state,provider_status:providerStatus??null,reserved:true});};
 try{
 const status=await rpc("status");if(status.state!=="ready")return reply({state:"unauthorized"},403);
 const key=Deno.env.get("GEMINI_API_KEY");
 const raw=await req.text();if(raw.length>512)return reply({state:"invalid_request"},400);
 let data;try{data=JSON.parse(raw);}catch{return reply({state:"invalid_request"},400);}
 if(data?.action==="status")return reply({...status,key_configured:!!key,model:MODEL});
 if(data?.action!=="analyze"||typeof data.candidate_id!=="string"||!/^[0-9a-f-]{36}$/i.test(data.candidate_id))return reply({state:"invalid_request"},400);
 if(!key)return reply({state:"key_missing"});
 if(!status.allowed||!status.enabled)return reply({state:"disabled"});
 const reserved=await rpc("reserve",{candidate_id:data.candidate_id});if(reserved.state!=="reserved")return reply({state:reserved.state});
 const f=reserved.facts;
 // Only three allowlisted values are sent. Never send candidate IDs, names, URLs, notes, metrics or credentials.
 if(f?.sector_fit!=="confirmed"||!["confirmed","unknown","no"].includes(f.certificates)||!["unknown","manual_confirmed","digital_confirmed"].includes(f.technology))return outcome("invalid_evidence");
 const facts={sector_fit:"confirmed",certificates:f.certificates,technology:f.technology};
 const prompt="Sos un asesor de capacitación institucional. Interpretá exclusivamente estos tres indicadores públicos anonimizados: "+JSON.stringify(facts)+". confirmed significa evidencia documentada, unknown significa desconocido, no significa ausencia documentada. El servicio que se está evaluando es REMAEP: emisión digital de diplomas y certificados verificables, validación y gestión de egresados. No se ofrece certificar competencias técnicas ni validar conocimientos del personal. Si la tecnología es desconocida, sugerí preguntar por el proceso actual de emisión, verificación o administración de certificados. Si es digital, sugerí evaluar complementariedad; si es manual, evaluar digitalización. Elaborá en español una estrategia comercial hipotética, una limitación y UNA pregunta específica sobre el proceso de certificación institucional, de 12 a 200 caracteres, sin números, contactos ni enlaces, terminada en signo de interrogación. No afirmes hechos nuevos, interés comercial, consentimiento, precios ni necesidad manual si es desconocida. No incluyas contactos, identidades ni enlaces. Devuelve únicamente JSON con summary, limitation y question, cada valor una frase de hasta 240 caracteres.";
 let upstream:Response;
 try{upstream=await fetch("https://generativelanguage.googleapis.com/v1beta/models/"+MODEL+":generateContent",{method:"POST",headers:{"x-goog-api-key":key,"Content-Type":"application/json"},body:JSON.stringify({contents:[{role:"user",parts:[{text:prompt}]}],generationConfig:{temperature:0.2,maxOutputTokens:1024,responseMimeType:"application/json",responseSchema:{type:"OBJECT",properties:{summary:{type:"STRING"},limitation:{type:"STRING"},question:{type:"STRING"}},required:["summary","limitation","question"]}}}),redirect:"error",signal:AbortSignal.timeout(20000)});}catch{return outcome("provider_unavailable");}
 if(!upstream.ok)return outcome("provider_error",upstream.status);
 const rawResponse=await upstream.text();if(rawResponse.length>65536)return outcome("invalid_response",200);
 let parsed;try{const body=JSON.parse(rawResponse);const c=body.candidates?.[0];if(c?.finishReason!=="STOP")return outcome("incomplete_response",200);parsed=JSON.parse((c.content?.parts||[]).filter((x:{thought?:boolean;text?:string})=>!x.thought&&typeof x.text==="string").map((x:{text:string})=>x.text).join(""));}catch{return outcome("invalid_response",200);}
 const safe:Record<string,string>={};for(const k of ["summary","limitation","question"]){const v=parsed?.[k];if(typeof v!=="string"||v.length<2||v.length>300||/https?:|@|[<>]/i.test(v))return outcome("invalid_response",200);safe[k]=v;}
 console.info("ARM_GEMINI_OUTCOME "+JSON.stringify({state:"completed",provider_status:200,model:MODEL}));
 return reply({state:"completed",model:MODEL,advice:safe,daily:reserved.daily,monthly:reserved.monthly,notice:"Recomendación consultiva; no cambia evidencia, puntajes ni permisos."});
 }catch{return reply({state:"access_or_database_error"},403);}
});