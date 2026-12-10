const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store","Content-Type":"application/json"};
const respond=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return respond({error:"Método no permitido"},405);
 try{
  const {tenant,codigo,op="read",perfil,foto}=await req.json();
  if(!["read","profile","photo"].includes(op))return respond({error:"Operación inválida"},400);
  if(typeof tenant!=="string"||! /^[0-9a-f-]{36}$/.test(tenant)||typeof codigo!=="string"||! /^[a-f0-9]{64}$/.test(codigo))return respond({error:"Acceso inválido"},403);
  const url=Deno.env.get("SUPABASE_URL");const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!url||!key)return respond({error:"Servicio no disponible"},503);
  const auth={"apikey":key,"Authorization":"Bearer "+key,"Content-Type":"application/json"};
  const query=await fetch(url+"/rest/v1/rpc/wl_preautorizaciones_legajo",{method:"POST",headers:auth,body:JSON.stringify({p_tenant:tenant,p_codigo:codigo})});
  if(!query.ok)return respond({error:"No se pudo verificar el acceso"},503);
  const rows=await query.json();if(!Array.isArray(rows)||rows.length===0)return respond({error:"No hay matrículas aprobadas para este enlace"},404);
  if(op!=="read"){
   // The tracking capability resolves the approved rows on the server.
   // No client-supplied DNI, row IDs, tenant override or official fields are accepted.
   const ids=rows.map((row:any)=>row.id);
   if(ids.some((id:unknown)=>typeof id!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)))return respond({error:"Legajo inválido"},403);
   const patch:Record<string,unknown>={};
   let uploaded:string|null=null;
   if(op==="profile"){
    if(!perfil||typeof perfil!=="object"||Array.isArray(perfil))return respond({error:"Perfil inválido"},400);
    const limits:Record<string,number>={telefono:50,email:254,provincia_laboral:150,facebook_url:500,instagram_url:500,linkedin_url:500};
    if(Object.keys(perfil).some(k=>!(k in limits)&&k!=="figurar_directorio"))return respond({error:"Campo no autorizado"},400);
    for(const [k,max] of Object.entries(limits)){
     if(typeof perfil[k]!=="string"||perfil[k].trim().length>max)return respond({error:"Datos de contacto inválidos"},400);
     const v=perfil[k].trim();
     if(k==="email"&&v&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v))return respond({error:"Correo inválido"},400);
     if(k.endsWith("_url")&&v){try{if(new URL(v).protocol!=="https:")throw Error();}catch{return respond({error:"Las redes sociales deben usar enlaces HTTPS"},400);}}
     patch[k]=v;
    }
    if(typeof perfil.figurar_directorio!=="boolean")return respond({error:"Preferencia inválida"},400);
    patch.figurar_directorio=perfil.figurar_directorio;
   }else{
    if(typeof foto!=="string"||foto.length>2800000||!/^data:image\/jpeg;base64,[A-Za-z0-9+/=]+$/.test(foto))return respond({error:"Fotografía JPEG inválida o demasiado grande"},400);
    let bytes:Uint8Array;try{bytes=Uint8Array.from(atob(foto.split(",")[1]),c=>c.charCodeAt(0));}catch{return respond({error:"Fotografía inválida"},400);}
    if(bytes.length<4||bytes.length>2000000||bytes[0]!==255||bytes[1]!==216||bytes[bytes.length-2]!==255||bytes[bytes.length-1]!==217)return respond({error:"Fotografía JPEG inválida"},400);
    const dni=String(rows[0]?.dni||"");
    if(!/^\d{7,9}$/.test(dni)||rows.some((row:any)=>String(row.dni)!==dni))return respond({error:"Legajo inválido"},403);
    const keyResult=await fetch(url+"/rest/v1/rpc/wl_legajo_photo_object",{method:"POST",headers:auth,body:JSON.stringify({p_tenant:tenant,p_dni:dni})});
    const objectId=keyResult.ok?await keyResult.json():null;
    if(typeof objectId!=="string"||!/^[0-9a-f-]{36}$/.test(objectId))return respond({error:"No se pudo identificar la foto del titular"},409);
    uploaded=tenant+"/perfil-canonical-"+objectId+"/foto.jpg";
    const up=await fetch(url+"/storage/v1/object/wl-preaut-docs/"+uploaded,{method:"POST",headers:{...auth,"Content-Type":"image/jpeg","x-upsert":"true","cache-control":"max-age=60"},body:bytes});
    if(!up.ok)return respond({error:"No se pudo guardar la fotografía"},503);
    patch.foto_perfil_url="wl-preaut-docs/"+uploaded;
   }
   const filter=new URLSearchParams({tenant_id:"eq."+tenant,id:"in.("+ids.join(",")+")",deleted_at:"is.null"});
   const update=await fetch(url+"/rest/v1/renmcycf_padron?"+filter,{method:"PATCH",headers:{...auth,Prefer:"return=representation"},body:JSON.stringify(patch)});
   const changed=update.ok?await update.json():[];
   if(!Array.isArray(changed)||changed.length!==ids.length){
    // Do not delete a possibly referenced object after a partial update.
    return respond({error:"No se pudieron confirmar todos los cambios"},409);
   }
   for(const row of rows)Object.assign(row,patch);
  }
  async function sign(path:unknown){
   if(typeof path!=="string"||!path.startsWith("wl-preaut-docs/"+tenant+"/"))return null;
   const objectPath=path.split("/").map(encodeURIComponent).join("/");
   const res=await fetch(url+"/storage/v1/object/sign/"+objectPath,{method:"POST",headers:auth,body:JSON.stringify({expiresIn:600})});
   if(!res.ok)throw new Error("Signing failed");
   const data=await res.json();const signed=data.signedURL||data.signedUrl;
   if(typeof signed!=="string"||!signed.startsWith("/object/sign/"))throw new Error("Invalid signed URL");
   return url+"/storage/v1"+signed;
  }
  const result=await Promise.all(rows.map(async(row:any)=>{
    let diplomas=row.diplomas_urls;if(typeof diplomas==="string"){try{diplomas=JSON.parse(diplomas);}catch{diplomas=[];}}if(!Array.isArray(diplomas))diplomas=[];
    const documents=await Promise.all(diplomas.map(sign));
    const approvedPrefix=url+"/storage/v1/object/public/renmcycf-media/legajo/"+tenant+"/";
    const canonicalPrefix=url+"/storage/v1/object/public/renmcycf-media/legajo-canonical/"+tenant+"/";
    const approvedPhoto=typeof row.foto_perfil_url==="string"&&(
      (row.foto_perfil_url.startsWith(approvedPrefix)&&/^[0-9a-f-]{36}\.jpg$/.test(row.foto_perfil_url.slice(approvedPrefix.length)))||
      (row.foto_perfil_url.startsWith(canonicalPrefix)&&/^[0-9a-f-]{36}\.jpg\?v=[0-9a-f-]{36}$/.test(row.foto_perfil_url.slice(canonicalPrefix.length)))
    )?row.foto_perfil_url:null;
    return {...row,foto_perfil_url:approvedPhoto||await sign(row.foto_perfil_url),diploma_url:documents.find(Boolean)||await sign(row.diploma_url),diplomas_urls:documents.filter(Boolean),dni_frente_url:null,dni_dorso_url:null};
  }));
  return respond({carnets:result});
 }catch{return respond({error:"No se pudo abrir el legajo privado"},503);}
});