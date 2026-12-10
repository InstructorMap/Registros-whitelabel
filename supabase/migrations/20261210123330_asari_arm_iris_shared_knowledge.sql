create function public.asari_arm_iris_core_knowledge(p_project text) returns jsonb
language sql stable security invoker set search_path='' as $$
 select coalesce((
 select jsonb_build_object(
  'state','ready','project',p.key,'slug',t.slug,'name',t.nombre_institucion,'greeting',s.greeting,
  'fees',coalesce((select jsonb_build_object('a1',c.arancel_a1,'a2',c.arancel_a2,'a3',c.arancel_a3,'a4',c.arancel_a4) from public.renmcycf_config c where c.tenant_id=t.id limit 1),'{}'::jsonb),
  'categories',coalesce((select jsonb_object_agg(substring(c.clave from 5 for 2),left(c.valor,3000)) from public.renmcycf_contenido c where c.tenant_id=t.id and c.clave in ('cat_a1_desc','cat_a2_desc','cat_a3_desc','cat_a4_desc') and c.valor is not null),'{}'::jsonb))
 from asari_arm.projects p join public.saas_tenants t on t.id=p.tenant_id join public.wl_iris_settings s on s.tenant_id=t.id
 where p.key=p_project and p.enabled and p.connector_kind='local_tenant' and p.connector_state='verified' and t.activo and s.enabled and exists(select 1 from asari_arm.policy where not paused)
 limit 1),'{"state":"unavailable"}'::jsonb);
$$;
revoke all on function public.asari_arm_iris_core_knowledge(text) from public,anon,authenticated;
grant execute on function public.asari_arm_iris_core_knowledge(text) to service_role;
