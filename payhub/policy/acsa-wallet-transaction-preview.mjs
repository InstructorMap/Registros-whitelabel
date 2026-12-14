// Isolated transaction model. Not a production ledger, not a payment verifier.
// All amounts use integer cents, 1 AC_CENT = 1 ARS cent. No network or persistence.
import {conversionPreview,redemptionPreview} from "./acsa-coin-policy-preview.mjs";
const DAY=86400000, LIMIT=100000000000n;
const fail=m=>{throw Error(m)};
const amount=v=>typeof v==="bigint"&&v>0n&&v<=LIMIT?v:fail("invalid_amount");
const nonnegative=v=>typeof v==="bigint"&&v>=0n&&v<=LIMIT?v:fail("invalid_amount");
const key=v=>typeof v==="string"&&/^[A-Za-z0-9:_-]{1,100}$/.test(v)?v:fail("invalid_key");
const timestamp=v=>Number.isSafeInteger(v)&&v>=0&&v<=8640000000000000?v:fail("invalid_time");
const canonical=v=>JSON.stringify(v,(_,x)=>typeof x==="bigint"?{$integer:x.toString()}:x&&typeof x==="object"&&!Array.isArray(x)?Object.fromEntries(Object.keys(x).sort().map(k=>[k,x[k]])):x);
const min=(a,b)=>a<b?a:b;
const expiry=t=>{const d=new Date(t),day=d.getUTCDate();d.setUTCDate(1);d.setUTCFullYear(d.getUTCFullYear()+1);const end=new Date(d);end.setUTCMonth(end.getUTCMonth()+1,0);d.setUTCDate(Math.min(day,end.getUTCDate()));return timestamp(d.getTime())};
export function emptyWallet(){return {pending:0n,available:0n,reserved:0n,coins:0n,deficit:0n,commissions:[],lots:[],payouts:[],redemptions:[],journal:[],operations:[],lastTime:0}}
function validate(s){
 for(const b of ["pending","available","reserved","coins","deficit"])if(typeof s[b]!=="bigint"||s[b]<0n)fail("negative_balance");
 if(s.coins!==s.lots.reduce((n,l)=>n+l.remaining,0n)||s.pending!==s.commissions.filter(x=>x.state==="pending").reduce((n,c)=>n+c.amount,0n)||s.reserved!==s.payouts.filter(x=>x.state==="requested").reduce((n,p)=>n+p.amount,0n))fail("ledger_mismatch");
 for(const l of s.lots)if(l.remaining<0n||l.remaining>l.issued)fail("lot_mismatch");
}
function evidence(e,c,requireApproved=true){
 if(!e||e.provider!=="asari-payhub"||e.currency!=="ARS"||e.live!==true||e.collectorMatches!==true||e.chargeId!==c.chargeId||e.paymentId!==c.paymentId||e.amount!==c.paidAmount||requireApproved&&e.status!=="approved")fail("evidence_mismatch");
}
// Each operation returns a new state. Real posting requires atomic DB locking, globally unique
// provider IDs, verified server evidence and authorization, not caller-supplied flags.
export function transition(previous,event){
 validate(previous);
 const id=key(event.id),fingerprint=canonical(event),prior=previous.operations.find(x=>x.id===id);
 if(prior){if(prior.fingerprint!==fingerprint)fail("idempotency_conflict");return {state:previous,result:prior.result,replayed:true}}
 const at=timestamp(event.at);if(at<previous.lastTime)fail("time_regression");
 const s=structuredClone(previous);
 const post=(bucket,delta)=>{if(delta===0n)return;s[bucket]+=delta;s.journal.push({operation:id,bucket,delta,at})};
 const credit=n=>{const recovery=min(s.deficit,n);post("deficit",-recovery);post("available",n-recovery)};
 // Refund deficits freeze new spending. Never confiscate unrelated lots or create negative balances.
 if(s.deficit>0n&&["convert","redeem","payout_request","payout_settle"].includes(event.kind))fail("review_required");
 let result;
 switch(event.kind){
 case "commission":{
  const c={chargeId:key(event.chargeId),paymentId:key(event.paymentId),paidAmount:amount(event.paidAmount),amount:amount(event.commission),state:"pending",availableAfter:timestamp(event.paidAt)+15*DAY};
  if(c.amount>c.paidAmount||event.concept==="gda"||!["registration","installment","full"].includes(event.concept)||event.paidAt>at)fail("ineligible_commission");
  evidence(event.evidence,c);
  if(s.commissions.some(x=>x.chargeId===c.chargeId||x.paymentId===c.paymentId))fail("duplicate_payment");
  s.commissions.push(c);post("pending",c.amount);result={state:"pending"};break}
 case "release":{
  const c=s.commissions.find(x=>x.chargeId===event.chargeId);if(!c||c.state!=="pending"||at<c.availableAfter)fail("not_releasable");
  evidence(event.evidence,c);c.state="released";post("pending",-c.amount);credit(c.amount);result={state:"released"};break}
 case "reverse":{
  const c=s.commissions.find(x=>x.chargeId===event.chargeId);if(!c||!["pending","released"].includes(c.state))fail("not_reversible");
  evidence(event.evidence,c,false);if(!["refunded","charged_back"].includes(event.evidence.status))fail("not_refunded");
  if(c.state==="pending")post("pending",-c.amount);else{const recovered=min(s.available,c.amount);post("available",-recovered);post("deficit",c.amount-recovered)}
  c.state="reversed";result={state:"reversed",review:s.deficit>0n};break}
 case "convert":{
  const n=amount(event.amount);if(n>s.available)fail("insufficient_balance");
  const q=conversionPreview({commissionArsCents:n});if(q.totalUnits>LIMIT||nonnegative(event.promoBudget)<q.promoUnits)fail("promo_budget");
  post("available",-n);
  for(const [kind,issued] of [["principal",q.principalUnits],["promo",q.promoUnits]])if(issued>0n)s.lots.push({id:id+":"+kind,kind,issued,remaining:issued,expiresAt:expiry(at)});
  post("coins",q.totalUnits);result={state:"converted",credit:q.totalUnits};break}
 case "expire":{
  let burned=0n;for(const l of s.lots)if(l.expiresAt<=at){burned+=l.remaining;l.remaining=0n}post("coins",-burned);result={state:"expired",burned};break}
 case "redeem":{
  const n=amount(event.amount),charge=key(event.chargeId);
  if(s.redemptions.some(x=>x.chargeId===charge))fail("duplicate_redemption");
  const eligible=s.lots.filter(l=>l.expiresAt>at&&l.remaining>0n).sort((a,b)=>a.expiresAt-b.expiresAt||a.id.localeCompare(b.id));
  const available=eligible.reduce((v,l)=>v+l.remaining,0n);
  const q=redemptionPreview({requestedUnits:n,availableUnits:available,netInvoiceArsCents:amount(event.netInvoice),committedCostsArsCents:nonnegative(event.costs),minimumContributionArsCents:nonnegative(event.margin)});
  if(q.units!==n||!q.withinMargin)fail("redemption_limit");
  let left=n;const allocations=[];for(const l of eligible){const take=min(left,l.remaining);if(take){l.remaining-=take;left-=take;allocations.push({lot:l.id,amount:take})}if(!left)break}
  post("coins",-n);s.redemptions.push({chargeId:charge,amount:n,allocations});result={state:"redeemed",cashDue:q.cashDueArsCents};break}
 case "payout_request":{
  const n=amount(event.amount);if(n<2000000n||n>s.available)fail("payout_limit");s.payouts.push({id,amount:n,state:"requested"});post("available",-n);post("reserved",n);result={state:"requested"};break}
 case "payout_cancel":{
  const p=s.payouts.find(x=>x.id===event.payoutId);if(!p||p.state!=="requested")fail("not_pending");p.state="cancelled";post("reserved",-p.amount);credit(p.amount);result={state:"cancelled"};break}
 case "payout_settle":fail("bank_settlement_not_implemented");break;
 default:fail("invalid_operation");
 }
 validate(s);s.lastTime=at;s.operations.push({id,fingerprint,result});return {state:s,result,replayed:false};
}
