import "jsr:@supabase/functions-js/edge-runtime.d.ts";
const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization,x-client-info,apikey,content-type","Access-Control-Allow-Methods":"POST,OPTIONS","Cache-Control":"no-store","Content-Type":"application/json"};
const out=(b:unknown,s=200)=>new Response(JSON.stringify(b),{status:s,headers});
const uuid=(v:unknown)=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const hex=(b:ArrayBuffer)=>Array.from(new Uint8Array(b),x=>x.toString(16).padStart(2,"0")).join("");
const hash=async(v:string)=>hex(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(v)));
const equal=(a:string,b:string)=>{if(a.length!==b.length)return false;let d=0;for(let i=0;i<a.length;i++)d|=a.charCodeAt(i)^b.charCodeAt(i);return d===0;};
async function signatureValid(req:Request,requestUrl:URL,secret:string){
 const parts=Object.fromEntries((req.headers.get("x-signature")||"").split(",").map(s=>s.trim().split("=",2)));
 const id=requestUrl.searchParams.get("data.id"),rid=req.headers.get("x-request-id"),ts=parts.ts,v1=parts.v1;
 if(!id||!rid||!ts||!v1||!/^\d+$/.test(ts)||!/^[a-f0-9]{64}$/i.test(v1))return false;
 const when=Number(ts)*(ts.length<=10?1000:1);
 if(!Number.isFinite(when)||Math.abs(Date.now()-when)>600000)return false;
 const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
 const manifest="id:"+id.toLowerCase()+";request-id:"+rid+";ts:"+ts+";";
 return equal(hex(await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(manifest))),v1.toLowerCase());
}
async function recordPayment(url:string,dbHeaders:Record<string,string>,id:string,d:any,ref:string){
 const amount=Math.round(Number(d.transaction_amount)*100),refund=Math.round(Number(d.transaction_amount_refunded||0)*100);
 if(!Number.isSafeInteger(amount)||amount<=0||!Number.isSafeInteger(refund)||refund<0||refund>amount||typeof d.currency_id!=="string")throw Error("invalid amount");
 let status:string;
 if(d.status==="approved")status=refund>0?"refunded":"approved";
 else if(d.status==="refunded")status="refunded";
 else if(d.status==="charged_back"||d.status==="cancelled")status="cancelled";
 else if(d.status==="rejected")status="rejected";
 else if(["pending","in_process","authorized","in_mediation"].includes(d.status))status="pending";
 else return;
 const updated=new Date(d.date_last_updated||d.date_created);if(!Number.isFinite(updated.getTime()))throw Error("invalid date");
 const r=await fetch(url+"/rest/v1/rpc/wl_mp_checkout_event",{method:"POST",headers:dbHeaders,body:JSON.stringify({p_order:ref.slice(12),p_payment:id,p_amount:amount,p_currency:d.currency_id,p_status:status,p_updated:updated.toISOString()}),signal:AbortSignal.timeout(7000)});
 if(!r.ok)throw Error("event failed");

 await r.json();
}
Deno.serve(async(req)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return out({error:"Método no permitido"},405);
 try{
 const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}").default,mp=Deno.env.get("MP_ACCESS_TOKEN");
 if(!url||!service||!mp)return out({error:"Servicio no disponible"},503);
 const dbHeaders={apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"};
 const requestUrl=new URL(req.url);
 const raw=await req.text();if(raw.length>16000)return out({error:"Solicitud demasiado grande"},413);
 const body=JSON.parse(raw||"{}");
 if(body.op==="status"){
  if(!uuid(body.order_id)||typeof body.checkout_token!=="string"||!/^[a-f0-9]{64}$/.test(body.checkout_token))return out({error:"Solicitud inválida"},400);
  const tokenHash=await hash(body.checkout_token);
  const q=new URLSearchParams({order_id:"eq."+body.order_id,status_token_hash:"eq."+tokenHash,select:"order_id,review_reason,payhub_orders(status,amount_minor,currency)",limit:"1"});
  const read=async()=>{const res=await fetch(url+"/rest/v1/wl_mp_checkout?"+q,{headers:dbHeaders,signal:AbortSignal.timeout(8000)});if(!res.ok)throw Error("status unavailable");return (await res.json())[0];};
  let row=await read();if(!row)return out({error:"Orden no disponible"},404);
  const usedQuery=new URLSearchParams({wl_mp_order_id:"eq."+body.order_id,select:"id",limit:"1"});
  const usedRes=await fetch(url+"/rest/v1/renmcycf_solicitudes?"+usedQuery,{headers:dbHeaders,signal:AbortSignal.timeout(8000)});
  if(!usedRes.ok)return out({error:"Estado no disponible"},503);
  const used=(await usedRes.json()).length>0;
  // Reconcile by the server-owned external reference, never by a client supplied payment ID.
  if(!used&&!row.review_reason){
   const claim=await fetch(url+"/rest/v1/rpc/wl_mp_claim_status_poll",{method:"POST",headers:dbHeaders,body:JSON.stringify({p_order:body.order_id,p_hash:tokenHash}),signal:AbortSignal.timeout(8000)});
   if(claim.ok&&await claim.json()===true){
    try{
     const ref="wl-checkout:"+body.order_id;
     const search=new URLSearchParams({external_reference:ref,sort:"date_created",criteria:"desc",limit:"20"});
     const found=await fetch("https://api.mercadopago.com/v1/payments/search?"+search,{headers:{Authorization:"Bearer "+mp},signal:AbortSignal.timeout(6000)});
     if(found.ok){
      const results=(await found.json()).results;
      if(Array.isArray(results)){
       const ids=[...new Set(results.map((p:any)=>String(p.id||"")).filter((id:string)=>/^\d{1,25}$/.test(id)))].slice(0,20) as string[];
       const verified=await Promise.all(ids.map(async id=>{
        const p=await fetch("https://api.mercadopago.com/v1/payments/"+id,{headers:{Authorization:"Bearer "+mp},signal:AbortSignal.timeout(6000)});
        if(!p.ok)return null;const d=await p.json();
        return String(d.id)===id&&d.live_mode===true&&d.external_reference===ref?{id,d}:null;
       }));
       const events=verified.filter(x=>x!==null).sort((a,b)=>Date.parse(a!.d.date_last_updated||a!.d.date_created)-Date.parse(b!.d.date_last_updated||b!.d.date_created));
       for(const item of events)if(item)await recordPayment(url,dbHeaders,item.id,item.d,ref);
      }
     }
    }catch{/* Webhook and stored verified state remain available; polling can be retried. */}
    row=await read();
   }
  }
  if(!row)return out({error:"Orden no disponible"},404);
  const order=row.payhub_orders;return out({status:row.review_reason?"review":order.status,used,amount_minor:order.amount_minor,currency:order.currency});
 }
 const topic=String(body.type||requestUrl.searchParams.get("type")||requestUrl.searchParams.get("topic")||"");
 if(topic!=="payment")return out({ok:true,ignored:true});
 const id=String(requestUrl.searchParams.get("data.id")||body.data?.id||requestUrl.searchParams.get("id")||"");
 if(!/^\d{1,25}$/.test(id))return out({error:"Notificación inválida"},400);
 const secret=Deno.env.get("MP_WEBHOOK_SECRET");
 if(secret&&!await signatureValid(req,requestUrl,secret))return out({error:"Firma inválida"},401);
 // The notification is only a signal. No submitted status, amount or identity is trusted.
 const p=await fetch("https://api.mercadopago.com/v1/payments/"+id,{headers:{Authorization:"Bearer "+mp},signal:AbortSignal.timeout(7000)});
 if(!p.ok)return out({error:"Proveedor no disponible"},503);
 const d=await p.json(),ref=String(d.external_reference||"");
 if(String(d.id)!==id||d.live_mode!==true||!ref.startsWith("wl-checkout:")||!uuid(ref.slice(12)))return out({ok:true,ignored:true});
 await recordPayment(url,dbHeaders,id,d,ref);
 return out({ok:true});
 }catch{return out({error:"No se pudo procesar"},503);}
});