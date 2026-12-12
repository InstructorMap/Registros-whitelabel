import "jsr:@supabase/functions-js/edge-runtime.d.ts";
const headers = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", "Content-Type": "application/json" };
const respond = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers });
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (req.method !== "POST") return respond({ error: "Método no permitido" }, 405);
  try {
    const token = Deno.env.get("MP_ACCESS_TOKEN");
    if (!token) return respond({ error: "MP_ACCESS_TOKEN no está configurado en Supabase" }, 503);
    const body = await req.json();
    const tenantSlug = String(body.tenant || "remaep").trim().toLowerCase();
    const categoria = String(body.categoria || "").trim().toUpperCase();
    const cantidad = Number(body.cantidad);
    const dni = String(body.dni || "").replace(/\D/g, "");
    const titulo = String(body.titulo || "").trim().slice(0, 200);
    if (!/^(A[1-4]|B[1-3])$/.test(categoria)) return respond({ error: "Categoría de matrícula inválida: " + categoria }, 400);
    if (!Number.isInteger(cantidad) || cantidad < 1 || cantidad > 20) return respond({ error: "Cantidad de carnets inválida" }, 400);
    if (!/^\d{6,10}$/.test(dni)) return respond({ error: "DNI inválido: ingresá entre 6 y 10 dígitos" }, 400);
    if (!titulo) return respond({ error: "Falta el título de la matrícula" }, 400);
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const legacyKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}");
    const secretKey = legacyKey || keys.default;
    if (!supabaseUrl || !secretKey) return respond({ error: "Falta configuración interna de Supabase" }, 503);
    const tenantRes = await fetch(supabaseUrl + "/rest/v1/saas_tenants?select=id&slug=eq." + encodeURIComponent(tenantSlug) + "&activo=eq.true&limit=1", { headers: { apikey: secretKey, Authorization: "Bearer " + secretKey } });
    if (!tenantRes.ok) return respond({ error: "No se pudo verificar la institución" }, 502);
    const tenants = await tenantRes.json();
    if (!tenants[0]?.id) return respond({ error: "Institución no disponible" }, 404);
    const configRes = await fetch(supabaseUrl + "/rest/v1/renmcycf_config?select=*&tenant_id=eq." + encodeURIComponent(tenants[0].id) + "&limit=1", { headers: { apikey: secretKey, Authorization: "Bearer " + secretKey } });
    if (!configRes.ok) return respond({ error: "No se pudieron consultar los aranceles" }, 502);
    const configs = await configRes.json();
    const config = configs[0];
    if (!config) return respond({ error: "No hay aranceles configurados" }, 400);
    const mapped = { B1: "a1", B2: "a2", B3: "a3" } as Record<string,string>;
    const catKey = mapped[categoria] || categoria.toLowerCase();
    const base = Number(config["arancel_" + categoria.toLowerCase()] || config["arancel_" + catKey]);
    if (!Number.isFinite(base) || base <= 0) return respond({ error: "Arancel no configurado" }, 400);
    let descuento = false;
    const promoHash = String(body.promo_hash || "").trim();
    if (promoHash) {
      const certRes = await fetch(supabaseUrl + "/rest/v1/renmcycf_certificados_b2b?select=alumno_dni&hash_cert=eq." + encodeURIComponent(promoHash) + "&tenant_id=eq." + encodeURIComponent(tenants[0].id) + "&limit=1", { headers: { apikey: secretKey, Authorization: "Bearer " + secretKey } });
      if (certRes.ok) {
        const certs = await certRes.json();
        descuento = certs.some((c: {alumno_dni?:string}) => String(c.alumno_dni || "").replace(/\D/g, "") === dni);
      }
    }
    const unit = Math.round(base * (descuento ? 0.8 : 1));
    const total = unit + (cantidad - 1) * Math.round(unit * 0.8);
    // Stage 1: REMAEP pilot. Other tenants retain their existing checkout.
    let orderId: string | null = null;
    let checkoutToken: string | null = null;
    let externalReference = tenantSlug + ":" + dni + ":" + categoria + ":" + cantidad;
    const dbHeaders = {apikey:secretKey,Authorization:"Bearer "+secretKey,"Content-Type":"application/json"};
    if (tenantSlug === "remaep") {
      checkoutToken=Array.from(crypto.getRandomValues(new Uint8Array(32)),b=>b.toString(16).padStart(2,"0")).join("");
      const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(checkoutToken))),b=>b.toString(16).padStart(2,"0")).join("");
      const order=await fetch(supabaseUrl+"/rest/v1/rpc/wl_mp_checkout_create",{method:"POST",headers:dbHeaders,body:JSON.stringify({p_tenant:tenants[0].id,p_dni:dni,p_categoria:categoria,p_cantidad:cantidad,p_amount:Math.round(total*100),p_hash:hash})});
      if(!order.ok)return respond({error:"No se pudo registrar la orden de pago. Reintentá en unos minutos."},503);
      orderId=await order.json();
      if(typeof orderId!=="string"||!/^[a-f0-9-]{36}$/i.test(orderId))return respond({error:"Orden no disponible"},503);
      externalReference="wl-checkout:"+orderId;
    }
    const mpRes = await fetch("https://api.mercadopago.com/checkout/preferences", {
      method: "POST",
      headers: { Authorization: "Bearer " + token, "Content-Type": "application/json", "X-Idempotency-Key": crypto.randomUUID() },
      body: JSON.stringify({ items: [{ title: titulo, quantity: 1, currency_id: "ARS", unit_price: total }], external_reference: externalReference, ...(orderId?{notification_url:supabaseUrl+"/functions/v1/wl-mp-checkout-events?source_news=webhooks",metadata:{wl_order_id:orderId}}:{}), back_urls: { success: "https://instructormap.github.io/Registros-whitelabel/", pending: "https://instructormap.github.io/Registros-whitelabel/", failure: "https://instructormap.github.io/Registros-whitelabel/" } })
    });
    const mpData = await mpRes.json().catch(() => ({}));
    if (!mpRes.ok || !mpData.init_point) {
      console.error("Mercado Pago preference failure", mpRes.status, JSON.stringify(mpData).slice(0, 900));
      return respond({ error: "Mercado Pago rechazó la creación del pago", provider_status: mpRes.status, provider_message: mpData.message || mpData.error || "Sin detalle" }, 502);
    }
    if(orderId){
      const saved=await fetch(supabaseUrl+"/rest/v1/wl_mp_checkout?order_id=eq."+orderId,{method:"PATCH",headers:{...dbHeaders,Prefer:"return=representation"},body:JSON.stringify({preference_id:mpData.id})});
      if(!saved.ok||(await saved.json()).length!==1)return respond({error:"No se pudo vincular la preferencia a la orden"},503);
    }
    return respond({ init_point: mpData.init_point, preference_id: mpData.id, amount: total, ...(orderId?{order_id:orderId,checkout_token:checkoutToken}:{}) });
  } catch (e) {
    console.error("crear-pago-mp", e);
    return respond({ error: "Error al generar el pago" }, 500);
  }
});