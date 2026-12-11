CREATE OR REPLACE FUNCTION asari_arm.iris_web_available(p_project text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from asari_arm.iris_web_channels c join asari_arm.projects p on p.key=c.project_key join public.saas_tenants t on t.id=p.tenant_id join public.wl_iris_settings s on s.tenant_id=t.id where c.project_key=p_project and c.enabled and p.enabled and p.connector_state='verified' and p.connector_kind='local_tenant' and t.activo and s.enabled and (p_project<>'renmcycf' or exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0)))
$function$;
update asari_arm.iris_web_channels set enabled=true where project_key='renmcycf';