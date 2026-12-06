
-- Only the server-side signer can retrieve approved member document paths.
create function public.wl_preautorizaciones_legajo(p_tenant uuid,p_codigo text) returns jsonb
language sql security invoker set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(p) order by p.fecha_alta desc,p.id),'[]'::jsonb)
 from public.wl_preautorizaciones_seguimiento q
 join public.wl_preautorizaciones_cursos c on c.autorizacion_id=q.autorizacion_id and c.tenant_id=q.tenant_id
 join public.renmcycf_solicitudes s on s.id=c.solicitud_id and s.tenant_id=q.tenant_id and s.estado='APROBADO'
 join public.renmcycf_padron p on p.solicitud_id=s.id and p.wl_preaut_curso_id=c.id and p.tenant_id=q.tenant_id
 join public.saas_tenants t on t.id=q.tenant_id and t.activo
 where q.tenant_id=p_tenant and p_codigo ~ '^[a-f0-9]{64}$'
 and q.codigo_hash=encode(sha256(convert_to(p_codigo,'UTF8')),'hex') and q.vence>now()
 and s.deleted_at is null and p.deleted_at is null;
$$;
revoke all on function public.wl_preautorizaciones_legajo(uuid,text) from public,anon,authenticated;
grant execute on function public.wl_preautorizaciones_legajo(uuid,text) to service_role;
grant select on public.wl_preautorizaciones_seguimiento to service_role;
