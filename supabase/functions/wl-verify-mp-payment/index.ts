import "jsr:@supabase/functions-js/edge-runtime.d.ts";
const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store","Content-Type":"application/json"};
const out=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
Deno.serve(async(req)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return out({error:"Método no permitido"},405);
 try{
 const bearer=req.headers.get("authorization")||"";
 if(!/^Bearer [^ ]+$/.test(bearer))return out({error:"Autenticación requerida"},401);
 const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),mp=Deno.env.get("MP_ACCESS_TOKEN");
 if(!url||!anon||!service||!mp)return out({error:"Configuración del servidor no disponible"},503);
 const caller={apikey:anon,Authorization:bearer,"Content-Type":"application/json"};
 const auth=await fetch(url+"/auth/v1/user",{headers:caller,signal:AbortSignal.timeout(10000)});
 if(!auth.ok)return out({error:"Sesión inválida"},401);const user=await auth.json();
 const access=await fetch(url+"/rest/v1/rpc/asari_arm_console",{method:"POST",headers:caller,body:JSON.stringify({p_op:"access",p_payload:{}}),signal:AbortSignal.timeout(10000)});
 if(!access.ok||((await access.json()).status!=="active"))return out({error:"Operador no autorizado"},403);
 const body=await req.json(),id=String(body.payment_id||""),application=String(body.application_id||"");
 if(body.confirmed!==true||!/^\d{1,25}$/.test(id)||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(application)))return out({error:"Datos inválidos"},400);
 // Preflight: application must exist in REMAEP before requesting the provider.
 const server={apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"};
 const tenant=await fetch(url+"/rest/v1/saas_tenants?select=id&slug=eq.remaep&activo=eq.true&limit=1",{headers:server,signal:AbortSignal.timeout(10000)});
 if(!tenant.ok)return out({error:"Registro no disponible"},503);
 const t=(await tenant.json())[0]?.id;if(!t)return out({error:"Registro no disponible"},404);
 const app=await fetch(url+"/rest/v1/renmcycf_solicitudes?select=id&id=eq."+application+"&tenant_id=eq."+t+"&deleted_at=is.null&limit=1",{headers:server,signal:AbortSignal.timeout(10000)});
 if(!app.ok||!(await app.json()).length)return out({error:"Expediente no disponible"},404);
 const p=await fetch("https://api.mercadopago.com/v1/payments/"+id,{headers:{Authorization:"Bearer "+mp},signal:AbortSignal.timeout(12000)});
 if(!p.ok)return out({error:"No se pudo verificar el pago con el proveedor"},422);
 const data=await p.json();
 const ref=String(data.external_reference||"");
 if(String(data.id)!==id||data.live_mode!==true||data.currency_id!=="ARS"||!/^remaep:\d{6,10}:[AB][1-4]:\d{1,2}$/.test(ref))return out({error:"Pago ajeno, de prueba o referencia no compatible"},422);
 const gross=Math.round(Number(data.transaction_amount)*100), refunded=Math.round(Number(data.transaction_amount_refunded||0)*100);
 if(!Number.isSafeInteger(gross)||gross<=0||!Number.isSafeInteger(refunded)||refunded<0||refunded>gross)return out({error:"Importe no verificable"},422);
 let status:string;
 if(data.status==="approved")status=refunded===gross?"refunded":"approved";
 else if(data.status==="refunded")status="refunded";
 else if(data.status==="charged_back"||data.status==="cancelled")status="cancelled";
 else return out({error:"Pago no aprobado o en revisión"},422);
 const amount=status==="approved"?gross-refunded:gross;
 const saved=await fetch(url+"/rest/v1/rpc/wl_import_verified_mp",{method:"POST",headers:server,body:JSON.stringify({p_actor:user.id,p_application:application,p_payment_id:id,p_reference:ref,p_amount_minor:amount,p_status:status}),signal:AbortSignal.timeout(10000)});
 if(!saved.ok)return out({error:"No se pudo conciliar: verificá titular, categoría, cantidad y vínculos anteriores"},422);
 return out(await saved.json());
 }catch{return out({error:"No se pudo completar la verificación"},502);}
});
