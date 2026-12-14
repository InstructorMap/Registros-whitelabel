// Approved denomination: 1 AC = 1 ARS of internal academic credit.
// Preview only: no payments, ledger writes or token issuance.
// Existing ACSA wallet uses AC_CENT (2 decimals); 1 AC_CENT = 1 ARS cent.
// Future token precision is separate from the current accounting unit.
const BPS=10000n;
const integer=(v,name)=>{if(typeof v!=="bigint"||v<0n)throw Error("invalid_"+name);return v};
const min=(...v)=>v.reduce((a,b)=>a<b?a:b);
export function conversionPreview({commissionArsCents,bonusBps=2000n}){
 const principalUnits=integer(commissionArsCents,"commission"),b=integer(bonusBps,"bonus");
 if(b>2000n)throw Error("bonus_cap");
 const promoUnits=principalUnits*b/BPS;
 return {principalUnits,promoUnits,totalUnits:principalUnits+promoUnits,unit:"AC_CENT",referenceCurrency:"ARS",principalCoverageArsCents:principalUnits,promoBudgetArsCents:promoUnits,executable:false};
}
export function stressPreview({principalUnits,promoUnits,eligibleReserveArsCents=0n}){
 const p=integer(principalUnits,"principal"),b=integer(promoUnits,"promo"),reserve=integer(eligibleReserveArsCents,"ars_reserve");
 const exposure=p+b;
 return {principalExposureArsCents:p,promoExposureArsCents:b,exposureArsCents:exposure,reserveArsCents:reserve,shortfallArsCents:exposure>reserve?exposure-reserve:0n,executable:false};
}
// Proposed additional margin guard. Existing contracted rights remain unchanged.
// Cap is measured against the eligible net invoice; costs include taxes and fees.
export function redemptionPreview({requestedUnits,availableUnits,netInvoiceArsCents,committedCostsArsCents,minimumContributionArsCents,redemptionCapBps=2000n}){
 const requested=integer(requestedUnits,"requested"),available=integer(availableUnits,"available"),invoice=integer(netInvoiceArsCents,"invoice"),cost=integer(committedCostsArsCents,"cost"),margin=integer(minimumContributionArsCents,"margin"),cap=integer(redemptionCapBps,"cap");
 if(cap>2000n)throw Error("redemption_cap");
 const maxByPolicy=invoice*cap/BPS,maxByMargin=invoice>cost+margin?invoice-cost-margin:0n;
 const units=min(requested,available,maxByPolicy,maxByMargin),credit=units;
 return {units,creditArsCents:credit,cashDueArsCents:invoice-credit,remainingContributionArsCents:invoice-credit-cost,withinMargin:invoice-credit>=cost+margin,executable:false};
}
