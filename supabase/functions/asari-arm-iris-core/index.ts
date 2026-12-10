import "./iris-core-v1.js";
const core=(globalThis as any).IRISCore;
const response=(status:number,data:unknown)=>new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
Deno.serve(async req=>{
 if(req.method!=="POST")return response(405,{state:"invalid"});
 // Internal adapter interface only. The service key must never be sent to clients.
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!base||!key)return response(503,{state:"unavailable"});
 if(req.headers.get("authorization")!=="Bearer "+key)return response(403,{state:"forbidden"});
 if(!req.headers.get("content-type")?.startsWith("application/json"))return response(415,{state:"invalid"});
 try{
  const reader=req.body?.getReader();if(!reader)return response(400,{state:"invalid"});
  let bytes=0;const chunks:Uint8Array[]=[];
  for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.length;if(bytes>8192){await reader.cancel();return response(413,{state:"invalid"});}chunks.push(value);}
  const data=new Uint8Array(bytes);let pos=0;for(const chunk of chunks){data.set(chunk,pos);pos+=chunk.length;}
  const b=JSON.parse(new TextDecoder().decode(data));
  if(!b||typeof b!=="object"||typeof b.project!=="string"||!(/^[a-z0-9][a-z0-9_-]{0,63}$/.test(b.project))||typeof b.query!=="string"||b.query.length>500||!b.query.trim())return response(400,{state:"invalid"});
  const res=await fetch(base+"/rest/v1/rpc/asari_arm_iris_core_knowledge",{method:"POST",headers:{Authorization:"Bearer "+key,apikey:key,"Content-Type":"application/json"},body:JSON.stringify({p_project:b.project}),redirect:"error",signal:AbortSignal.timeout(8000)});
  if(!res.ok)return response(503,{state:"unavailable"});
  const row=await res.json();if(row?.state!=="ready"||row.project!==b.project)return response(404,{state:"unavailable"});
  const remaep=row.slug==="remaep"&&row.project==="remaep",fees:Record<string,string>={},categories:Record<string,string>={};
  for(const k of Object.keys(core.categories)){
   const val=row.fees?.[k];const amount=typeof val==="number"||typeof val==="string"&&val.trim()?Number(val):NaN;
   if(Number.isFinite(amount)&&amount>0)fees[k]="$"+new Intl.NumberFormat("es-AR").format(amount)+" ARS por año";
   const desc=row.categories?.[k];if(typeof desc==="string"&&desc.trim())categories[k]=desc.trim().replace(/\\n/g,"\n");
  }
  // No form values, user identifiers, external model or conversation persistence.
  const engine=core.create({remaep,name:row.name},{greeting:typeof row.greeting==="string"?row.greeting.slice(0,500):""});
  const prior=b.session?.project===b.project?b.session.context:null;
  const result=engine.turn(b.query,prior,{fees,categories});
  return response(200,{state:"ready",engine_version:core.version,project:b.project,intent:result.intent,text:result.text,choices:result.choices,session:{project:b.project,context:result.session}});
 }catch{return response(400,{state:"invalid"});}
});
