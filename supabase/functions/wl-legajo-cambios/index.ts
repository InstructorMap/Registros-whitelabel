const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store","Content-Type":"application/json"};
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
const uuid=(s:unknown)=>typeof s==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
const hex=(bytes:Uint8Array)=>Array.from(bytes,b=>b.toString(16).padStart(2,"0")).join("");
const newToken=()=>hex(crypto.getRandomValues(new Uint8Array(32)));
const validToken=(v:unknown)=>typeof v==="string"&&/^[a-f0-9]{64}$/.test(v);
const tokenHash=async(v:string)=>hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(v))));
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
  const {tenant,dni,op,foto,perfil,id,token,pin,remember}=JSON.parse(raw);
  if(!uuid(tenant))return reply({error:"Solicitud inválida"},400);
  const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),anon=Deno.env.get("SUPABASE_ANON_KEY");
  if(!url||!key||!anon)return reply({error:"Servicio no disponible"},503);
  const auth={"apikey":key,"Authorization":"Bearer "+key,"Content-Type":"application/json"};
  const rpc=async(name:string,body:unknown)=>fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:auth,body:JSON.stringify(body)});
  const readRows=async(table:string,params:Record<string,string>)=>{
   const response=await fetch(url+"/rest/v1/"+table+"?"+new URLSearchParams(params),{headers:auth});
   if(!response.ok)throw Error("Database unavailable");return await response.json();
  };
  const activeTenant=async()=>{const t=await readRows("saas_tenants",{id:"eq."+tenant,activo:"eq.true",select:"id",limit:"1"});return Array.isArray(t)&&t.length===1;};
  const activeMember=async(memberDni:string)=>{const p=await readRows("renmcycf_padron",{tenant_id:"eq."+tenant,dni:"eq."+memberDni,deleted_at:"is.null",estado_legal:"eq.ACTIVO",select:"id",limit:"1"});return Array.isArray(p)&&p.length===1;};
  if(op==="owner_activate"){
   if(!validToken(token))return reply({error:"Enlace inválido"},403);
   const session=newToken();
   const activated=await rpc("wl_legajo_photo_activate",{p_tenant:tenant,p_activation_hash:await tokenHash(token),p_session_hash:await tokenHash(session)});
   const member=activated.ok?await activated.json():null;
   if(typeof member!=="string"||!/^\d{7,9}$/.test(member))return reply({error:"Enlace vencido o ya utilizado. Solicitá uno nuevo al registro."},403);
   return reply({ok:true,dni:member,token:session,expiresIn:2592000});
  }
  if(op==="owner_pin_login"){
   if(typeof dni!=="string"||!/^\d{7,9}$/.test(dni)||typeof pin!=="string"||!/^\d{6}$/.test(pin))return reply({error:"PIN incorrecto o vencido"},403);
   const session=newToken();
   const login=await rpc("wl_legajo_pin_login",{p_tenant:tenant,p_dni:dni,p_pin:pin,p_session_hash:await tokenHash(session),p_remember:remember===true});
   const result=login.ok?await login.json():null;
   if(!result)return reply({error:"PIN incorrecto, vencido o bloqueado temporalmente. Intentá en 15 minutos o consultá al registro."},403);
   return reply({ok:true,dni,token:session,initial:result.initial,expiresIn:result.expiresIn});
  }
  if(op==="owner_status"||op==="owner_photo"||op==="owner_pin_change"||op==="owner_profile"){
   if(!validToken(token))return reply({error:"Activá tu acceso personal"},403);
   const hash=await tokenHash(token);
   const access=await readRows("wl_legajo_photo_access",{tenant_id:"eq."+tenant,session_hash:"eq."+hash,session_expires:"gt."+new Date().toISOString(),select:"dni,pin_initial,pin_hash",limit:"1"});
   if(!Array.isArray(access)||access.length!==1||!(await activeTenant())||!(await activeMember(access[0].dni)))return reply({error:"Acceso personal vencido o no autorizado"},403);
   const memberDni=String(access[0].dni);
   const initial=access[0].pin_initial===true;
   const hasPin=!!access[0].pin_hash&&!initial;
   if(op==="owner_status"){
    let ownerProfile=null;
    if(!initial){
     const data=await readRows("renmcycf_padron",{tenant_id:"eq."+tenant,dni:"eq."+memberDni,deleted_at:"is.null",select:"telefono,email,provincia_laboral,facebook_url,instagram_url,linkedin_url,figurar_directorio",order:"created_at.desc",limit:"1"});
     ownerProfile=data?.[0]||null;
     if(tenant==="3a763747-4222-4565-b27b-9200d4bd17ac"&&ownerProfile){
      const photos=await readRows("renmcycf_padron",{tenant_id:"eq."+tenant,dni:"eq."+memberDni,deleted_at:"is.null",select:"foto_perfil_url",order:"created_at.desc",limit:"20"});
      for(const row of Array.isArray(photos)?photos:[]){
       const path=row.foto_perfil_url;
       if(typeof path!=="string"||!path.startsWith("wl-preaut-docs/"+tenant+"/")||path.split("/").some((part:string)=>!part||part==="."||part===".."))continue;
       const signed=await fetch(url+"/storage/v1/object/sign/"+path.split("/").map(encodeURIComponent).join("/"),{method:"POST",headers:auth,body:JSON.stringify({expiresIn:600})});
       if(!signed.ok)continue;
       const result=await signed.json();const relative=result.signedURL||result.signedUrl;
       if(typeof relative==="string"&&relative.startsWith("/object/sign/")){ownerProfile.foto_perfil_url=url+"/storage/v1"+relative;break;}
      }
     }
    }
    return reply({ok:true,dni:memberDni,initial,hasPin,profile:ownerProfile});
   }
   if(String(dni)!==memberDni)return reply({error:"Acceso no autorizado"},403);
   if(op==="owner_pin_change"){
    if(typeof pin!=="string"||!/^\d{6}$/.test(pin)||pin===memberDni.slice(-6))return reply({error:"Elegí un PIN personal de seis dígitos, distinto de tu DNI"},400);
    const session=newToken();
    const result=await rpc("wl_legajo_pin_change",{p_tenant:tenant,p_dni:memberDni,p_session_hash:hash,p_pin:pin,p_new_session_hash:await tokenHash(session),p_remember:remember===true});
    if(!result.ok||await result.json()!==true)return reply({error:"Elegí un PIN no predecible o volvé a validar tu acceso"},400);
    return reply({ok:true,dni:memberDni,token:session,initial:false,hasPin:true,expiresIn:remember===true?2592000:3600});
   }
   if(initial)return reply({error:"Configurá tu PIN personal antes de modificar datos"},403);
   if(op==="owner_profile"){
    const p=profile(perfil);if(!p)return reply({error:"Revisá tus datos personales"},400);
    const filter=new URLSearchParams({tenant_id:"eq."+tenant,dni:"eq."+memberDni,deleted_at:"is.null"});
    const update=await fetch(url+"/rest/v1/renmcycf_padron?"+filter,{method:"PATCH",headers:{...auth,Prefer:"return=representation"},body:JSON.stringify(p)});
    const changed=update.ok?await update.json():[];
    if(!Array.isArray(changed)||!changed.length)return reply({error:"No se pudo guardar el perfil"},409);
    await fetch(url+"/rest/v1/wl_legajo_cambios?"+new URLSearchParams({tenant_id:"eq."+tenant,dni:"eq."+memberDni,tipo:"eq.profile",estado:"eq.PENDIENTE"}),{method:"PATCH",headers:auth,body:JSON.stringify({estado:"RECHAZADO",resuelto:new Date().toISOString(),foto:null,perfil:null})});
    return reply({ok:true,profile:p});
   }
   const bytes=jpeg(foto);if(!bytes)return reply({error:"Foto JPEG inválida"},400);
   const keyResult=await rpc("wl_legajo_photo_object",{p_tenant:tenant,p_dni:memberDni});
   const objectId=keyResult.ok?await keyResult.json():null;
   if(!uuid(objectId))return reply({error:"No se pudo identificar la foto del titular"},409);
   const path="legajo-canonical/"+tenant+"/"+objectId+".jpg";
   const upload=await fetch(url+"/storage/v1/object/renmcycf-media/"+path,{method:"POST",headers:{...auth,"Content-Type":"image/jpeg","x-upsert":"true","cache-control":"max-age=60"},body:bytes});
   if(!upload.ok)return reply({error:"No se pudo guardar la fotografía"},503);
   const photoUrl=url+"/storage/v1/object/public/renmcycf-media/"+path+"?v="+crypto.randomUUID();
   const filter=new URLSearchParams({tenant_id:"eq."+tenant,dni:"eq."+memberDni,deleted_at:"is.null"});
   const update=await fetch(url+"/rest/v1/renmcycf_padron?"+filter,{method:"PATCH",headers:{...auth,Prefer:"return=representation"},body:JSON.stringify({foto_perfil_url:photoUrl})});
   const changed=update.ok?await update.json():[];
   if(!Array.isArray(changed)||!changed.length)return reply({error:"No se pudo confirmar la actualización"},409);
   await fetch(url+"/rest/v1/wl_legajo_cambios?"+new URLSearchParams({tenant_id:"eq."+tenant,dni:"eq."+memberDni,tipo:"eq.photo",estado:"eq.PENDIENTE"}),{method:"PATCH",headers:auth,body:JSON.stringify({estado:"RECHAZADO",resuelto:new Date().toISOString(),foto:null,perfil:null})});
   return reply({ok:true,photoUrl});
  }
  if(op==="photo")return reply({error:"Activá tu acceso personal una sola vez para guardar fotos sin revisión."},403);
  if(op==="profile"){
   if(typeof dni!=="string"||!/^[0-9]{7,9}$/.test(dni))return reply({error:"Solicitud inválida"},400);
   const p=profile(perfil);
   if(!p)return reply({error:"Revisá los datos o el tamaño de la foto"},400);
   const res=await rpc("wl_legajo_cambio_submit",{p_tenant:tenant,p_dni:dni,p_tipo:op,p_foto:null,p_perfil:p});
   if(!res.ok)return reply({error:"No se pudo registrar la solicitud"},503);
   if(await res.json()!==true)return reply({error:"No se pudo registrar otra solicitud. Puede haber una pendiente o haberse alcanzado el límite diario."},409);
   return reply({ok:true,estado:"PENDIENTE"});
  }
  if(!["approve","reject","staff_photo","owner_issue","owner_revoke","owner_pin_issue"].includes(op)||!uuid(id))return reply({error:"Solicitud inválida"},400);
  const authorization=req.headers.get("authorization")||"";
  const userHeaders={"apikey":anon,"Authorization":authorization};
  const u=await fetch(url+"/auth/v1/user",{headers:userHeaders});if(!u.ok)return reply({error:"Acceso no autorizado"},403);
  const user=await u.json();if(!uuid(user.id))return reply({error:"Acceso no autorizado"},403);
  if(op==="owner_issue"||op==="owner_revoke"||op==="owner_pin_issue"){
   const roles=await readRows("renmcycf_roles",{tenant_id:"eq."+tenant,user_id:"eq."+user.id,activo:"eq.true",select:"rol,modulos_permitidos"});
   if(!Array.isArray(roles)||!roles.some((r:any)=>["superadmin","director"].includes(r.rol)))return reply({error:"Solo un director o superadministrador puede autorizar el acceso personal"},403);
   if(!(await activeTenant()))return reply({error:"Registro no disponible"},403);
   const members=await readRows("renmcycf_padron",{tenant_id:"eq."+tenant,id:"eq."+id,deleted_at:"is.null",select:"dni",limit:"1"});
   const memberDni=members?.[0]?.dni;
   if(typeof memberDni!=="string"||!/^\d{7,9}$/.test(memberDni)||!(await activeMember(memberDni)))return reply({error:"Matriculado activo no encontrado"},404);
   if(op==="owner_revoke"){
    const res=await fetch(url+"/rest/v1/wl_legajo_photo_access?"+new URLSearchParams({tenant_id:"eq."+tenant,dni:"eq."+memberDni}),{method:"DELETE",headers:auth});
    return res.ok?reply({ok:true}):reply({error:"No se pudo revocar el acceso"},503);
   }
   if(op==="owner_pin_issue"){
    let initialPin="";
    do{const n=crypto.getRandomValues(new Uint32Array(1))[0];if(n<4294000000)initialPin=String(n%1000000).padStart(6,"0");}while(!initialPin||initialPin===memberDni.slice(-6)||/^([0-9])\1{5}$/.test(initialPin)||["123456","654321"].includes(initialPin));
    const result=await rpc("wl_legajo_pin_issue",{p_tenant:tenant,p_dni:memberDni,p_admin:user.id,p_pin:initialPin});
    if(!result.ok||await result.json()!==true)return reply({error:"No se pudo generar el PIN inicial"},503);
    return reply({ok:true,pin:initialPin});
   }
   // Older deployed panels can still issue a verified one-time activation.
   const activation=newToken();
   const res=await fetch(url+"/rest/v1/wl_legajo_photo_access?on_conflict=tenant_id,dni",{method:"POST",headers:{...auth,Prefer:"resolution=merge-duplicates,return=minimal"},body:JSON.stringify({tenant_id:tenant,dni:memberDni,activation_hash:await tokenHash(activation),activation_expires:new Date(Date.now()+7*86400000).toISOString(),session_hash:null,session_expires:null,pin_hash:null,pin_initial:false,pin_expires:null,pin_attempts:0,pin_window:null,issued_by:user.id,updated_at:new Date().toISOString()})});
   return res.ok?reply({ok:true,token:activation}):reply({error:"No se pudo generar el acceso"},503);

  }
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