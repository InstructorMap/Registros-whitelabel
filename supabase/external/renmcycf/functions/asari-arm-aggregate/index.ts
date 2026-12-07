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
Deno.serve(async req=>{
 if(req.method!=="POST")return reply({state:"method_not_allowed"},405);
 const token=(req.headers.get("authorization")||"").replace(/^Bearer /,"");
 if(!await authorized(token))return reply({state:"unauthorized"},401);
 try{return reply(await serviceRpc("asari_arm_monthly_aggregate",{}));}catch{return reply({state:"unavailable"},503);}
});