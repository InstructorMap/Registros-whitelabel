const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store","Content-Type":"application/json"};
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
const uuid=(s:unknown)=>typeof s==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
function jpeg(s:unknown){
 if(typeof s!=="string"||s.length>1200000||!/^data:image\/jpeg;base64,[A-Za-z0-9+/=]+$/.test(s))return null;
 try{const b=Uint8Array.from(atob(s.split(",")[1]),c=>c.charCodeAt(0));return b.length>=4&&b[0]===255&&b[1]===216&&b[b.length-2]===255&&b[b.length-1]===217?b:null;}catch{return null;}
}
function profile(p:any){
 if(!p||typeof p!=="object"||Array.isArray(p))return null;
 const limits:Record<string,number>={telefono:50,email:254,provincia_laboral:150,facebook_url:500,instagram_url:500,linkedin_url:500};
 if(Object.keys(p).some(k=>!Object.hasOwn(limits,k)&&k!=="figurar_directorio"))return null;
 const result:Record<string,unknown>={};
 for(const [k,max] of Object.entries(limits)){
  if(typeof p[k]!=="string"||p[k].trim().length>max)return null;
  const v=p[k].trim();if(k==="email"&&v&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v))return null;
  if(k.endsWith("_url")&&v){try{if(new URL(v).protocol!=="https:")return null;}catch{return null;}}
  result[k]=v;
 }
 if(typeof p.figurar_directorio!=="boolean")return null;result.figurar_directorio=p.figurar_directorio;return result;
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply({error:"Método no permitido"},405);
 try{
  const raw=await req.text();if(raw.length>1250000)return reply({error:"Archivo demasiado grande"},413);
  const {tenant,dni,op,foto,perfil,id}=JSON.parse(raw);
  if(!uuid(tenant))return reply({error:"Solicitud inválida"},400);
  const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),anon=Deno.env.get("SUPABASE_ANON_KEY");
  if(!url||!key||!anon)return reply({error:"Servicio no disponible"},503);
  const auth={"apikey":key,"Authorization":"Bearer "+key,"Content-Type":"application/json"};
  const rpc=async(name:string,body:unknown)=>fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:auth,body:JSON.stringify(body)});
  if(op==="photo"||op==="profile"){
   if(typeof dni!=="string"||!/^[0-9]{7,9}$/.test(dni))return reply({error:"Solicitud inválida"},400);
   const p=op==="profile"?profile(perfil):null;
   if(op==="photo"&&!jpeg(foto)||op==="profile"&&!p)return reply({error:"Revisá los datos o el tamaño de la foto"},400);
   const res=await rpc("wl_legajo_cambio_submit",{p_tenant:tenant,p_dni:dni,p_tipo:op,p_foto:op==="photo"?foto:null,p_perfil:p});
   if(!res.ok)return reply({error:"No se pudo registrar la solicitud"},503);
   if(await res.json()!==true)return reply({error:"No se pudo registrar otra solicitud. Puede haber una pendiente o haberse alcanzado el límite diario."},409);
   return reply({ok:true,estado:"PENDIENTE"});
  }
  if(!["approve","reject","staff_photo"].includes(op)||!uuid(id))return reply({error:"Solicitud inválida"},400);
  const authorization=req.headers.get("authorization")||"";
  const userHeaders={"apikey":anon,"Authorization":authorization};
  const u=await fetch(url+"/auth/v1/user",{headers:userHeaders});if(!u.ok)return reply({error:"Acceso no autorizado"},403);
  const user=await u.json();if(!uuid(user.id))return reply({error:"Acceso no autorizado"},403);
  if(op==="staff_photo"){
   const bytes=jpeg(foto);if(!bytes)return reply({error:"Foto JPEG inválida"},400);
   const roleParams=new URLSearchParams({tenant_id:"eq."+tenant,user_id:"eq."+user.id,activo:"eq.true",select:"rol,modulos_permitidos"});
   const roleResponse=await fetch(url+"/rest/v1/renmcycf_roles?"+roleParams,{headers:auth});
   const roles=roleResponse.ok?await roleResponse.json():[];
   if(!Array.isArray(roles)||!roles.some((r:any)=>["superadmin","director"].includes(r.rol)||Array.isArray(r.modulos_permitidos)&&r.modulos_permitidos.includes("mod-padron")))return reply({error:"Acceso no autorizado"},403);
   const memberParams=new URLSearchParams({tenant_id:"eq."+tenant,id:"eq."+id,deleted_at:"is.null",select:"dni"});
   const memberResponse=await fetch(url+"/rest/v1/renmcycf_padron?"+memberParams,{headers:auth});
   const members=memberResponse.ok?await memberResponse.json():[];
   if(!Array.isArray(members)||members.length!==1||!/^\d{7,9}$/.test(members[0].dni))return reply({error:"Matriculado no encontrado"},404);
   const tenantCheck=await fetch(url+"/rest/v1/saas_tenants?"+new URLSearchParams({id:"eq."+tenant,activo:"eq.true",select:"id"}),{headers:auth});
   if(!tenantCheck.ok||!(await tenantCheck.json()).length)return reply({error:"Registro no disponible"},403);
   const keyResult=await rpc("wl_legajo_photo_object",{p_tenant:tenant,p_dni:members[0].dni});
   const objectId=keyResult.ok?await keyResult.json():null;
   if(!uuid(objectId))return reply({error:"No se pudo identificar la foto del titular"},409);
   const path="legajo-canonical/"+tenant+"/"+objectId+".jpg";
   const upload=await fetch(url+"/storage/v1/object/renmcycf-media/"+path,{method:"POST",headers:{...auth,"Content-Type":"image/jpeg","x-upsert":"true","cache-control":"max-age=60"},body:bytes});
   if(!upload.ok)return reply({error:"No se pudo guardar la fotografía"},503);
   const photoUrl=url+"/storage/v1/object/public/renmcycf-media/"+path+"?v="+crypto.randomUUID();
   const filter=new URLSearchParams({tenant_id:"eq."+tenant,dni:"eq."+members[0].dni,deleted_at:"is.null"});
   const update=await fetch(url+"/rest/v1/renmcycf_padron?"+filter,{method:"PATCH",headers:{...auth,Prefer:"return=representation"},body:JSON.stringify({foto_perfil_url:photoUrl})});
   const changed=update.ok?await update.json():[];
   if(!Array.isArray(changed)||!changed.length)return reply({error:"No se pudo confirmar la actualización"},409);
   return reply({ok:true});
  }
  // RLS checks staff membership on this exact tenant and request before any privileged operation.
  const params=new URLSearchParams({id:"eq."+id,tenant_id:"eq."+tenant,estado:"eq.PENDIENTE",select:"id,tipo,foto,dni"});
  const check=await fetch(url+"/rest/v1/wl_legajo_cambios?"+params,{headers:userHeaders});
  const rows=check.ok?await check.json():[];if(!Array.isArray(rows)||rows.length!==1)return reply({error:"Acceso no autorizado o solicitud resuelta"},403);
  let photoUrl=null;
  if(op==="approve"&&rows[0].tipo==="photo"){
   const bytes=jpeg(rows[0].foto);if(!bytes)return reply({error:"Foto inválida"},400);
   const keyResult=await rpc("wl_legajo_photo_object",{p_tenant:tenant,p_dni:rows[0].dni});
   const objectId=keyResult.ok?await keyResult.json():null;
   if(!uuid(objectId))return reply({error:"No se pudo identificar la foto del titular"},409);
   const path="legajo-canonical/"+tenant+"/"+objectId+".jpg";
   const upload=await fetch(url+"/storage/v1/object/renmcycf-media/"+path,{method:"POST",headers:{...auth,"Content-Type":"image/jpeg","x-upsert":"true","cache-control":"max-age=60"},body:bytes});
   if(!upload.ok)return reply({error:"No se pudo guardar la foto oficial"},503);
   photoUrl=url+"/storage/v1/object/public/renmcycf-media/"+path+"?v="+crypto.randomUUID();
  }
  const res=await rpc("wl_legajo_cambio_resolver",{p_id:id,p_tenant:tenant,p_admin:user.id,p_aprobar:op==="approve",p_foto_url:photoUrl});
  if(!res.ok||await res.json()!==true)return reply({error:"No se pudo confirmar la resolución"},409);
  return reply({ok:true});
 }catch{return reply({error:"No se pudo procesar la solicitud"},503);}
});