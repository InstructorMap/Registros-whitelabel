
-- Expose only the narrowly scoped token reader through the existing private API schema.
alter function asari_arm.private_legajo_read(uuid,text) set schema wl_preautorizaciones_private;
create or replace function public.wl_private_legajo_read(p_tenant uuid,p_code text) returns jsonb language sql stable security invoker set search_path='' as $$ select wl_preautorizaciones_private.private_legajo_read(p_tenant,p_code) $$;
-- 5.2: exact order-to-application reconciliation, no payment status fabricated.
create table asari_arm.growth_payment_links (
 order_id uuid primary key references public.payhub_orders(id), tenant_id uuid not null references public.saas_tenants(id),
 application_id uuid not null references public.renmcycf_solicitudes(id), linked_by uuid not null, linked_at timestamptz not null default now()
);
alter table asari_arm.growth_payment_links enable row level security;
revoke all on asari_arm.growth_payment_links from public,anon,authenticated;
create function asari_arm.reconcile_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare t uuid; v_order uuid; v_application uuid;
begin
 if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 select p.tenant_id into t from asari_arm.projects p join public.saas_tenants s on s.id=p.tenant_id and s.activo where p.key=p_project and p.enabled and p.connector_state='verified';
 if t is null then return jsonb_build_object('state','blocked');end if;
 if p_op='report' then
 return jsonb_build_object('state','ready',
 'unlinked',coalesce((select jsonb_agg(to_jsonb(x)) from (select o.id,o.status,o.currency,o.amount_minor,o.created_at from public.payhub_orders o join public.payhub_accounts a on a.id=o.account_id and a.environment=o.environment where a.tenant_id=t and o.environment='production' and o.status='approved' and not exists(select 1 from asari_arm.growth_payment_links l where l.order_id=o.id) order by o.created_at desc limit 100) x),'[]'::jsonb),
 'linked',coalesce((select jsonb_agg(to_jsonb(x)) from (select l.order_id,l.application_id,o.status,o.currency,o.amount_minor,i.campaign_key from asari_arm.growth_payment_links l join public.payhub_orders o on o.id=l.order_id join public.payhub_accounts a on a.id=o.account_id and a.environment=o.environment and a.tenant_id=l.tenant_id join public.renmcycf_solicitudes s on s.id=l.application_id and s.tenant_id=l.tenant_id left join asari_arm.growth_intake i on i.application_id=l.application_id and i.tenant_id=l.tenant_id where l.tenant_id=t and o.environment='production' order by l.linked_at desc limit 100) x),'[]'::jsonb),
 'totals',coalesce((select jsonb_agg(to_jsonb(x)) from (select coalesce(i.campaign_key,'unattributed') campaign,o.currency,count(*) orders,sum(o.amount_minor) amount_minor from asari_arm.growth_payment_links l join public.payhub_orders o on o.id=l.order_id join public.payhub_accounts a on a.id=o.account_id and a.tenant_id=l.tenant_id and a.environment=o.environment join public.renmcycf_solicitudes s on s.id=l.application_id and s.tenant_id=l.tenant_id left join asari_arm.growth_intake i on i.application_id=l.application_id and i.tenant_id=l.tenant_id where l.tenant_id=t and o.environment='production' and o.status='approved' group by 1,2) x),'[]'::jsonb),
 'scope','Solo órdenes productivas aprobadas y conciliadas. No se incluyen comprobantes ni pagos externos a PayHub. Reembolsadas o canceladas quedan fuera del total actual.');
 end if;
 if p_payload->>'confirmed' is distinct from 'true' then raise exception 'Confirmación requerida' using errcode='22023';end if;
 v_order:=(p_payload->>'order_id')::uuid;
 if p_op='link' then
 v_application:=(p_payload->>'application_id')::uuid;
 if not exists(select 1 from public.payhub_orders o join public.payhub_accounts a on a.id=o.account_id and a.environment=o.environment where o.id=v_order and a.tenant_id=t and o.environment='production' and o.status='approved') or not exists(select 1 from public.renmcycf_solicitudes s where s.id=v_application and s.tenant_id=t and s.deleted_at is null) then raise exception 'Orden o expediente no disponible' using errcode='22023';end if;
 insert into asari_arm.growth_payment_links(order_id,tenant_id,application_id,linked_by) values(v_order,t,v_application,auth.uid());
 elsif p_op='unlink' then
 delete from asari_arm.growth_payment_links where order_id=v_order and tenant_id=t returning application_id into v_application;
 if not found then raise exception 'Vínculo no disponible' using errcode='22023';end if;
 else raise exception 'Operación inválida' using errcode='22023';end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'midas','policy_changed',auth.uid(),jsonb_build_object('action','reconcile_'||p_op,'order_id',v_order,'application_id',v_application));
 return jsonb_build_object('ok',true);
end $$;
create function public.asari_arm_reconcile(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select asari_arm.reconcile_operator(p_op,p_project,p_payload) $$;
revoke all on function asari_arm.reconcile_operator(text,text,jsonb),public.asari_arm_reconcile(text,text,jsonb) from public,anon,authenticated;
grant execute on function asari_arm.reconcile_operator(text,text,jsonb),public.asari_arm_reconcile(text,text,jsonb) to authenticated;
