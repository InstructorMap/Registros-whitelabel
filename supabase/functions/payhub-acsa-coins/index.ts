import {conversionPreview} from "./policy.mjs";
// Read-only PayHub policy for verified ACSA users. No balances, payments or ledger mutations.
const base="https://mlqnagmbbtmcounefmvz.supabase.co",pub="sb_publishable_1PZCiOgKGRJfOPAxBRrWWA_5gWzRhWq";
const policy={provider:"asari-payhub",version:"ac-ars-v1",currency:"ARS",unit:"AC_CENT",acCentToArsCent:1,bonusBps:2000,maxRedemptionBps:2000,validMonths:12,minimumPayoutCents:2000000,holdDays:15,executable:false};
const out=(d:unknown,status=200)=>new Response(JSON.stringify(d),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return out({error:"method"},405);
 const auth=req.headers.get("authorization")||"";
 if(!/^Bearer [A-Za-z0-9._-]+$/.test(auth))return out({error:"auth_required"},401);
 try{
 const r=await fetch(base+"/auth/v1/user",{headers:{apikey:pub,Authorization:auth},redirect:"error",signal:AbortSignal.timeout(7000)});
 if(!r.ok)return out({error:"auth_required"},401);
 const u=await r.json();if(!u?.id||u.is_anonymous||!u.email_confirmed_at)return out({error:"auth_required"},401);
 const raw=await req.text();if(raw.length>512)return out({error:"invalid_body"},413);
 let b;try{b=JSON.parse(raw)}catch{return out({error:"invalid_body"},400)}
 if(b?.action==="policy")return out(policy);
 if(b?.action!=="conversion_preview"||!Number.isSafeInteger(b.amount_cents)||b.amount_cents<1||b.amount_cents>100000000000)return out({error:"invalid_preview"},400);
 const c=conversionPreview({commissionArsCents:BigInt(b.amount_cents)});
 return out({...policy,principalCents:Number(c.principalUnits),bonusCents:Number(c.promoUnits),creditCents:Number(c.totalUnits)});
 }catch{return out({error:"policy_unavailable"},503)}
});