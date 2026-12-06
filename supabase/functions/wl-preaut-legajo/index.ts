const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store","Content-Type":"application/json"};
const respond=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return respond({error:"Método no permitido"},405);
 try{
  const {tenant,codigo}=await req.json();
  if(typeof tenant!=="string"||! /^[0-9a-f-]{36}$/.test(tenant)||typeof codigo!=="string"||! /^[a-f0-9]{64}$/.test(codigo))return respond({error:"Acceso inválido"},403);
  const url=Deno.env.get("SUPABASE_URL");const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!url||!key)return respond({error:"Servicio no disponible"},503);
  const auth={"apikey":key,"Authorization":"Bearer "+key,"Content-Type":"application/json"};
  const query=await fetch(url+"/rest/v1/rpc/wl_preautorizaciones_legajo",{method:"POST",headers:auth,body:JSON.stringify({p_tenant:tenant,p_codigo:codigo})});
  if(!query.ok)return respond({error:"No se pudo verificar el acceso"},503);
  const rows=await query.json();if(!Array.isArray(rows)||rows.length===0)return respond({error:"No hay matrículas aprobadas para este enlace"},404);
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
    return {...row,foto_perfil_url:await sign(row.foto_perfil_url),diploma_url:documents.find(Boolean)||await sign(row.diploma_url),diplomas_urls:documents.filter(Boolean),dni_frente_url:null,dni_dorso_url:null};
  }));
  return respond({carnets:result});
 }catch{return respond({error:"No se pudo abrir el legajo privado"},503);}
});