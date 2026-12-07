
-- Delivery 4: internal growth ledger, no external communications or automatic charges.
create table asari_arm.growth_contracts (
 project_key text not null references asari_arm.projects(key), quote_id uuid primary key references asari_arm.midas_quotes(id),
 tenant_id uuid not null references public.saas_tenants(id), plan text not null check(plan in ('semi','annual')),
 currency text not null check(currency ~ '^[A-Z]{3}$'), recurring_amount bigint not null check(recurring_amount>0),
 starts_on date not null, ends_on date not null check(ends_on>starts_on),
 status text not null default 'active' check(status in ('active','cancelled')),
 created_by uuid not null, created_at timestamptz not null default now(), cancelled_at timestamptz
);
create table asari_arm.growth_referrers (
 tenant_id uuid not null references public.saas_tenants(id), member_id uuid not null references public.renmcycf_padron(id),
 code uuid not null default gen_random_uuid(), created_at timestamptz not null default now(), created_by uuid not null,
 primary key(tenant_id,member_id), unique(tenant_id,code)
);
create table asari_arm.growth_referrals (
 tenant_id uuid not null references public.saas_tenants(id), application_id uuid not null references public.renmcycf_solicitudes(id),
 code uuid not null, created_by uuid not null, created_at timestamptz not null default now(),
 primary key(tenant_id,application_id), foreign key(tenant_id,code) references asari_arm.growth_referrers(tenant_id,code)
);
alter table asari_arm.growth_contracts enable row level security;
alter table asari_arm.growth_referrers enable row level security;
alter table asari_arm.growth_referrals enable row level security;
revoke all on asari_arm.growth_contracts,asari_arm.growth_referrers,asari_arm.growth_referrals from public,anon,authenticated;
create function asari_arm.growth_operator(p_op text,p_project text,p_payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare t uuid; q asari_arm.midas_quotes%rowtype; c asari_arm.growth_contracts%rowtype; v_id uuid; v_code uuid; v_start date; v_amount bigint; v_member uuid; v_application uuid; v_today date:=(now() at time zone 'America/Argentina/Buenos_Aires')::date;
begin
 if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 select p.tenant_id into t from asari_arm.projects p join public.saas_tenants s on s.id=p.tenant_id where p.key=p_project and p.enabled and p.connector_state='verified' and s.activo;
 if t is null then return jsonb_build_object('state','blocked');end if;
 if p_op='report' then
 return jsonb_build_object('state','ready',
 'quotes',coalesce((select jsonb_agg(to_jsonb(x)) from (select status,currency,count(*) as count,sum(amount) as amount from asari_arm.midas_quotes where project_key=p_project group by status,currency) x),'[]'::jsonb),
 'eligible_quotes',coalesce((select jsonb_agg(to_jsonb(x)) from (select q0.id,s.institution,q0.plan,q0.amount,q0.currency from asari_arm.midas_quotes q0 join asari_arm.atlas_candidates a on a.id=q0.candidate_id and a.project_key=q0.project_key join asari_arm.atlas_sources s on s.id=a.source_id and s.project_key=a.project_key where q0.project_key=p_project and q0.status='approved' and q0.plan in ('semi','annual') and not exists(select 1 from asari_arm.growth_contracts g where g.quote_id=q0.id) order by q0.updated_at desc limit 100) x),'[]'::jsonb),
 'contracts',coalesce((select jsonb_agg(to_jsonb(x)) from (select g.quote_id,s.institution,g.plan,g.status,g.currency,g.recurring_amount,g.starts_on,g.ends_on from asari_arm.growth_contracts g join asari_arm.midas_quotes q0 on q0.id=g.quote_id join asari_arm.atlas_candidates a on a.id=q0.candidate_id and a.project_key=q0.project_key join asari_arm.atlas_sources s on s.id=a.source_id and s.project_key=a.project_key where g.project_key=p_project and g.tenant_id=t order by g.ends_on limit 100) x),'[]'::jsonb),
 'recurring',coalesce((select jsonb_agg(to_jsonb(x)) from (select currency,count(*) as count,round(sum(recurring_amount::numeric/case plan when 'semi' then 6 else 12 end),2) as monthly_equivalent from asari_arm.growth_contracts where project_key=p_project and tenant_id=t and status='active' and starts_on<=v_today and ends_on>v_today group by currency) x),'[]'::jsonb),
 'renewals',(select jsonb_build_object('expired',count(*) filter(where fecha_vencimiento<now()),'next30',count(*) filter(where fecha_vencimiento>=now() and fecha_vencimiento<now()+interval '30 days'),'next31_60',count(*) filter(where fecha_vencimiento>=now()+interval '30 days' and fecha_vencimiento<now()+interval '60 days'),'next61_90',count(*) filter(where fecha_vencimiento>=now()+interval '60 days' and fecha_vencimiento<now()+interval '90 days'),'unknown',count(*) filter(where fecha_vencimiento is null)) from public.renmcycf_padron where tenant_id=t and deleted_at is null and estado_legal='ACTIVO'),
 'payhub',coalesce((select jsonb_agg(to_jsonb(x)) from (select o.currency,o.status,count(*) as count,sum(o.amount_minor) as amount_minor from public.payhub_orders o join public.payhub_accounts a on a.id=o.account_id and a.environment=o.environment where a.tenant_id=t and o.environment='production' group by o.currency,o.status) x),'[]'::jsonb),
 'production_accounts',(select count(*) from public.payhub_accounts where tenant_id=t and environment='production' and enabled),
 'referrers',(select count(*) from asari_arm.growth_referrers where tenant_id=t),
 'referrals',(select count(*) from asari_arm.growth_referrals where tenant_id=t),
 'referred_credentials',(select count(distinct r.application_id) from asari_arm.growth_referrals r join public.renmcycf_padron p on p.solicitud_id=r.application_id and p.tenant_id=r.tenant_id where r.tenant_id=t and p.deleted_at is null and p.estado_legal='ACTIVO'),
 'scope','Importes presupuestados y recurrentes contractuales no equivalen a cobros. PayHub muestra órdenes productivas por estado, no contabilidad ni otros canales. Referidos registrados manualmente; sin incentivos ni cobros automáticos.');
 end if;
 if p_payload->>'confirmed' is distinct from 'true' then raise exception 'Confirmación explícita requerida' using errcode='22023';end if;
 if p_op='contract_register' then
 v_id:=(p_payload->>'quote_id')::uuid;v_start:=(p_payload->>'starts_on')::date;
 if v_start is null then raise exception 'Fecha requerida' using errcode='22023';end if;
 select * into q from asari_arm.midas_quotes where id=v_id and project_key=p_project and status='approved' and plan in ('semi','annual') for update;
 if not found then raise exception 'Presupuesto no disponible' using errcode='22023';end if;
 v_amount:=case q.plan when 'semi' then (q.rate_snapshot->>'semi')::bigint else (q.rate_snapshot->>'annual')::bigint end;
 if v_amount is null or v_amount<=0 or v_amount>q.amount then raise exception 'Tarifa no verificada' using errcode='22023';end if;
 insert into asari_arm.growth_contracts(project_key,quote_id,tenant_id,plan,currency,recurring_amount,starts_on,ends_on,created_by) values(p_project,q.id,t,q.plan,q.currency,v_amount,v_start,(v_start+make_interval(months=>case q.plan when 'semi' then 6 else 12 end))::date,auth.uid()) returning * into c;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'midas','policy_changed',auth.uid(),jsonb_build_object('action',p_op,'quote_id',q.id));
 return jsonb_build_object('ok',true,'ends_on',c.ends_on);
 elsif p_op='contract_cancel' then
 update asari_arm.growth_contracts set status='cancelled',cancelled_at=now() where quote_id=(p_payload->>'quote_id')::uuid and tenant_id=t and project_key=p_project and status='active';
 if not found then raise exception 'Contrato no disponible' using errcode='22023';end if;
 elsif p_op='referrer_register' then
 select p.id into v_member from public.renmcycf_padron p where p.tenant_id=t and p.id=(p_payload->>'member_id')::uuid and p.deleted_at is null and p.estado_legal='ACTIVO' and p.fecha_vencimiento>=now();
 if v_member is null then raise exception 'Credencial vigente no disponible' using errcode='22023';end if;
 insert into asari_arm.growth_referrers(tenant_id,member_id,created_by) values(t,v_member,auth.uid()) on conflict(tenant_id,member_id) do nothing;
 select code into v_code from asari_arm.growth_referrers where tenant_id=t and member_id=v_member;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'midas','policy_changed',auth.uid(),jsonb_build_object('action',p_op));
 return jsonb_build_object('ok',true,'code',v_code);
 elsif p_op='referral_register' then
 v_code:=(p_payload->>'code')::uuid;v_application:=(p_payload->>'application_id')::uuid;
 if not exists(select 1 from asari_arm.growth_referrers r join public.renmcycf_padron p on p.id=r.member_id and p.tenant_id=r.tenant_id join public.renmcycf_solicitudes s on s.id=v_application and s.tenant_id=r.tenant_id where r.tenant_id=t and r.code=v_code and p.deleted_at is null and p.estado_legal='ACTIVO' and p.fecha_vencimiento>=now() and s.deleted_at is null and s.dni is not null and p.dni is not null and regexp_replace(s.dni,'[^0-9]','','g')<>regexp_replace(p.dni,'[^0-9]','','g')) then raise exception 'Referido no disponible o autorreferido' using errcode='22023';end if;
 insert into asari_arm.growth_referrals(tenant_id,application_id,code,created_by) values(t,v_application,v_code,auth.uid());
 else raise exception 'Operación inválida' using errcode='22023';end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'midas','policy_changed',auth.uid(),jsonb_build_object('action',p_op));
 return jsonb_build_object('ok',true);
end $$;
revoke all on function asari_arm.growth_operator(text,text,jsonb) from public,anon,authenticated;
grant execute on function asari_arm.growth_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_growth(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select asari_arm.growth_operator(p_op,p_project,p_payload); $$;
revoke all on function public.asari_arm_growth(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.asari_arm_growth(text,text,jsonb) to authenticated;
