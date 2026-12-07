
create function wl_preautorizaciones_private.arm_registry_summary(t uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare p asari_arm.projects%rowtype; month_start timestamptz:=date_trunc('month',now(),'America/Argentina/Buenos_Aires'); since7 timestamptz:=now()-interval '7 days';
begin
 if not wl_preautorizaciones_private.admin(t) or not exists(select 1 from auth.sessions s where s.user_id=auth.uid() and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now())) then raise exception 'Acceso denegado' using errcode='42501';end if;
 select * into p from asari_arm.projects where tenant_id=t and enabled and connector_state='verified' limit 1;
 if not found then return jsonb_build_object('state','blocked');end if;
 return jsonb_build_object('state','ready','project',p.key,
 'central_access',exists(select 1 from asari_arm.operators o where o.user_id=auth.uid() and o.status='active'),
 'agents',coalesce((select jsonb_agg(jsonb_build_object('name',a.name,'purpose',a.purpose,'enabled',a.enabled and pa.enabled) order by a.key) from asari_arm.project_agents pa join asari_arm.agents a on a.key=pa.agent_key where pa.project_key=p.key),'[]'::jsonb),
 'jobs_completed',(select count(*) from asari_arm.jobs j where j.project_key=p.key and j.status='completed'),
 'leads_month',(select count(*) from public.wl_institution_leads l where l.tenant_id=t and l.created_at>=month_start),
 'applications_month',(select count(*) from public.renmcycf_solicitudes s where s.tenant_id=t and s.deleted_at is null and s.created_at>=month_start),
 'sessions_7d',case when p.key='remaep' then (select count(*) from public.wl_analytics_sessions s where s.tenant_id=t and s.started_at>=since7) else null end,
 'renewals_30d',(select count(*) from public.renmcycf_padron s where s.tenant_id=t and s.deleted_at is null and s.estado_legal='ACTIVO' and s.fecha_vencimiento>=current_date and s.fecha_vencimiento<=current_date+30),
 'referrals',(select count(*) from asari_arm.growth_referrals r where r.tenant_id=t),
 'payments',coalesce((select jsonb_agg(to_jsonb(x)) from (select o.currency,count(*) orders,sum(o.amount_minor) amount_minor from asari_arm.growth_payment_links l join public.payhub_orders o on o.id=l.order_id join public.payhub_accounts a on a.id=o.account_id and a.tenant_id=l.tenant_id and a.environment=o.environment join public.renmcycf_solicitudes s on s.id=l.application_id and s.tenant_id=l.tenant_id where l.tenant_id=t and o.environment='production' and o.status='approved' group by o.currency) x),'[]'::jsonb));
end $$;
create function public.wl_arm_registry_summary(p_tenant uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select wl_preautorizaciones_private.arm_registry_summary(p_tenant) $$;
revoke all on function wl_preautorizaciones_private.arm_registry_summary(uuid),public.wl_arm_registry_summary(uuid) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.arm_registry_summary(uuid),public.wl_arm_registry_summary(uuid) to authenticated;
