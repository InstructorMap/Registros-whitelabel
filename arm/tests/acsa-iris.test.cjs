// Run with node --test arm/tests/acsa-iris.test.cjs
const test=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const source=fs.readFileSync(path.join(__dirname,"../console-v30.js"),"utf8");
const code=source.slice(source.indexOf("// ACSA only."),source.indexOf("function renderIrisAgenda"));
const cases=[["Ya pagué","Posventa"],["¿Cuánto cuesta RCP?","En evaluación"],["No me contacten más","Retiro o desistimiento"],["Quiero inscribirme en Paramédico Deportivo","Intención de inscripción"],["No puedo pagar","Necesita ayuda"],["No puedo entrar al campus","Necesita ayuda"],["Quisiera un convenio","Institucional"],["Estoy comparando precios","En evaluación"],["No puedo pagar todo","En evaluación"],["Solo averiguo","En evaluación"],["Necesito información","Exploración"]];
const row=(text,topic="other")=>({topic,status:"waiting",messages:[{sender:"visitor",text}]});
const assess=vm.runInNewContext(code+";acsaAssess");
for(const [text,kind] of cases)test(text,()=>assert.equal(assess(row(text)).kind,kind));
test("No sales after refusal or cautious inquiry",()=>{
 assert.equal(assess(row("No me contacten más","individual")).draft,"");
 assert.equal(assess(row("Solo averiguo","individual")).kind,"En evaluación");
});
test("Only public titles may enter drafts, never raw messages or operator context",()=>{
 const x=row("Quisiera inscribirme en Paramédico Deportivo. prueba@ejemplo.com");
 x.messages.push({sender:"team",text:"Ya pagué RCP"},{sender:"visitor",text:"¿Cuánto sale?"});
 const r=assess(x);assert.equal(r.course,"Paramédico Deportivo");assert.equal(r.kind,"En evaluación");assert.ok(!r.draft.includes("@"));
});
test("Editable draft and cancellation do not write",async()=>{
 class Element{
 constructor(tag){this.tag=tag;this.children=[];this.value="";this.isConnected=true}
 append(...children){this.children.push(...children)}
 replaceChildren(...children){this.children=children}
 add(x){this.append(x)}
 focus(){} setAttribute(k,v){this[k]=v}
 all(){return [this,...this.children.flatMap(x=>x.all())]}
 }
 const ids={},el=id=>ids[id]??=new Element(id),calls=[];
 el("iris-project").value="acsa";
 const context={snapshot:true,seq:1,irisSeq:1,busy:false,el,deadline:x=>x,confirm:()=>false,document:{createElement:t=>new Element(t)},Option:class extends Element{},db:{rpc:async(name,p)=>{calls.push(p.p_op);return {data:{state:"ready",enabled:true,items:cases.map(([t])=>row(t))}}}}};
 const helpers=source.split("\n").filter(line=>/^function (line|tile)\(/.test(line)).join("\n");
 const load=vm.runInNewContext(helpers+"\n"+code+";loadIrisWebInbox",context);
 const root=el("iris-list");await load("acsa",el("note"),root);
 const filter=root.all().find(x=>x.tag==="select");filter.value="Intención de inscripción";filter.onchange();
 const visible=root.children.filter(x=>x.className==="tile"&&!x.hidden);assert.equal(visible.length,1);
 const controls=visible[0].all();controls.find(x=>x.textContent==="Usar borrador de IRIS").onclick();
 const input=controls.find(x=>x.tag==="textarea");assert.match(input.value,/Paramédico Deportivo/);input.value="Texto editado";
 controls.find(x=>x.tag==="form").onsubmit({preventDefault(){}});
 assert.deepEqual(calls,["list"]);
});