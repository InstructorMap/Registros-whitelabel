const allowed=new Set(["https://remaep.com","https://www.remaep.com","https://instructormap.github.io"]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin")||"";
 if(!allowed.has(origin))return new Response(null,{status:403});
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
 if(!b||typeof b!=="object"||!["submit","withdraw"].includes(b.action)||typeof b.token!=="string")return reply(400,{state:"invalid"});
 if(b.action==="submit"&&(b.consent!==true||b.adult!==true||typeof b.email!=="string"||typeof b.category!=="string"||typeof b.campaign!=="string"||b.website!==""))return reply(400,{state:"invalid"});
 const payload=b.action==="withdraw"?{token:b.token}:{token:b.token,email:b.email,category:b.category,campaign:b.campaign,adult:b.adult,consent:b.consent,website:b.website};
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply(503,{state:"unavailable"});
 const res=await fetch(base+"/rest/v1/rpc/asari_arm_individual_intake",{method:"POST",headers:{Authorization:"Bearer "+key,apikey:key,"Content-Type":"application/json"},body:JSON.stringify({p_op:b.action,p_payload:payload}),redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!res.ok)return reply(503,{state:"unavailable"});
 const x=await res.json();const s=x.state;
 return reply(s==="accepted"||s==="withdrawn"?200:s==="limited"?429:s==="invalid"?400:503,{state:s});
 }catch{return reply(400,{state:"invalid"});}
});