const RN="https://hiirhuohxpzsphlduypo.supabase.co",RN_PUBLIC="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImhpaXJodW9oeHB6c3BobGR1eXBvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODQyOTgyMTAsImV4cCI6MjA5OTg3NDIxMH0.qvEaRyo0vbnaW9hiX4bXhtRdMkW7n9mDMrApKBRmbhE",origins=new Set(["https://renmcycf.com.ar","https://www.renmcycf.com.ar"]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin")||"";if(!origins.has(origin))return new Response(null,{status:403});
 const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"authorization,content-type","Vary":"Origin","Cache-Control":"no-store","Content-Type":"application/json","X-Content-Type-Options":"nosniff"};
 const reply=(status:number,data:unknown)=>new Response(JSON.stringify(data),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply(405,{state:"invalid"});
 const token=req.headers.get("authorization")||"";if(!/^Bearer [A-Za-z0-9._-]{20,12000}$/.test(token))return reply(401,{state:"unauthorized"});
 try{
 const u=await fetch(RN+"/auth/v1/user",{headers:{apikey:RN_PUBLIC,Authorization:token},signal:AbortSignal.timeout(5000),redirect:"error"});if(!u.ok)return reply(401,{state:"unauthorized"});const user=await u.json();
 if(user.app_metadata?.rn_iris_operator!==true||!(/^[0-9a-f-]{36}$/i.test(user.id)))return reply(403,{state:"forbidden"});
 const rr=await fetch(RN+"/rest/v1/renmcycf_roles?select=rol,activo,modulos_permitidos&user_id=eq."+encodeURIComponent(user.id),{headers:{apikey:RN_PUBLIC,Authorization:token},signal:AbortSignal.timeout(5000),redirect:"error"});
 if(!rr.ok)return reply(503,{state:"unavailable"});const roles=await rr.json();if(!Array.isArray(roles)||!roles.some(x=>x.activo===true&&(x.rol==="superadmin"||x.rol==="director"&&Array.isArray(x.modulos_permitidos)&&x.modulos_permitidos.includes("mod-dashboard"))))return reply(403,{state:"forbidden"});
 const reader=req.body?.getReader();if(!reader)return reply(400,{state:"invalid"});let size=0;const chunks:Uint8Array[]=[];while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>2048){await reader.cancel();return reply(413,{state:"invalid"});}chunks.push(value);}const bytes=new Uint8Array(size);let pos=0;for(const c of chunks){bytes.set(c,pos);pos+=c.length;}const b=JSON.parse(new TextDecoder().decode(bytes));if(!b||!["list","reply","close"].includes(b.action))return reply(400,{state:"invalid"});
 if(b.action!=="list"&&(!/^[0-9a-f-]{36}$/i.test(b.id)||typeof b.expected_updated_at!=="string"||b.confirmed!==true))return reply(400,{state:"invalid"});
 if(b.action==="reply"&&(typeof b.message!=="string"||b.message.length>500||!/^[0-9a-f-]{36}$/i.test(b.message_id)))return reply(400,{state:"invalid"});
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply(503,{state:"unavailable"});
 const payload=b.action==="list"?{}:{id:b.id,confirmed:true,expected_updated_at:b.expected_updated_at,...(b.action==="reply"?{message:b.message,message_id:b.message_id}:{})};
 const res=await fetch(base+"/rest/v1/rpc/asari_arm_rn_iris_operator",{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({p_op:b.action,p_payload:payload,p_actor:user.id}),signal:AbortSignal.timeout(8000),redirect:"error"});
 if(!res.ok)return reply(409,{state:"not_confirmed"});return reply(200,await res.json());
 }catch{return reply(503,{state:"unavailable"});}
});