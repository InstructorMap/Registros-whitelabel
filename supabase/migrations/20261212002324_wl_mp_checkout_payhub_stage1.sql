create table public.wl_mp_checkout (
 order_id uuid primary key references public.payhub_orders(id),
 tenant_id uuid not null references public.saas_tenants(id),
 dni text not null check (dni ~ '^[0-9]{6,10}$'),
 categoria text not null check (categoria ~ '^(A[1-4]|B[1-3])$'),
 cantidad integer not null check(cantidad between 1 and 20),
 status_token_hash text not null check(status_token_hash ~ '^[a-f0-9]{64}$'),
 preference_id text unique,
 approved_payment_id text unique,
 provider_updated_at timestamptz,
 review_reason text,
 created_at timestamptz not null default now()
);
alter table public.wl_mp_checkout enable row level security;
revoke all on public.wl_mp_checkout from public,anon,authenticated;
grant select,insert,update on public.wl_mp_checkout to service_role;
create function public.wl_mp_checkout_create(p_tenant uuid,p_dni text,p_categoria text,p_cantidad integer,p_amount bigint,p_hash text)
returns uuid language plpgsql security invoker set search_path='' as $$
declare a uuid; o uuid:=gen_random_uuid();
begin
 if not exists(select 1 from public.saas_tenants where id=p_tenant and activo and slug='remaep') then raise exception 'Tenant not enabled';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_tenant::text||':'||p_dni,0));
 if (select count(*) from public.wl_mp_checkout where tenant_id=p_tenant and dni=p_dni and created_at>now()-interval '10 minutes')>=5 then raise exception 'Too many checkout attempts';end if;
 insert into public.payhub_accounts(tenant_id,environment,provider,enabled) values(p_tenant,'production','mercadopago',true) on conflict(tenant_id,environment,provider) do nothing;
 select id into a from public.payhub_accounts where tenant_id=p_tenant and environment='production' and provider='mercadopago' and enabled;
 if a is null then raise exception 'Account not enabled';end if;
 insert into public.payhub_orders(id,account_id,environment,external_reference,amount_minor,currency,status) values(o,a,'production','wl-checkout:'||o::text,p_amount,'ARS','created');
 insert into public.wl_mp_checkout(order_id,tenant_id,dni,categoria,cantidad,status_token_hash) values(o,p_tenant,p_dni,p_categoria,p_cantidad,p_hash);
 return o;
end $$;
create function public.wl_mp_checkout_event(p_order uuid,p_payment text,p_amount bigint,p_currency text,p_status text,p_updated timestamptz)
returns text language plpgsql security invoker set search_path='' as $$
declare c public.wl_mp_checkout%rowtype; o public.payhub_orders%rowtype;
begin
 if p_payment is null or p_payment !~ '^[0-9]{1,25}$' or p_status is null or p_status not in ('pending','approved','rejected','cancelled','refunded') or p_updated is null then raise exception 'Invalid event';end if;
 select * into c from public.wl_mp_checkout where order_id=p_order for update;
 if not found then return 'unknown';end if;
 select * into o from public.payhub_orders where id=p_order for update;
 if p_currency is distinct from o.currency or p_amount is distinct from o.amount_minor then update public.wl_mp_checkout set review_reason='amount_or_currency_mismatch' where order_id=p_order;return 'mismatch';end if;
 if c.approved_payment_id is not null and c.approved_payment_id<>p_payment then
  if p_status='approved' then update public.wl_mp_checkout set review_reason='multiple_approved_payments' where order_id=p_order;end if;
  return 'ignored_other_attempt';
 end if;
 if c.provider_updated_at is not null and p_updated<c.provider_updated_at and (c.approved_payment_id is not null or p_status<>'approved') then return 'stale';end if;
 if o.status in ('refunded','cancelled') and c.approved_payment_id is not null and p_status='approved' then return 'ignored_terminal';end if;
 if c.approved_payment_id is not null and p_status in ('pending','rejected') then return 'ignored_regression';end if;
 if p_status='approved' then
  perform pg_advisory_xact_lock(hashtextextended('wl-mp:'||p_payment,0));
  if exists(select 1 from public.wl_mp_checkout where approved_payment_id=p_payment and order_id<>p_order) or exists(select 1 from public.payhub_orders where external_reference='mp-payment:'||p_payment) then update public.wl_mp_checkout set review_reason='payment_already_used' where order_id=p_order;return 'duplicate';end if;
 end if;
 update public.wl_mp_checkout set approved_payment_id=case when p_status='approved' then p_payment else approved_payment_id end,provider_updated_at=p_updated where order_id=p_order;
 update public.payhub_orders set status=p_status where id=p_order;
 return p_status;
end $$;
revoke all on function public.wl_mp_checkout_create(uuid,text,text,integer,bigint,text) from public,anon,authenticated;
revoke all on function public.wl_mp_checkout_event(uuid,text,bigint,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.wl_mp_checkout_create(uuid,text,text,integer,bigint,text) to service_role;
grant execute on function public.wl_mp_checkout_event(uuid,text,bigint,text,text,timestamptz) to service_role;
