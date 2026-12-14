// ASARI PayHub: ACSA read-only provider bridge. No payment, enrollment or registry writes.
// The ACSA key is the same PUBLIC client key used in student-client.mjs, not a service key.
const acsaBase="https://mlqnagmbbtmcounefmvz.supabase.co",acsaPublic="sb_publishable_1PZCiOgKGRJfOPAxBRrWWA_5gWzRhWq";
const uuid=(s:unknown):s is string=>typeof s==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(s);
const numeric=(s:unknown)=>/^[0-9]{1,24}$/.test(String(s??""));
function response(data:unknown,status=200){return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}})}
async function acsa(path:string,bearer:string){const r=await fetch(acsaBase+path,{headers:{apikey:acsaPublic,Authorization:bearer},redirect:"error",signal:AbortSignal.timeout(8000)});if(!r.ok)throw Error("acsa_auth");return r.json()}
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return response({error:"method"},405);
 const bearer=req.headers.get("authorization");
 if(!bearer?.startsWith("Bearer "))return response({error:"auth_required"},401);
 try{
 const u=await acsa("/auth/v1/user",bearer);
 if(!uuid(u?.id)||!u.email_confirmed_at||u.is_anonymous)return response({error:"auth_required"},401);
 // Read the caller's own admin row under ACSA RLS; never trust client role claims.
 const admins=await acsa("/rest/v1/acsa_admins?select=user_id&user_id=eq."+u.id,bearer);
 if(!Array.isArray(admins)||admins.length!==1||admins[0].user_id!==u.id)return response({error:"forbidden"},403);
 const b=await req.json();if(b?.action!=="diagnostic")return response({error:"payhub_acsa_payments_disabled"},503);
 const token=Deno.env.get("MP_ACCESS_TOKEN")||"",secret=Deno.env.get("MP_WEBHOOK_SECRET")||"",expected=Deno.env.get("MP_COLLECTOR_ID")||"";
 let apiReachable=false,merchantIdentified=false,collectorMatches=false;
 if(token){try{const r=await fetch("https://api.mercadopago.com/users/me",{headers:{Authorization:"Bearer "+token},redirect:"error",signal:AbortSignal.timeout(8000)});if(r.ok){const m=await r.json();apiReachable=numeric(m?.id);merchantIdentified=apiReachable;collectorMatches=apiReachable&&numeric(expected)&&String(m.id)===expected}}catch{}}
 return response({provider:"asari-payhub",project:"acsa",configured:!!token,webhook:!!secret,collectorConfigured:numeric(expected),apiReachable,merchantIdentified,collectorMatches,liveEnabled:false,releaseApproved:false,checkoutReady:false,diagnosticOnly:true});
 }catch{return response({error:"diagnostic_unavailable"},503)}
});