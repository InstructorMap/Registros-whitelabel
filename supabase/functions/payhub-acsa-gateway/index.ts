// ASARI PayHub: ACSA read-only provider bridge. No payment, enrollment or registry writes.
// The ACSA key is the same PUBLIC client key used in student-client.mjs, not a service key.
const acsaBase="https://mlqnagmbbtmcounefmvz.supabase.co",acsaPublic="sb_publishable_1PZCiOgKGRJfOPAxBRrWWA_5gWzRhWq";
const uuid=(s:unknown):s is string=>typeof s==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(s);
const numeric=(s:unknown)=>/^[0-9]{1,24}$/.test(String(s??""));
function response(data:unknown,status=200){return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}})}
async function acsa(path:string,bearer:string){const r=await fetch(acsaBase+path,{headers:{apikey:acsaPublic,Authorization:bearer},redirect:"error",signal:AbortSignal.timeout(8000)});if(!r.ok)throw Error("acsa_auth");return r.json()}
function cents(v:unknown){if(typeof v!=="number"||!Number.isFinite(v)||v<0)return null;const n=Math.round(v*100);return Number.isSafeInteger(n)&&Math.abs(v*100-n)<0.001?n:null}
async function verifyPayment(orderId:string,bearer:string){
 // The source order is loaded from YUNA, never supplied by the browser.
 const proof=await fetch(acsaBase+"/functions/v1/acsa-payhub-order-evidence",{method:"POST",headers:{Authorization:bearer,"Content-Type":"application/json"},body:JSON.stringify({action:"order_evidence",orderId}),redirect:"error",signal:AbortSignal.timeout(18000)});
 if(proof.status===404)return response({error:"order_not_bound"},404);
 if(!proof.ok)return response({error:"evidence_unavailable"},503);
 const e=await proof.json();
 if(e.orderId!==orderId||!uuid(e.chargeId)||!numeric(e.paymentId)||!numeric(e.collectorId)||e.currency!=="ARS"||!Number.isSafeInteger(e.amountCents)||e.amountCents<=0||!["paid","review"].includes(e.localOrderStatus)||!["paid","review"].includes(e.localChargeStatus))return response({error:"invalid_evidence"},409);
 const token=Deno.env.get("MP_ACCESS_TOKEN")||"",configured=Deno.env.get("MP_COLLECTOR_ID")||"";
 if(!token||token.startsWith("TEST-"))return response({error:"merchant_unverified"},503);
 const who=await fetch("https://api.mercadopago.com/users/me",{headers:{Authorization:"Bearer "+token},redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!who.ok)return response({error:"merchant_unverified"},503);
 const m=await who.json(),expected=String(m?.id??"");
 if(!numeric(expected)||m?.site_id!=="MLA"||(Array.isArray(m?.tags)&&m.tags.includes("test_user"))||(configured&&configured!==expected)||String(e.collectorId)!==expected)return response({error:"merchant_unverified"},503);
 const r=await fetch("https://api.mercadopago.com/v1/payments/"+e.paymentId,{headers:{Authorization:"Bearer "+token},redirect:"error",signal:AbortSignal.timeout(10000)});
 if(!r.ok)return response({error:"provider_unavailable"},503);
 const d=await r.json(),paid=cents(d.transaction_amount),refund=cents(d.transaction_amount_refunded??0);
 if(String(d.id)!==String(e.paymentId)||d.live_mode!==true||d.currency_id!=="ARS"||![orderId,"acsa-live-"+orderId].includes(d.external_reference)||String(d.collector_id)!==expected||paid!==e.amountCents||refund===null||refund>paid)return response({error:"payment_mismatch"},409);
 const status=String(d.status||"");
 const approved=status==="approved"&&refund===0&&d.status_detail!=="partially_refunded";
 const classification=refund>0?(refund===paid?"refunded":"partial_refund"):status==="charged_back"?"charged_back":status==="refunded"||status==="cancelled"?"review":approved?"approved":"review";
 return response({provider:"asari-payhub",project:"acsa",orderId,chargeId:e.chargeId,paymentId:String(e.paymentId),collectorId:expected,matched:true,classification,amountCents:paid,refundedCents:refund,localStatus:e.localOrderStatus,eligibleForReview:approved&&e.localOrderStatus==="paid"&&e.localChargeStatus==="paid"&&e.localPaymentStatus==="approved",executable:false,checkedAt:new Date().toISOString()});
}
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
 const b=await req.json();if(b?.action==="verify_payment"){if(!uuid(b.orderId))return response({error:"invalid_order"},400);return await verifyPayment(b.orderId,bearer)}if(b?.action!=="diagnostic")return response({error:"payhub_acsa_payments_disabled"},503);
 const token=Deno.env.get("MP_ACCESS_TOKEN")||"",secret=Deno.env.get("MP_WEBHOOK_SECRET")||"",expected=Deno.env.get("MP_COLLECTOR_ID")||"";
 let apiReachable=false,merchantIdentified=false,collectorMatches=false;
 if(token){try{const r=await fetch("https://api.mercadopago.com/users/me",{headers:{Authorization:"Bearer "+token},redirect:"error",signal:AbortSignal.timeout(8000)});if(r.ok){const m=await r.json();apiReachable=numeric(m?.id);merchantIdentified=apiReachable;collectorMatches=apiReachable&&numeric(expected)&&String(m.id)===expected}}catch{}}
 return response({provider:"asari-payhub",project:"acsa",configured:!!token,webhook:!!secret,collectorConfigured:numeric(expected),apiReachable,merchantIdentified,collectorMatches,liveEnabled:false,releaseApproved:false,checkoutReady:false,diagnosticOnly:true});
 }catch{return response({error:"diagnostic_unavailable"},503)}
});