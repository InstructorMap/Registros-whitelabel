import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.4";
const origins=new Set(["https://remaep.com","https://www.remaep.com"]);
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const types=new Set(["page_view","section_view","cta_click","heartbeat","form_start","form_complete"]);
const sections=new Set(["inicio","institucional","verificacion","tracking","mapa","categorias","comite","portal-divulgacion","biblioteca","portafolio","inscripcion","convenios-b2b","aranceles","red-empresas","alianzas-estrategicas","auditoria","institutos","inscripcion-paso-2","inscripcion-paso-3","inscripcion-error"]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin")||"";
 if(!origins.has(origin)) return new Response(null,{status:403});
 const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"content-type, apikey, authorization","Vary":"Origin","Cache-Control":"no-store"};
 if(req.method==="OPTIONS") return new Response(null,{status:204,headers});
 if(req.method!=="POST") return new Response(null,{status:405,headers});
 try {
 const reader=req.body?.getReader(); if(!reader) return new Response(null,{status:400,headers});
 let size=0;const chunks=[];while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>2048){await reader.cancel();return new Response(null,{status:413,headers});}chunks.push(value);}
 const bytes=new Uint8Array(size);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.length;}
 const b=JSON.parse(new TextDecoder().decode(bytes));
 if(!b||typeof b!=="object"||![b.visitor,b.session,b.event].every(x=>typeof x==="string"&&uuid.test(x)))return new Response(null,{status:400,headers});
 const marketing=b.type==="marketing";
 const advanced=b.type==="engagement";
 if(marketing){if(!["visit","b2b-view","b2b-demo","b2b-verify-open","b2b-calculator","b2b-whatsapp","b2b-lead-accepted","b2c-view","b2c-start","b2c-complete","ab-exposure","ab-click"].includes(b.stage)||!["sin-campana","otra-campana","remaep-a1","remaep-a2","remaep-a3","remaep-a4","remaep-institutos","remaep-institutos-demo","remaep-institutos-certificados"].includes(b.campaign)||!["direct","search","social","referral","campaign","unknown","whatsapp","facebook","instagram","google","email","arm"].includes(b.channel)||(["ab-exposure","ab-click"].includes(b.stage)?!["A","B"].includes(b.variant):b.variant!=null))return new Response(null,{status:400,headers});}
 if(advanced){if(!["click","dwell","depth"].includes(b.kind)||typeof b.section!=="string"||!(/^[a-z][a-z0-9-]{0,63}$/.test(b.section))||!(b.target==null||typeof b.target==="string"&&/^[a-z][a-z0-9-]{0,63}$/.test(b.target))||![b.x,b.y,b.amount].every(x=>x==null||Number.isInteger(x)&&x>=0&&x<=100))return new Response(null,{status:400,headers});}
 else if(!marketing&&(!types.has(b.type)||!sections.has(b.section)))return new Response(null,{status:400,headers});
 if((b.type==="form_start"||b.type==="form_complete")&&b.section!=="inscripcion")return new Response(null,{status:400,headers});
 if(!marketing&&b.section.startsWith("inscripcion-")&&!(b.section==="inscripcion-error"?b.type==="cta_click":b.type==="section_view"))return new Response(null,{status:400,headers});
 const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false}});
 const {data:t,error:e}=await db.from("saas_tenants").select("id").eq("slug","remaep").eq("activo",true).single();
 if(e||!t)return new Response(null,{status:503,headers});
 if(marketing){const {data,error}=await db.rpc("wl_marketing_ingest",{p_tenant:t.id,p_visitor:b.visitor,p_session:b.session,p_stage:b.stage,p_campaign:b.campaign,p_channel:b.channel,p_variant:b.variant??null});return new Response(null,{status:error?400:data?204:429,headers});}
 if(advanced){const {data,error}=await db.rpc("wl_analytics_engagement_ingest",{p_tenant:t.id,p_visitor:b.visitor,p_session:b.session,p_event:b.event,p_kind:b.kind,p_section:b.section,p_target:b.target??null,p_x:b.x??null,p_y:b.y??null,p_amount:b.amount??null});return new Response(null,{status:error?400:data?204:429,headers});}
 const {data,error}=await db.rpc("wl_analytics_ingest",{p_tenant:t.id,p_visitor:b.visitor,p_session:b.session,p_event:b.event,p_type:b.type,p_section:b.section,p_device:["mobile","desktop","tablet"].includes(b.device)?b.device:"unknown",p_source:["direct","search","social","referral","campaign"].includes(b.source)?b.source:"unknown"});
 return new Response(null,{status:error?503:data?204:429,headers});
 }catch{return new Response(null,{status:400,headers});}
});