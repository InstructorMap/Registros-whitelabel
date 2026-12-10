/* Run node assets/iris/white-label/validate-pack.cjs before approving the neutral pack. */
const fs=require("node:fs"),path=require("node:path"),assert=require("node:assert/strict");
const states=["bienvenida","reposo","escuchando","pensando","respondiendo","orientando","credencial","documentacion","invitando","celebrando","preocupacion","despedida","confirmacion","advertencia","agradecimiento"];
function inspectWebp(b){
 if(b.length<30||b.toString("ascii",0,4)!=="RIFF"||b.toString("ascii",8,12)!=="WEBP"||b.readUInt32LE(4)+8!==b.length)throw Error("WebP inválido");
 let frames=0,alpha=false,animated=false,animationHeader=false,width=0,height=0;
 for(let p=12;p<b.length;){
  if(p+8>b.length)throw Error("Cabecera truncada");
  const tag=b.toString("ascii",p,p+4),len=b.readUInt32LE(p+4),start=p+8;
  if(start+len+(len%2)>b.length)throw Error("Bloque truncado");
  if(tag==="VP8X"){if(len!==10)throw Error("VP8X inválido");alpha=!!(b[start]&16);animated=!!(b[start]&2);width=1+b.readUIntLE(start+4,3);height=1+b.readUIntLE(start+7,3);}
  if(tag==="ANIM"){if(len!==6)throw Error("ANIM inválido");animationHeader=true;}
  if(tag==="ANMF"){if(len<16)throw Error("Fotograma inválido");frames++;}
  p=start+len+(len%2);
 }
 return {frames,alpha,animated,animationHeader,width,height};
}
function validate(dir){
 const m=JSON.parse(fs.readFileSync(path.join(dir,"manifest.json"),"utf8"));
 assert(m.style==="photorealistic-institutional"&&m.brandNeutral===true&&m.format==="animated-webp"&&m.staticFallback==="iris-avatar.webp","Manifiesto incompatible");
 assert(Array.isArray(m.states)&&m.states.length===states.length&&states.every(x=>m.states.includes(x)),"Faltan estados");
 const errors=[];let dims=null;
 for(const state of [...states,"avatar"]){
  try{
   const file=path.join(dir,"iris-"+state+".webp"),b=fs.readFileSync(file),x=inspectWebp(b);
   assert(x.alpha,"Falta canal alfa");
   assert(x.width>0&&x.height>0,"Dimensiones inválidas");
   if(state==="avatar"){assert(!x.animated&&x.frames===0,"Avatar debe ser estático");continue;}
   assert(x.animated&&x.animationHeader&&x.frames>=2,"No es una animación");
   const size=x.width+"x"+x.height;if(dims===null)dims=size;assert(dims===size,"Dimensiones inconsistentes");
   console.log(state+": "+x.frames+" fotogramas · "+size);
  }catch(e){errors.push(state+": "+e.message);}
 }
 if(errors.length)throw Error(errors.join("\n"));
 console.log("15 animaciones + avatar: estructura validada. Falta revisión humana de transparencia real, movimiento, rostro, uniforme y ausencia de marcas. No se modifica el manifiesto.");
}
if(require.main===module){try{validate(__dirname);}catch(e){console.error(e.message);process.exitCode=1;}}
module.exports={inspectWebp,validate};
