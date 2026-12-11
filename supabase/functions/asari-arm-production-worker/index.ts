const REPO="InstructorMap/Registros-whitelabel", AUD="asari-arm-production-v1", ISS="https://token.actions.githubusercontent.com";
const b64=(v:string)=>Uint8Array.from(atob(v.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(v.length/4)*4,"=")),c=>c.charCodeAt(0));
async function authorized(token:string){
 try{
 if(token.length>12000)return false;
 const parts=token.split(".");if(parts.length!==3||parts.some(x=>!x||!/^[A-Za-z0-9_-]+$/.test(x)))return false;
 const header=JSON.parse(new TextDecoder().decode(b64(parts[0]))),claims=JSON.parse(new TextDecoder().decode(b64(parts[1])));const now=Math.floor(Date.now()/1000);
 if(header.alg!=="RS256"||typeof header.kid!=="string"||claims.iss!==ISS||claims.aud!==AUD||claims.repository_id!=="1155725551"||claims.repository_owner_id!=="213810226"||claims.repository!==REPO||claims.ref!=="refs/heads/main"||claims.workflow_ref!==REPO+"/.github/workflows/asari-arm-production.yml@refs/heads/main"||claims.runner_environment!=="github-hosted"||!["schedule","workflow_dispatch","push"].includes(claims.event_name)||typeof claims.iat!=="number"||typeof claims.nbf!=="number"||typeof claims.exp!=="number"||claims.iat>now+30||claims.nbf>now+30||claims.exp<=now||claims.exp-claims.iat>600||claims.iat<now-600)return false;
 const resp=await fetch(ISS+"/.well-known/jwks",{redirect:"error",signal:AbortSignal.timeout(7000)});if(!resp.ok)return false;
 const jwks=await resp.json(),jwk=jwks.keys?.find((k:JsonWebKey)=>k.kid===header.kid&&k.kty==="RSA"&&(!k.alg||k.alg==="RS256")&&(!k.use||k.use==="sig"));if(!jwk)return false;
 const key=await crypto.subtle.importKey("jwk",jwk,{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["verify"]);
 return await crypto.subtle.verify("RSASSA-PKCS1-v1_5",key,b64(parts[2]),new TextEncoder().encode(parts[0]+"."+parts[1]));
 }catch{return false;}
}
const reply=(x:unknown,status=200)=>new Response(JSON.stringify(x),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
async function serviceRpc(name:string,body:Record<string,unknown>){
 const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!key)throw Error("configuration");
 const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{Authorization:"Bearer "+key,apikey:key,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(12000),redirect:"error"});
 if(!r.ok)throw Error("rpc_failed");return await r.json();
}
async function directoryRequest(provider:string){
 const query='[out:json][timeout:18][maxsize:16777216];nwr["amenity"~"^(school|college|university|training)$"]["name"~"(param.dic|socorrismo|primeros auxilios|emergencias m.dicas|formaci.n en salud)",i]["website"](-36.9,-60.5,-33.8,-56.7);out tags 40;';
 const url=new URL("https://"+provider+"/api/interpreter");url.searchParams.set("data",query);
 const r=await fetch(url,{headers:{"User-Agent":"ASARI ARM institutional directory pilot/1.0","Accept":"application/json"},signal:AbortSignal.timeout(25000),redirect:"error"});
 if(!r.ok)return {research_http:r.status,research_error:"upstream_http"};
 if(!r.headers.get("content-type")?.includes("json"))return {research_http:r.status,research_error:"invalid_content_type"};
 const reader=r.body?.getReader();if(!reader)return {research_http:r.status};const chunks:Uint8Array[]=[];let size=0;
 for(;;){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>300000){await reader.cancel();return {research_http:r.status,research_error:"response_limit"};}chunks.push(value);}
 const bytes=new Uint8Array(size);let pos=0;for(const c of chunks){bytes.set(c,pos);pos+=c.length;}
 let data;try{data=JSON.parse(new TextDecoder().decode(bytes));}catch{return {research_http:r.status,research_error:"invalid_json"};}
 if(!Array.isArray(data?.elements)||data.remark)return {research_http:r.status,research_error:"invalid_directory_payload"};
 // Store only institutional name and public website from the explicitly licensed directory, not contact tags.
 const elements=data.elements.slice(0,40).filter((x:Record<string,unknown>)=>["node","way","relation"].includes(String(x.type))).map((x:{id:number;type:string;tags?:{name?:string;website?:string}})=>({id:x.id,tags:{origin:x.type,name:String(x.tags?.name||"").slice(0,150),website:String(x.tags?.website||"").slice(0,600)}}));
 return {research_http:200,research_provider:provider,research_data:{elements}};
}
async function directory(){
 let failure:Record<string,unknown>={research_error:"network_or_read_error"};
 for(const provider of ["overpass.private.coffee","overpass-api.de"]){
  try{const result=await directoryRequest(provider);if("research_data" in result)return result;failure={...result,research_provider:provider};if(result.research_http===429)break;}
  catch(e){failure={research_provider:provider,research_error:e instanceof Error && (e.name==="TimeoutError"||e.name==="AbortError")?"timeout":"network_or_read_error"};}
 }
 return failure;
}
Deno.serve(async req=>{
 if(req.method!=="POST")return reply({state:"method_not_allowed"},405);
 const token=(req.headers.get("authorization")||"").replace(/^Bearer /,"");
 if(!await authorized(token))return reply({state:"unauthorized"},401);
 try{
 const reservation=await serviceRpc("asari_arm_worker",{p_op:"reserve",p_payload:{}});
 if(reservation.state!=="reserved")return reply({state:reservation.state});
 const payload:Record<string,unknown>={run_id:reservation.run_id};
 try{const r=await fetch("https://hiirhuohxpzsphlduypo.supabase.co/functions/v1/asari-arm-aggregate",{method:"POST",headers:{Authorization:"Bearer "+token},redirect:"error",signal:AbortSignal.timeout(15000)});if(r.ok){const x=await r.json();if(typeof x.period_start==="string"&&Number.isSafeInteger(x.renmcycf)&&Number.isSafeInteger(x.relam)){const m:Record<string,unknown>={period_start:x.period_start,renmcycf:x.renmcycf,relam:x.relam};const n=x.renmcycf_navigation;const keys=["sessions_month","events_month","clicks_month","heat_clicks_month","registry_entries_month"];if(n&&keys.every(k=>Number.isSafeInteger(n[k])&&n[k]>=0))m.renmcycf_navigation=Object.fromEntries(keys.map(k=>[k,n[k]]));payload.metrics=m;}}}catch{}
 if(reservation.research){try{Object.assign(payload,await directory());}catch(e){payload.research_error=e instanceof Error && (e.name==="TimeoutError"||e.name==="AbortError")?"timeout":"network_or_read_error";}
 if(payload.research_error)console.warn("ARM_DIRECTORY_FAILURE "+JSON.stringify({http:payload.research_http??null,reason:payload.research_error}));}
 const result=await serviceRpc("asari_arm_worker",{p_op:"finish",p_payload:payload});
 console.info("ARM_PRODUCTION_WORKER "+JSON.stringify({state:result.state,metrics:result.metrics,research:result.research}));
 return reply(result);
 }catch{return reply({state:"unavailable"},503);}
});