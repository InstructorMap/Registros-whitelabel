
-- Import only server-verified legacy Mercado Pago records, scoped to the existing REMAEP credential.
create function public.wl_import_verified_mp(p_actor uuid,p_application uuid,p_payment_id text,p_reference text,p_amount_minor bigint,p_status text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare t uuid; app public.renmcycf_solicitudes%rowtype; account uuid; ord uuid; linked uuid; parts text[];
begin
 if not exists(select 1 from asari_arm.operators where user_id=p_actor and status='active') then raise exception 'Operador no autorizado' using errcode='42501';end if;
 select id into t from public.saas_tenants where slug='remaep' and activo;
 if t is null then raise exception 'Registro no habilitado' using errcode='22023';end if;
 select * into app from public.renmcycf_solicitudes where id=p_application and tenant_id=t and deleted_at is null for share;
 if not found then raise exception 'Expediente no disponible' using errcode='22023';end if;
 parts:=string_to_array(p_reference,':');
 if cardinality(parts) is distinct from 4 or parts[1] is distinct from 'remaep' or parts[2] is distinct from regexp_replace(coalesce(app.dni,''),'[^0-9]','','g')
 or parts[3] is distinct from upper(trim(app.categoria)) or parts[4] is distinct from coalesce(app.carnets_solicitados,1)::text
 or p_payment_id is null or p_payment_id !~ '^[0-9]{1,25}$' or p_amount_minor is null or p_amount_minor<=0 or p_status not in ('approved','refunded','cancelled','pending') or p_status is null
 then raise exception 'Referencia incompatible con expediente' using errcode='22023';end if;
 -- A single payment ID is imported once; serialized by provider ID.
 perform pg_advisory_xact_lock(hashtextextended('wl-mp:'||p_payment_id,0));
 select id into account from public.payhub_accounts where tenant_id=t and environment='production' and provider='mercadopago';
 if account is null then
 if p_status<>'approved' then raise exception 'Solo se importan inicialmente pagos aprobados' using errcode='22023';end if;
 insert into public.payhub_accounts(tenant_id,environment,provider,enabled) values(t,'production','mercadopago',true)
 on conflict(tenant_id,environment,provider) do nothing;
 select id into account from public.payhub_accounts where tenant_id=t and environment='production' and provider='mercadopago';
 end if;
 select id into ord from public.payhub_orders where account_id=account and external_reference='mp-payment:'||p_payment_id for update;
 if ord is null then
 if p_status<>'approved' then raise exception 'Solo se importan inicialmente pagos aprobados' using errcode='22023';end if;
 insert into public.payhub_orders(account_id,environment,external_reference,amount_minor,currency,status)
 values(account,'production','mp-payment:'||p_payment_id,p_amount_minor,'ARS',p_status) returning id into ord;
 else
 select application_id into linked from asari_arm.growth_payment_links where order_id=ord and tenant_id=t;
 if linked is distinct from p_application then raise exception 'Pago previamente conciliado o requiere revisión' using errcode='22023';end if;
 update public.payhub_orders set amount_minor=p_amount_minor,status=p_status where id=ord;
 end if;
 insert into asari_arm.growth_payment_links(order_id,tenant_id,application_id,linked_by) values(ord,t,p_application,p_actor) on conflict(order_id) do nothing;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','midas','policy_changed',p_actor,jsonb_build_object('action','mp_verified_reconcile','order_id',ord,'application_id',p_application,'status',p_status));
 return jsonb_build_object('ok',true,'order_id',ord,'status',p_status,'amount_minor',p_amount_minor);
end $$;
revoke all on function public.wl_import_verified_mp(uuid,uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.wl_import_verified_mp(uuid,uuid,text,text,bigint,text) to service_role;
