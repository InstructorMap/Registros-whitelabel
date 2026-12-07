
-- 5.1: minimal public credential and statistics endpoints. No document or contact columns in lookup.
create function wl_preautorizaciones_private.public_credentials(t uuid,term text) returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (
 select p.id,p.nombres,p.apellidos,p.profesion,p.categoria,p.matricula_oficial,p.numero_credencial,p.estado_legal,p.fecha_vencimiento,p.fecha_alta,p.foto_perfil_url,p.especialidades,p.blockchain_txid
 from public.renmcycf_padron p join public.saas_tenants s on s.id=p.tenant_id and s.activo
 where p.tenant_id=t and p.deleted_at is null and length(trim(term)) between 4 and 100
 and (p.matricula_oficial=trim(term) or p.numero_credencial=trim(term) or (trim(term) ~ '^[0-9]{7,9}$' and p.dni=trim(term)))
 order by p.fecha_alta desc limit 20) x
$$;
create function wl_preautorizaciones_private.public_count(t uuid) returns bigint language sql stable security definer set search_path='' as $$
 select count(distinct p.dni) from public.renmcycf_padron p join public.saas_tenants s on s.id=p.tenant_id and s.activo where p.tenant_id=t and p.deleted_at is null and p.estado_legal='ACTIVO'
$$;
create function wl_preautorizaciones_private.public_directory(t uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (
 select distinct on(p.dni) p.id,p.nombres,p.apellidos,p.profesion,p.categoria,p.especialidades,p.provincia_laboral,p.foto_perfil_url
 from public.renmcycf_padron p join public.saas_tenants s on s.id=p.tenant_id and s.activo
 where p.tenant_id=t and p.deleted_at is null and p.estado_legal='ACTIVO' and p.figurar_directorio is true
 order by p.dni,p.fecha_alta desc limit 1000) x
$$;
create function public.wl_public_credentials(p_tenant uuid,p_term text) returns jsonb language sql stable security invoker set search_path='' as $$ select wl_preautorizaciones_private.public_credentials(p_tenant,p_term) $$;
create function public.wl_public_count(p_tenant uuid) returns bigint language sql stable security invoker set search_path='' as $$ select wl_preautorizaciones_private.public_count(p_tenant) $$;
create function public.wl_public_directory(p_tenant uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select wl_preautorizaciones_private.public_directory(p_tenant) $$;
revoke all on function wl_preautorizaciones_private.public_credentials(uuid,text),wl_preautorizaciones_private.public_count(uuid),wl_preautorizaciones_private.public_directory(uuid),public.wl_public_credentials(uuid,text),public.wl_public_count(uuid),public.wl_public_directory(uuid) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.public_credentials(uuid,text),wl_preautorizaciones_private.public_count(uuid),wl_preautorizaciones_private.public_directory(uuid),public.wl_public_credentials(uuid,text),public.wl_public_count(uuid),public.wl_public_directory(uuid) to anon,authenticated;
-- Ordinary legajo grants: staff issues short-lived random access codes after independent identity verification.
create table asari_arm.private_legajo_grants (
 id uuid primary key default gen_random_uuid(), tenant_id uuid not null references public.saas_tenants(id), member_id uuid not null references public.renmcycf_padron(id),
 code_hash bytea not null unique, expires_at timestamptz not null, issued_by uuid not null, created_at timestamptz not null default now(), revoked_at timestamptz
);
alter table asari_arm.private_legajo_grants enable row level security;
revoke all on asari_arm.private_legajo_grants from public,anon,authenticated;
create function asari_arm.private_legajo_issue(t uuid,m uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare token text:=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-',''); v_exp timestamptz:=now()+interval '24 hours';
begin
 if not wl_preautorizaciones_private.admin(t) then raise exception 'No autorizado' using errcode='42501';end if;
 if not exists(select 1 from public.renmcycf_padron p where p.id=m and p.tenant_id=t and p.deleted_at is null) then raise exception 'Credencial no disponible' using errcode='22023';end if;
 update asari_arm.private_legajo_grants set revoked_at=now() where tenant_id=t and member_id=m and revoked_at is null;
 insert into asari_arm.private_legajo_grants(tenant_id,member_id,code_hash,expires_at,issued_by) values(t,m,sha256(convert_to(token,'UTF8')),v_exp,auth.uid());
 return jsonb_build_object('code',token,'expires_at',v_exp);
end $$;
create function public.wl_private_legajo_issue(p_tenant uuid,p_member uuid) returns jsonb language sql security invoker set search_path='' as $$ select asari_arm.private_legajo_issue(p_tenant,p_member) $$;
create function asari_arm.private_legajo_read(t uuid,token text) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce((select jsonb_build_object('id',p.id,'nombres',p.nombres,'apellidos',p.apellidos,'dni',p.dni,'profesion',p.profesion,'categoria',p.categoria,'matricula_oficial',p.matricula_oficial,'numero_credencial',p.numero_credencial,'estado_legal',p.estado_legal,'fecha_alta',p.fecha_alta,'fecha_vencimiento',p.fecha_vencimiento,'foto_perfil_url',p.foto_perfil_url,'especialidades',p.especialidades,'private_readonly',true)
 from asari_arm.private_legajo_grants g join public.renmcycf_padron p on p.id=g.member_id and p.tenant_id=g.tenant_id join public.saas_tenants s on s.id=p.tenant_id and s.activo
 where g.tenant_id=t and token ~ '^[0-9a-f]{64}$' and g.code_hash=sha256(convert_to(token,'UTF8')) and g.expires_at>now() and g.revoked_at is null and p.deleted_at is null),'null'::jsonb)
$$;
create function public.wl_private_legajo_read(p_tenant uuid,p_code text) returns jsonb language sql stable security invoker set search_path='' as $$ select asari_arm.private_legajo_read(p_tenant,p_code) $$;
revoke all on function asari_arm.private_legajo_issue(uuid,uuid),public.wl_private_legajo_issue(uuid,uuid),asari_arm.private_legajo_read(uuid,text),public.wl_private_legajo_read(uuid,text) from public,anon,authenticated;
grant execute on function asari_arm.private_legajo_issue(uuid,uuid),public.wl_private_legajo_issue(uuid,uuid) to authenticated;
grant execute on function asari_arm.private_legajo_read(uuid,text),public.wl_private_legajo_read(uuid,text) to anon,authenticated;
