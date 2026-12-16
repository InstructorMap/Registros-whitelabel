const origins=new Map([["https://acsaedu.com.ar","acsa"],["https://www.acsaedu.com.ar","acsa"],["https://remaep.com","remaep"],["https://www.remaep.com","remaep"],["https://instructormap.github.io","remaep"],["https://renmcycf.com.ar","renmcycf"],["https://www.renmcycf.com.ar","renmcycf"]]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin")||"";
 if(!origins.has(origin))return new Response(null,{status:403});
 const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"content-type","Vary":"Origin","Cache-Control":"no-store","Content-Type":"application/json","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer"};
 const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply(405,{state:"invalid"});
 if(!req.headers.get("content-type")?.startsWith("application/json"))return reply(415,{state:"invalid"});
 try{
 const reader=req.body?.getReader();if(!reader)return reply(400,{state:"invalid"});
 let size=0;const chunks:Uint8Array[]=[];
 for(;;){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>2048){await reader.cancel();return reply(413,{state:"invalid"});}chunks.push(value);}
 const bytes=new Uint8Array(size);let pos=0;for(const chunk of chunks){bytes.set(chunk,pos);pos+=chunk.length;}
 const b=JSON.parse(new TextDecoder().decode(bytes));
 if(origin==="https://acsaedu.com.ar"&&b?.action==="proof"&&b.project==="acsa"&&typeof b.ref==="string"&&/^[a-f0-9]{64}$/.test(b.ref)){
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply(503,{state:"unavailable"});
 const check=await fetch(base+"/rest/v1/rpc/arm_acsa_iris_proof",{method:"POST",headers:{Authorization:"Bearer "+key,apikey:key,"Content-Type":"application/json"},body:JSON.stringify({p_ref:b.ref}),redirect:"error",signal:AbortSignal.timeout(6000)});
 if(!check.ok)return reply(503,{state:"unavailable"});
 return reply(200,await check.json());
 }
 if(!b||typeof b!=="object"||!["start","read","send","withdraw"].includes(b.action)||typeof b.token!=="string"||!/^[0-9a-f]{64}$/.test(b.token)||typeof b.project!=="string"||b.project!==origins.get(origin))return reply(400,{state:"invalid"});
 const payload=b.action==="start"?{token:b.token,topic:b.topic,consent:b.consent,adult:b.adult,website:b.website}:b.action==="send"?{token:b.token,message:b.message,message_id:b.message_id}:{token:b.token};
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply(503,{state:"unavailable"});
 const res=await fetch(base+"/rest/v1/rpc/asari_arm_iris_web_visitor",{method:"POST",headers:{Authorization:"Bearer "+key,apikey:key,"Content-Type":"application/json"},body:JSON.stringify({p_op:b.action,p_project:b.project,p_payload:payload}),redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!res.ok)return reply(503,{state:"unavailable"});
 const x=await res.json();const s=x.state;
 return reply(s==="ready"||s==="withdrawn"?200:s==="limited"?429:s==="invalid"?400:s==="not_found"?404:s==="closed"?409:503,x);
 }catch{return reply(400,{state:"invalid"});}
});