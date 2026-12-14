// Policy proposal only. No exchange, ledger writes, funds, or token issuance.
// All inputs are integer minor units; 1 candidate AC = USD 1; 6 token decimals.
// Rates are ARS cents per USD, rounded explicitly by the caller.
// Never use an unapproved/stale market rate for real settlement.
const BPS=10000n, SCALE=1000000n;
const integer=(v,name,positive=false)=>{if(typeof v!=="bigint"||v<(positive?1n:0n))throw new Error("invalid_"+name);return v};
const min=(...v)=>v.reduce((a,b)=>a<b?a:b);
const ceilDiv=(a,b)=>(a+b-1n)/b;
export function conversionPreview({commissionArsCents,arsCentsPerUsd,bonusBps=2000n}){
 const c=integer(commissionArsCents,"commission"),r=integer(arsCentsPerUsd,"rate",true),b=integer(bonusBps,"bonus");
 if(b>2000n)throw Error("bonus_cap");
 const principalUnits=c*SCALE/r,promoUnits=principalUnits*b/BPS;
 return {principalUnits,promoUnits,totalUnits:principalUnits+promoUnits,referenceRate:r,principalCoverageArsCents:ceilDiv(principalUnits*r,SCALE),promoBudgetArsCents:ceilDiv(promoUnits*r,SCALE),executable:false};
}
export function stressPreview({principalUnits,promoUnits,arsCentsPerUsd,eligibleReserveUsdMicros=0n,eligibleReserveArsCents=0n}){
 const p=integer(principalUnits,"principal"),b=integer(promoUnits,"promo"),r=integer(arsCentsPerUsd,"rate",true);
 const usd=integer(eligibleReserveUsdMicros,"usd_reserve"),ars=integer(eligibleReserveArsCents,"ars_reserve");
 const exposure=ceilDiv((p+b)*r,SCALE),reserve=usd*r/SCALE+ars;
 return {principalExposureArsCents:ceilDiv(p*r,SCALE),promoExposureArsCents:ceilDiv(b*r,SCALE),exposureArsCents:exposure,reserveArsCents:reserve,shortfallArsCents:exposure>reserve?exposure-reserve:0n,executable:false};
}
// Proposed stricter limit: net invoice after other approved discounts, never existing contract repricing.
// Conservative estimate: cash after worst-case fees/taxes/costs must retain minimum contribution.
export function redemptionPreview({requestedUnits,availableUnits,arsCentsPerUsd,netInvoiceArsCents,committedCostsArsCents,minimumContributionArsCents,redemptionCapBps=2000n}){
 const requested=integer(requestedUnits,"requested"),available=integer(availableUnits,"available"),r=integer(arsCentsPerUsd,"rate",true),invoice=integer(netInvoiceArsCents,"invoice"),cost=integer(committedCostsArsCents,"cost"),margin=integer(minimumContributionArsCents,"margin"),cap=integer(redemptionCapBps,"cap");
 if(cap>2000n)throw Error("redemption_cap");
 const maxByPolicy=invoice*cap/BPS,maxByMargin=invoice>cost+margin?invoice-cost-margin:0n;
 const units=min(requested,available,min(maxByPolicy,maxByMargin)*SCALE/r),credit=units*r/SCALE;
 return {units,creditArsCents:credit,cashDueArsCents:invoice-credit,remainingContributionArsCents:invoice-credit-cost,withinMargin:invoice-credit>=cost+margin,executable:false};
}
