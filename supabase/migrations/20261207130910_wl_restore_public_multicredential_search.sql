
create function wl_preautorizaciones_private.public_search_credentials(t uuid,term text) returns jsonb
language sql stable security definer set search_path='' as $$
 with matched as (
 select p.dni from public.renmcycf_padron p join public.saas_tenants s on s.id=p.tenant_id and s.activo
 where p.tenant_id=t and p.deleted_at is null and p.estado_legal='ACTIVO'
 and length(trim(term)) between 4 and 100 and (p.matricula_oficial=trim(term) or p.numero_credencial=trim(term) or (trim(term) ~ '^[0-9]{7,9}$' and p.dni=trim(term)))
 )
 select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (
 select p.id,p.nombres,p.apellidos,p.profesion,p.categoria,p.matricula_oficial,p.numero_credencial,p.estado_legal,p.fecha_vencimiento,p.fecha_alta,p.foto_perfil_url,p.especialidades,p.blockchain_txid
 from public.renmcycf_padron p where p.tenant_id=t and p.deleted_at is null and p.estado_legal='ACTIVO'
 and (p.dni in (select dni from matched) or ((p.matricula_oficial=trim(term) or p.numero_credencial=trim(term)) and exists(select 1 from matched)))
 order by case when p.matricula_oficial=trim(term) or p.numero_credencial=trim(term) then 0 else 1 end,p.fecha_alta desc limit 100) x
$$;
create function public.wl_public_search_credentials(p_tenant uuid,p_term text) returns jsonb language sql stable security invoker set search_path='' as $$ select wl_preautorizaciones_private.public_search_credentials(p_tenant,p_term) $$;
revoke all on function wl_preautorizaciones_private.public_search_credentials(uuid,text),public.wl_public_search_credentials(uuid,text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.public_search_credentials(uuid,text),public.wl_public_search_credentials(uuid,text) to anon,authenticated;
