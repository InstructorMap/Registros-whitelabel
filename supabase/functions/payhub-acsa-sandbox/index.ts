// Mercado Pago test-only harness. Writes isolated audit evidence only.
const env=(key:string)=>Deno.env.get(key)||"";
const base="https://mlqnagmbbtmcounefmvz.supabase.co",pub="sb_publishable_1PZCiOgKGRJfOPAxBRrWWA_5gWzRhWq",hubBase="https://udvpgthitdxtkicenits.supabase.co";
const origins=new Set(["https://acsaedu.com.ar","https://www.acsaedu.com.ar","https://yuna-academy.vercel.app","https://instructormap.github.io"]);
const id=(v:unknown):v is string=>typeof v==="string"&&/^[0-9]{1,24}$/.test(v);
const reference=(v:unknown):v is string=>typeof v==="string"&&/^acsa-test-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const amount=1000;
function respond(req:Request,data:unknown,status=200){const origin=req.headers.get("origin")||"";return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","Vary":"Origin","Access-Control-Allow-Origin":origins.has(origin)?origin:"https://acsaedu.com.ar","Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS"}})}
async function json(url:string,token:string,method="GET",body?:unknown){const r=await fetch(url,{method,headers:{Authorization:"Bearer "+token,...(url.startsWith(base+"/")?{apikey:pub}:{}),"Content-Type":"application/json"},...(body===undefined?{}:{body:JSON.stringify(body)}),redirect:"error",signal:AbortSignal.timeout(15000)});if(!r.ok)throw Error("upstream_"+r.status);return r.json()}
async function admin(req:Request){const a=req.headers.get("authorization");if(!a?.startsWith("Bearer "))return false;try{const u=await json(base+"/auth/v1/user",a.slice(7));if(typeof u?.id!=="string"||!/^[0-9a-f-]{36}$/i.test(u.id)||!u.email_confirmed_at||u.is_anonymous)return false;const rows=await json(base+"/rest/v1/acsa_admins?select=user_id&user_id=eq."+encodeURIComponent(u.id),a.slice(7));return Array.isArray(rows)&&rows.length===1&&rows[0].user_id===u.id}catch{return false}}
function config(){const token=env("MP_TEST_ACCESS_TOKEN"),seller=env("MP_TEST_COLLECTOR_ID"),liveSeller=env("MP_COLLECTOR_ID"),liveToken=env("MP_ACCESS_TOKEN"),secret=env("MP_TEST_WEBHOOK_SECRET");return {token,seller,secret,enabled:env("PAYHUB_ACSA_SANDBOX_ENABLED")==="true",separate:!!token&&!!liveToken&&token!==liveToken&&id(seller)&&id(liveSeller)&&seller!==liveSeller&&!!secret&&!!env("MP_WEBHOOK_SECRET")&&secret!==env("MP_WEBHOOK_SECRET")}}
async function mp(path:string,c:ReturnType<typeof config>,method="GET",body?:unknown){if(!c.separate)throw Error("test_configuration_not_isolated");return json("https://api.mercadopago.com"+path,c.token,method,body)}
async function verifiedSeller(c:ReturnType<typeof config>){if(!c.separate)return false;const u=await mp("/users/me",c);return String(u?.id)===c.seller&&u?.site_id==="MLA"&&Array.isArray(u?.tags)&&u.tags.includes("test_user")}
function checkoutUrl(value:unknown){if(typeof value!=="string")throw Error("checkout_url");const u=new URL(value);if(u.protocol!=="https:"||!["www.mercadopago.com.ar","mercadopago.com.ar","www.mercadopago.com","mercadopago.com"].includes(u.hostname)||u.username||u.password)throw Error("checkout_url");return u.href}
async function inspect(pid:string,c:ReturnType<typeof config>){const p=await mp("/v1/payments/"+pid,c);if(String(p?.id)!==pid||p.live_mode!==false||String(p.collector_id)!==c.seller||p.currency_id!=="ARS"||!reference(p.external_reference)||Number(p.transaction_amount)!==amount)throw Error("not_acsa_test_payment");const refunded=Number(p.transaction_amount_refunded??0);if(!Number.isFinite(refunded)||refunded<0||refunded>amount)throw Error("refund_amount");return {test_only:true,reference:p.external_reference,payment_id:pid,status:refunded>0?"refunded":String(p.status),amount_ars:amount,refunded_ars:refunded}}
// The central project alone stores evidence. No external token is sent to the database.
async function audit(table:string,query="",body?:unknown){
 const service=env("SUPABASE_SERVICE_ROLE_KEY");if(!service)throw Error("audit_unavailable");
 const r=await fetch(hubBase+"/rest/v1/"+table+query,{method:body===undefined?"GET":"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Prefer:"resolution=ignore-duplicates,return=minimal"},...(body===undefined?{}:{body:JSON.stringify(body)}),redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!r.ok)throw Error("audit_unavailable");
 return body===undefined?await r.json():null;
}
async function observe(p:any,seller:string,source:string){
 const rows=await audit("payhub_acsa_pilot_preferences","?select=reference,collector_id,amount_cents&reference=eq."+encodeURIComponent(p.reference));
 if(!Array.isArray(rows)||rows.length!==1||rows[0].collector_id!==seller||rows[0].amount_cents!==100000)throw Error("unregistered_pilot");
 const cents=Math.round(p.refunded_ars*100);
 if(!Number.isSafeInteger(cents)||Math.abs(cents-p.refunded_ars*100)>0.001||!["approved","pending","in_process","authorized","rejected","cancelled","refunded","charged_back","in_mediation"].includes(p.status))throw Error("invalid_observation");
 await audit("payhub_acsa_pilot_observations","?on_conflict=reference,payment_id,source,status,refunded_cents",{reference:p.reference,payment_id:p.payment_id,source,status:p.status,refunded_cents:cents,test_only:true});
 const evidence=await audit("payhub_acsa_pilot_observations","?select=source,status,refunded_cents&reference=eq."+encodeURIComponent(p.reference)+"&payment_id=eq."+encodeURIComponent(p.payment_id));
 const webhook=Array.isArray(evidence)&&evidence.some((x:any)=>x.source==="signed_webhook"&&x.status===p.status&&x.refunded_cents===cents);
 return {...p,audit_recorded:true,signed_webhook_observed:webhook,approved_test_observed:p.status==="approved"&&cents===0&&webhook,productionWrites:false};
}
async function signature(req:Request,pid:string,secret:string){const requestId=req.headers.get("x-request-id");if(!secret||!requestId)return false;const fields=new Map((req.headers.get("x-signature")||"").split(",").map(x=>{const i=x.indexOf("=");return [x.slice(0,i).trim(),x.slice(i+1).trim()]}));const ts=fields.get("ts"),v1=fields.get("v1");if(!ts||!/^\d+$/.test(ts)||!v1||!/^[a-f0-9]{64}$/i.test(v1))return false;const enc=new TextEncoder(),key=await crypto.subtle.importKey("raw",enc.encode(secret),{name:"HMAC",hash:"SHA-256"},false,["verify"]);return crypto.subtle.verify("HMAC",key,Uint8Array.from(v1.match(/../g)!.map(x=>parseInt(x,16))),enc.encode("id:"+pid+";request-id:"+requestId+";ts:"+ts+";"))}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS"){const r=respond(req,null);return new Response(null,{headers:r.headers})}
 if(req.method!=="POST")return respond(req,{error:"method"},405);
 const c=config(),url=new URL(req.url);
 try{
 if(url.searchParams.get("acsa_test_notify")==="1"){
  if(!c.enabled||!c.separate)return respond(req,{error:"test_disabled"},503);
  const pid=url.searchParams.get("data.id");if(!id(pid)||!await signature(req,pid,c.secret))return respond(req,{error:"invalid_signature"},401);
  const b=await req.json();if(b?.type!=="payment"||String(b.data?.id)!==pid)return respond(req,{error:"invalid_notification"},400);
  if(!await verifiedSeller(c))return respond(req,{error:"seller_not_verified_as_test"},403);
  const p=await inspect(pid,c);
  const proof=await observe(p,c.seller,"signed_webhook");
  return respond(req,{received:true,test_only:true,reference:p.reference,status:p.status,audit_recorded:proof.audit_recorded});
 }
 const origin=req.headers.get("origin");if(origin&&!origins.has(origin))return respond(req,{error:"origin"},403);
 if(!await admin(req))return respond(req,{error:"forbidden"},403);
 const b=await req.json();
 if(b?.action==="diagnostic"){let sellerVerified=false;if(c.separate)try{sellerVerified=await verifiedSeller(c)}catch{}return respond(req,{test_only:true,credentialsConfigured:!!c.token,collectorConfigured:id(c.seller),webhookConfigured:!!c.secret,separate:c.separate,sellerVerified,enabled:c.enabled,ready:c.enabled&&sellerVerified,productionWrites:false})}
 if(!c.enabled||!c.separate||!await verifiedSeller(c))return respond(req,{error:"test_disabled_or_unverified_seller"},503);
 if(b?.action==="inspect"){if(!id(b.payment_id)||!reference(b.reference))return respond(req,{error:"invalid_test_reference"},400);const result=await inspect(b.payment_id,c);if(result.reference!==b.reference)return respond(req,{error:"reference_mismatch"},409);return respond(req,await observe(result,c.seller,"inspection"))}
 if(b?.action!=="create_preference"||b.confirmation!=="CREAR PREFERENCIA DE PRUEBA")return respond(req,{error:"explicit_test_confirmation_required"},400);
 const ref="acsa-test-"+crypto.randomUUID(),now=new Date(),expires=new Date(now.getTime()+3600000);
 const pref=await mp("/checkout/preferences",c,"POST",{items:[{id:ref,title:"ACSA - ENSAYO SIN VALOR ACADEMICO",quantity:1,currency_id:"ARS",unit_price:amount}],external_reference:ref,notification_url:hubBase+"/functions/v1/payhub-acsa-sandbox?acsa_test_notify=1&source_news=webhooks",expires:true,expiration_date_from:now.toISOString(),expiration_date_to:expires.toISOString(),payment_methods:{installments:1}});
 if(String(pref.collector_id)!==c.seller||typeof pref.id!=="string"||pref.external_reference!==ref)throw Error("preference_mismatch");
 const checkout=checkoutUrl(pref.init_point);
 await audit("payhub_acsa_pilot_preferences","",{reference:ref,preference_id:pref.id,collector_id:c.seller,amount_cents:100000,test_only:true,expires_at:expires.toISOString()});
 const registered=await audit("payhub_acsa_pilot_preferences","?select=reference,preference_id,collector_id,amount_cents&reference=eq."+encodeURIComponent(ref));
 if(!Array.isArray(registered)||registered.length!==1||registered[0].preference_id!==pref.id||registered[0].collector_id!==c.seller||registered[0].amount_cents!==100000)throw Error("audit_unavailable");
 return respond(req,{test_only:true,reference:ref,preference_id:pref.id,checkout_url:checkout,amount_ars:amount,expires_at:expires.toISOString(),audit_recorded:true});
 }catch{return respond(req,{error:"test_request_not_confirmed"},422)}
});
