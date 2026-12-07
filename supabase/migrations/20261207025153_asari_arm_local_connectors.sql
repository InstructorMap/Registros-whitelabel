alter table asari_arm.projects add column connector_scope text not null default '', add column connector_note text not null default '', add column connector_checked_at timestamptz;
update asari_arm.projects set connector_state='verified',connector_scope='white_label_tenant_metrics',connector_note=case when key='remaep' then 'CRM y analytics piloto; métricas agregadas' when key='renmcycf' then 'Solo tenant White Label; base RENMCYCF independiente pendiente' else 'Solo métricas del tenant White Label; captación ARM aún no habilitada' end,connector_checked_at=now() where connector_kind='local_tenant' and exists(select 1 from public.saas_tenants t where t.id=tenant_id and t.activo);
update asari_arm.projects set connector_state='verified',connector_scope='white_label_platform_metrics',connector_note='Totales de tenants activos de White Label; no incluye bases externas',connector_checked_at=now() where key='white-label';
update asari_arm.projects set connector_state='blocked',connector_scope='external_pending',connector_note='Analytics web apunta a lumenia-academy; proyecto reportado inactivo. Backend de ventas por verificar.',connector_checked_at=now() where key='yuna-academy';
update asari_arm.projects set connector_scope='external_pending',connector_note='Backend de RELAM no confirmado; sin acceso a datos externos',connector_checked_at=now() where key='relam';
create function asari_arm.connector_metrics(p_key text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare p asari_arm.projects%rowtype; start_month timestamptz; ids uuid[]; j jsonb;
begin
 select * into p from asari_arm.projects where key=p_key;
 if not found then raise exception 'Proyecto no disponible' using errcode='22023'; end if;
 if p.connector_state<>'verified' or p.connector_kind not in ('local_tenant','local_platform') then return jsonb_build_object('project',p.key,'state',p.connector_state,'scope',p.connector_scope,'note',p.connector_note,'metrics',null); end if;
 if p.connector_kind='local_tenant' then select array_agg(t.id) into ids from public.saas_tenants t where t.id=p.tenant_id and t.activo; else select array_agg(t.id) into ids from public.saas_tenants t where t.activo; end if;
 if ids is null then return jsonb_build_object('project',p.key,'state','blocked','scope',p.connector_scope,'note','Sin tenant activo','metrics',null); end if;
 start_month:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
 select jsonb_build_object('institution_leads_month',(select count(*) from public.wl_institution_leads where tenant_id=any(ids) and created_at>=start_month),'institution_leads_total',(select count(*) from public.wl_institution_leads where tenant_id=any(ids)),'institution_adhered_status_total',(select count(*) from public.wl_institution_leads where tenant_id=any(ids) and status='adherido'),'applications_month',(select count(*) from public.renmcycf_solicitudes where tenant_id=any(ids) and deleted_at is null and created_at>=start_month),'agreements_month',(select count(*) from public.renmcycf_convenios where tenant_id=any(ids) and deleted_at is null and created_at>=start_month),'active_partners',(select count(*) from public.renmcycf_aliados where tenant_id=any(ids) and deleted_at is null and activo),'analytics_sessions_month',case when p.key in ('remaep','white-label') then (select count(*) from public.wl_analytics_sessions s join public.saas_tenants t on t.id=s.tenant_id where s.tenant_id=any(ids) and t.slug='remaep' and s.started_at>=start_month) else null end) into j;
 return jsonb_build_object('project',p.key,'state','verified','scope',p.connector_scope,'note',p.connector_note,'period_start',start_month,'as_of',now(),'metrics',j);
end $$;
revoke all on function asari_arm.connector_metrics(text) from public,anon,authenticated;
grant execute on function asari_arm.connector_metrics(text) to service_role;
create function asari_arm.operator_metrics(p_key text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501'; end if;
 return asari_arm.connector_metrics(p_key);
end $$;
revoke all on function asari_arm.operator_metrics(text) from public,anon;
grant execute on function asari_arm.operator_metrics(text) to authenticated;
create function public.asari_arm_project_metrics(p_project text) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.operator_metrics(p_project);$$;
revoke all on function public.asari_arm_project_metrics(text) from public,anon;
grant execute on function public.asari_arm_project_metrics(text) to authenticated;
