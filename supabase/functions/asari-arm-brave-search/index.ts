// Brave Search: transient operator-assisted discovery. No result persistence.
const topics:Record<string,string> = {
 paramedicos:"Argentina instituto formación paramédicos cursos certificación emergencias",
 socorrismo:"Argentina instituto capacitación socorrismo primeros auxilios certificados",
 salud:"Argentina academia capacitación emergencias salud cursos certificados",
 rescate:"Argentina instituto formación rescate medicina táctica cursos certificados",
 comunidades:"Argentina asociaciones comunidades jornadas paramédicos socorristas estudiantes instructores emergencias prehospitalarias"
};
const origins=new Set(["https://instructormap.github.io","https://remaep.com","https://www.remaep.com"]);
Deno.serve(async (req:Request)=>{
 const origin=req.headers.get("origin")||"";
 const headers:Record<string,string>={"Content-Type":"application/json","Cache-Control":"no-store, private","Vary":"Origin","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer"};
 if(origins.has(origin)){headers["Access-Control-Allow-Origin"]=origin;headers["Access-Control-Allow-Headers"]="authorization, apikey, x-client-info, content-type";headers["Access-Control-Allow-Methods"]="POST, OPTIONS";}
 const reply=(body:unknown,status=200)=>{
 const meta=body as {state?:string;reserved?:boolean;provider_status?:number;month_reserved?:number};
 // Only operational outcome, never queries, result content, URLs, tokens or response body.
 if(meta.reserved===true||meta.state==="completed")console.info("ARM_BRAVE_OUTCOME "+JSON.stringify({state:meta.state,provider_status:meta.provider_status??(meta.state==="completed"?200:null)}));
 return new Response(JSON.stringify(body),{status,headers});
 };
 if(origin&&!origins.has(origin))return reply({state:"forbidden"},403);
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply({state:"method_not_allowed"},405);
 const auth=req.headers.get("authorization")||"";
 if(!/^Bearer [A-Za-z0-9_.-]+$/.test(auth))return reply({state:"unauthorized"},401);
 const base=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY");
 if(!base||!anon)return reply({state:"configuration_missing"},503);
 const rpc=async(op:string,payload:Record<string,unknown>={})=>{
  const res=await fetch(base+"/rest/v1/rpc/asari_arm_brave",{method:"POST",headers:{apikey:anon,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({p_op:op,p_payload:payload}),signal:AbortSignal.timeout(7000)});
  if(!res.ok)throw new Error("access_or_database");
  return await res.json();
 };
 try{
  const status=await rpc("status");
  if(status.state!=="ready")return reply({state:"unauthorized"},403);
  const key=Deno.env.get("BRAVE_SEARCH_API_KEY");
  const raw=await req.text();
  if(raw.length>512)return reply({state:"invalid_request"},400);
  let data;try{data=JSON.parse(raw);}catch{return reply({state:"invalid_request"},400);}
  if(data?.action==="status")return reply({...status,key_configured:!!key});
  if(data?.action!=="search")return reply({state:"invalid_request"},400);
  const selected:unknown=Array.isArray(data.topics)?data.topics:[data.topic];
  if(!Array.isArray(selected)||selected.length<1||selected.length>5||selected.some(t=>typeof t!=="string"||!Object.hasOwn(topics,t)))return reply({state:"invalid_request"},400);
  const chosen=[...new Set<string>(selected)];
  const topicWords:Record<string,string>={paramedicos:"paramédicos",socorrismo:'socorrismo OR "primeros auxilios"',salud:'"emergencias médicas" OR "formación en salud"',rescate:'rescate OR "medicina táctica"',comunidades:'asociaciones OR comunidades OR jornadas'};
  const query=chosen.length===1?topics[chosen[0]]:chosen.includes("comunidades")?"Argentina (asociaciones OR comunidades OR jornadas) ("+chosen.filter(t=>t!=="comunidades").map(t=>topicWords[t]).join(" OR ")+")":"Argentina institutos capacitación cursos certificación ("+chosen.map(t=>topicWords[t]).join(" OR ")+")";
  const usageTopic=chosen.length===1?chosen[0]:"multiple";
  if(!key)return reply({state:"key_missing"});
  if(!status.allowed||!status.enabled)return reply({state:"disabled"});
  const reserve=await rpc("reserve",{topic:usageTopic});
  if(reserve.state!=="reserved")return reply({state:reserve.state});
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
 }catch{return reply({state:"access_or_database_error"},403);}
});