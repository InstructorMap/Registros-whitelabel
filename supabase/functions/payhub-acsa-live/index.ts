// ACSA live Checkout Pro. Isolated from REMAEP; only signed server-to-server requests.
const base=Deno.env.get("SUPABASE_URL")||"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
const local="https://mlqnagmbbtmcounefmvz.supabase.co/functions/v1/acsa-payhub-settle";
const token=Deno.env.get("MP_ACCESS_TOKEN")||"",configuredSeller=Deno.env.get("MP_COLLECTOR_ID")||"",webhook=Deno.env.get("MP_WEBHOOK_SECRET")||"";
const uuid=(s:any)=>typeof s==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(s);
const num=(s:any)=>typeof s==="string"&&/^[0-9]{1,24}$/.test(s);
const answer=(x:any,status=200)=>new Response(JSON.stringify(x),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function json(url:string,auth:string,method="GET",body?:any,headers:Record<string,string>={}){const r=await fetch(url,{method,headers:{Authorization:"Bearer "+auth,"Content-Type":"application/json",...headers},...(body===undefined?{}:{body:JSON.stringify(body)}),redirect:"error",signal:AbortSignal.timeout(15000)});if(!r.ok)throw Error("upstream_"+r.status);const t=await r.text();return t?JSON.parse(t):null}
const db=(path:string,method="GET",body?:any,prefer?:string)=>json(base+"/rest/v1/"+path,service,method,body,{apikey:service,...(prefer?{Prefer:prefer}:{})});
const mp=(path:string,method="GET",body?:any)=>json("https://api.mercadopago.com"+path,token,method,body);
const table="payhub_acsa_live_orders";
const read=async(id:string)=>{const rows=await db(table+"?order_id=eq."+id);return rows.length===1?rows[0]:null};
const patch=(id:string,b:any,filter="")=>db(table+"?order_id=eq."+id+filter,"PATCH",{...b,updated_at:new Date().toISOString()},"return=representation");
async function mac(s:string){const m=await db("rpc/acsa_payhub_bridge_mac","POST",{p_payload:s});if(typeof m!=="string"||!(/^[a-f0-9]{64}$/).test(m))throw Error("bridge");return m}
function eq(a:string,b:string){if(a.length!==b.length)return false;let d=0;for(let i=0;i<a.length;i++)d|=a.charCodeAt(i)^b.charCodeAt(i);return d===0}
async function signed(raw:string,req:Request){const t=req.headers.get("x-acsa-time")||"",sig=req.headers.get("x-acsa-signature")||"";return /^\d{13}$/.test(t)&&Math.abs(Date.now()-Number(t))<300000&&/^[a-f0-9]{64}$/.test(sig)&&eq(sig,await mac("acsa-to-payhub\n"+t+"\n"+raw))}
function ready(){return !!token&&!token.startsWith("TEST-")}
async function merchant(){
 if(!ready())return {apiReachable:false,seller:"",matches:false};
 try{const u=await mp("/users/me"),id=String(u?.id??"");
 const valid=num(id)&&u?.site_id==="MLA"&&!(Array.isArray(u?.tags)&&u.tags.includes("test_user"));
 return {apiReachable:true,seller:valid?id:"",matches:valid&&(!configuredSeller||configuredSeller===id)};
 }catch{return {apiReachable:false,seller:"",matches:false}}
}
function checkout(value:any){const u=new URL(value);if(u.protocol!=="https:"||u.username||u.password||!["www.mercadopago.com.ar","mercadopago.com.ar","www.mercadopago.com","mercadopago.com"].includes(u.hostname))throw Error("url");return u.href}
async function validWebhook(req:Request,pid:string){const rid=req.headers.get("x-request-id")||"",parts=new Map((req.headers.get("x-signature")||"").split(",").map(s=>{const i=s.indexOf("=");return [s.slice(0,i).trim(),s.slice(i+1).trim()]}));const ts=parts.get("ts")||"",sig=parts.get("v1")||"";if(!webhook||!rid||!/^\d+$/.test(ts)||!(/^[a-f0-9]{64}$/i).test(sig))return false;const e=new TextEncoder(),key=await crypto.subtle.importKey("raw",e.encode(webhook),{name:"HMAC",hash:"SHA-256"},false,["verify"]);return crypto.subtle.verify("HMAC",key,Uint8Array.from(sig.match(/../g)!.map(s=>parseInt(s,16))),e.encode("id:"+pid+";request-id:"+rid+";ts:"+ts+";"))}
async function settle(body:any){const raw=JSON.stringify(body),t=String(Date.now()),signature=await mac("payhub-to-acsa\n"+t+"\n"+raw);const r=await fetch(local,{method:"POST",headers:{"Content-Type":"application/json","x-acsa-time":t,"x-acsa-signature":signature},body:raw,redirect:"error",signal:AbortSignal.timeout(15000)});if(!r.ok)throw Error("settlement_"+r.status);return await r.json()}
Deno.serve(async req=>{
 if(req.method!=="POST")return answer({error:"method"},405);
 try{
 const url=new URL(req.url);
 if(url.searchParams.get("acsa_notify")==="1"){
  if(!ready())return answer({error:"configuration"},503);
  const idHint=url.searchParams.get("acsa_order")||"",cap=url.searchParams.get("acsa_key")||"";
  if(!uuid(idHint)||!(/^[a-f0-9]{64}$/).test(cap)||!eq(cap,await mac("acsa-notify-v1:"+idHint)))return answer({error:"notification_auth"},401);
  const oHint=await read(idHint);if(!oHint||!oHint.preference_id)return answer({error:"not_bound"},503);
  const raw=await req.text();if(raw.length>16000)return answer({error:"size"},413);
  const b=JSON.parse(raw||"{}"),topic=String(b.type||url.searchParams.get("type")||url.searchParams.get("topic")||"");
  if(topic!=="payment")return answer({received:true});
  const pid=String(url.searchParams.get("data.id")||b.data?.id||url.searchParams.get("id")||"");
  if(!num(pid)||(b.data?.id!=null&&String(b.data.id)!==pid))return answer({error:"id"},400);
  if(webhook&&!await validWebhook(req,pid))return answer({error:"signature"},401);
  // As in REMAEP, notification is only a signal. The authoritative payment is read from MP.
  const p=await mp("/v1/payments/"+pid);
  const ref=String(p.external_reference||"");if(!ref.startsWith("acsa-live-"))return answer({received:true});
  const id=ref.slice(10);if(!uuid(id)||id!==idHint)return answer({error:"reference"},400);
  const o=oHint,seller=String(o.collector_id);if(!num(seller)||(configuredSeller&&configuredSeller!==seller))return answer({error:"merchant_mismatch"},409);
  const exact=Number(p.transaction_amount)*100,amount=Math.round(exact),rawRefund=Number(p.transaction_amount_refunded??0)*100,refund=Math.round(rawRefund);
  if(!Number.isSafeInteger(amount)||Math.abs(exact-amount)>0.001||Math.abs(rawRefund-refund)>0.001)return answer({error:"amount"},409);
  if(String(p.id)!==pid||p.live_mode!==true||p.currency_id!=="ARS"||String(p.collector_id)!==seller||o.collector_id!==seller||amount!==o.amount_cents||!Number.isSafeInteger(refund)||refund<0||refund>amount)return answer({error:"mismatch"},409);
  if(!o.preference_id||o.status==="creating")return answer({error:"not_bound"},503);
  const status=refund>0?"refunded":String(p.status);
  if(!["approved","pending","in_process","authorized","rejected","cancelled","refunded","charged_back","in_mediation"].includes(status))return answer({error:"payment_status"},409);
  const result=await settle({action:"settle",order_id:id,kind:o.kind,payment_id:pid,status,amount_cents:amount,refund_cents:refund,collector:seller});
  if(["activated","applied","already_applied"].includes(result.result)){
    if(o.status==="review"||(o.paid_payment_id&&o.paid_payment_id!==pid))await patch(id,{status:"review"});
    else await patch(id,{status:"paid",paid_payment_id:pid});
  }else if(String(result.result).startsWith("review_"))await patch(id,{status:"review"});
  return answer({received:true,result:result.result});
 }
 const raw=await req.text();if(raw.length>16000||!await signed(raw,req))return answer({error:"unauthorized"},401);
 const b=JSON.parse(raw);
 if(b.action==="diagnostic"){const m=await merchant();return answer({provider:"asari-payhub",configured:!!token,webhook:!!webhook,notificationMode:webhook?"provider_signature_and_order_key":"order_key_and_provider_lookup",collectorConfigured:!!m.seller,apiReachable:m.apiReachable,collectorMatches:m.matches,checkoutReady:m.matches})}
 if(b.action!=="create"||!uuid(b.order_id)||!["course","tariff"].includes(b.kind)||!Number.isSafeInteger(b.amount_cents)||b.amount_cents<=0||!Number.isInteger(b.installments)||b.installments<1||b.installments>12||typeof b.expires_at!=="string"||Date.parse(b.expires_at)<=Date.now()||Date.parse(b.expires_at)>Date.now()+86400000)return answer({error:"invalid_order"},400);
 const m=await merchant();if(!m.matches)return answer({error:"merchant_not_verified"},503);const seller=m.seller;
 let o=await read(b.order_id);
 if(o){if(o.kind!==b.kind||o.amount_cents!==b.amount_cents||o.collector_id!==seller||o.status!=="checkout"||!o.preference_id||Date.parse(o.expires_at)<=Date.now())return answer({error:"order_review"},409);return answer({order_id:o.order_id,collector_id:seller,preference_id:o.preference_id,checkout_url:checkout(o.checkout_url)})}
 await db(table,"POST",{order_id:b.order_id,kind:b.kind,amount_cents:b.amount_cents,collector_id:seller,expires_at:b.expires_at});
 try{
 const back=b.kind==="tariff"?"https://acsaedu.com.ar/aranceles.html":"https://acsaedu.com.ar/pagos.html";
 const ref="acsa-live-"+b.order_id,cap=await mac("acsa-notify-v1:"+b.order_id);
 const pref=await mp("/checkout/preferences","POST",{items:[{id:b.order_id,title:b.kind==="tariff"?"ACSA - Arancel":"ACSA - Curso",quantity:1,currency_id:"ARS",unit_price:b.amount_cents/100}],external_reference:ref,notification_url:base+"/functions/v1/payhub-acsa-live?acsa_notify=1&source_news=webhooks&acsa_order="+b.order_id+"&acsa_key="+cap,back_urls:{success:back+"?payment_return=success",pending:back+"?payment_return=pending",failure:back+"?payment_return=failure"},auto_return:"approved",expires:true,expiration_date_from:new Date().toISOString(),expiration_date_to:b.expires_at,payment_methods:{installments:b.installments}});
 if(String(pref.collector_id)!==seller||pref.external_reference!==ref||typeof pref.id!=="string")throw Error("preference_mismatch");
 const href=checkout(pref.init_point),rows=await patch(b.order_id,{status:"checkout",preference_id:pref.id,checkout_url:href},"&status=eq.creating");
 if(rows?.length!==1)throw Error("binding");
 return answer({order_id:b.order_id,collector_id:seller,preference_id:pref.id,checkout_url:href});
 }catch{await patch(b.order_id,{status:"review"},"&status=eq.creating").catch(()=>{});return answer({error:"checkout_review"},409)}
 }catch{return answer({error:"operation_unavailable"},503)}
});