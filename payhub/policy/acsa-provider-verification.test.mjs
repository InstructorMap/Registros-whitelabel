import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {stripTypeScriptTypes} from "node:module";
import vm from "node:vm";
const code=readFileSync(new URL("../../supabase/functions/payhub-acsa-gateway/index.ts",import.meta.url),"utf8");
let handler,admin=true,proofStatus=200,configured=true,patch={},calls=[];
const order="11111111-1111-4111-8111-111111111111",charge="22222222-2222-4222-8222-222222222222",uid="33333333-3333-4333-8333-333333333333";
const fetch=async(url,o)=>{calls.push(url);if(url.endsWith("/auth/v1/user"))return Response.json({id:uid,email_confirmed_at:"fixture"});if(url.includes("/acsa_admins?"))return Response.json(admin?[{user_id:uid}]:[]);if(url.endsWith("/acsa-payhub-order-evidence")){assert.equal(o.headers.Authorization,"Bearer fixture");assert.equal(o.headers.apikey,undefined);return proofStatus===200?Response.json({orderId:order,chargeId:charge,paymentId:"123",currency:"ARS",collectorId:"456",amountCents:6000000,localOrderStatus:"paid",localChargeStatus:"paid",localPaymentStatus:"approved"}):new Response(null,{status:proofStatus})}if(url==="https://api.mercadopago.com/v1/payments/123")return Response.json({id:123,live_mode:true,currency_id:"ARS",external_reference:order,collector_id:456,transaction_amount:60000,transaction_amount_refunded:0,status:"approved",...patch});throw Error("unexpected request")};
vm.runInNewContext(stripTypeScriptTypes(code,{mode:"strip"}),{Deno:{env:{get:k=>configured?({MP_ACCESS_TOKEN:"fixture",MP_COLLECTOR_ID:"456"})[k]:undefined},serve:f=>handler=f},Request,Response,AbortSignal,fetch});
const req=(body,auth=true)=>new Request("https://fixture.invalid",{method:"POST",headers:auth?{Authorization:"Bearer fixture"}:{},body:JSON.stringify(body)});
const b={action:"verify_payment",orderId:order};
assert.equal((await handler(req(b,false))).status,401);admin=false;assert.equal((await handler(req(b))).status,403);admin=true;
proofStatus=404;assert.equal((await handler(req(b))).status,404);proofStatus=200;
configured=false;assert.equal((await handler(req(b))).status,503);configured=true;
let d=await(await handler(req(b))).json();assert.equal(d.classification,"approved");assert.equal(d.chargeId,charge);assert.equal(d.paymentId,"123");assert.equal(d.collectorId,"456");assert.equal(d.executable,false);assert.equal(d.eligibleForReview,true);
patch={transaction_amount_refunded:10};d=await(await handler(req(b))).json();assert.equal(d.classification,"partial_refund");assert.equal(d.eligibleForReview,false);
for(const bad of [{collector_id:789},{external_reference:charge},{live_mode:false},{transaction_amount:1},{currency_id:"USD"},{transaction_amount_refunded:70000}]){patch=bad;assert.equal((await handler(req(b))).status,409)}
assert.equal((await handler(req({action:"checkout"}))).status,503);
assert.ok(calls.every(x=>!x.includes("/checkout/preferences")));console.log("PayHub authentic-provider read-only verification: guards, merchant/order binding, amount and refund cases passed");
