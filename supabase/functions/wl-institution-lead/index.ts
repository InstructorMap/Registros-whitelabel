import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.4";
const allowed=new Set(["https://remaep.com","https://www.remaep.com"]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin")||"";
 if(!allowed.has(origin))return new Response(null,{status:403});
 const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"content-type","Vary":"Origin","Cache-Control":"no-store","Content-Type":"application/json"};
 const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply(405,{ok:false});
 if(!req.headers.get("content-type")?.startsWith("application/json"))return reply(415,{ok:false});
 try{
 const reader=req.body?.getReader();if(!reader)return reply(400,{ok:false});
 const chunks:Uint8Array[]=[];let size=0;
 while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>4096){await reader.cancel();return reply(413,{ok:false});}chunks.push(value);}
 const bytes=new Uint8Array(size);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.length;}
 const b=JSON.parse(new TextDecoder().decode(bytes));
 if(!b||typeof b!=="object"||b.consent!==true||b.website||!["institution","name","kind","contact","interest"].every(k=>typeof b[k]==="string"))return reply(400,{ok:false});
 const contact=b.kind==="whatsapp"?b.contact.replace(/[\s().-]/g,""):b.contact.trim().toLowerCase();
 const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false}});
 const {data,error}=await db.rpc("wl_institution_lead_submit",{p_institution:b.institution.trim(),p_name:b.name.trim(),p_kind:b.kind,p_contact:contact,p_interest:b.interest,p_consent:true});
 if(error)return reply(503,{ok:false});
 if(data==="accepted")return reply(200,{ok:true});
 return reply(data==="limited"?429:data==="invalid"?400:503,{ok:false});
 }catch{return reply(400,{ok:false});}
});