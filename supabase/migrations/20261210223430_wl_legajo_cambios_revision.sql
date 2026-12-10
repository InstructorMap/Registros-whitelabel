
create table public.wl_legajo_cambios (
 id uuid primary key default gen_random_uuid(),
 tenant_id uuid not null references public.saas_tenants(id),
 dni text not null check(dni ~ '^[0-9]{7,9}$'),
 tipo text not null check(tipo in ('photo','profile')),
 estado text not null default 'PENDIENTE' check(estado in ('PENDIENTE','APROBADO','RECHAZADO')),
 foto text check(foto is null or length(foto)<=1200000),
 perfil jsonb,
 creado timestamptz not null default now(),
 resuelto timestamptz,
 resuelto_por uuid
);
alter table public.wl_legajo_cambios enable row level security;
revoke all on public.wl_legajo_cambios from public,anon,authenticated;
grant select on public.wl_legajo_cambios to authenticated;
grant all on public.wl_legajo_cambios to service_role;
create policy wl_legajo_cambios_staff on public.wl_legajo_cambios for select to authenticated
using (wl_preautorizaciones_private.staff(tenant_id,'mod-padron'));
create unique index wl_legajo_cambios_pending on public.wl_legajo_cambios(tenant_id,dni,tipo) where estado='PENDIENTE';
create index wl_legajo_cambios_recent on public.wl_legajo_cambios(tenant_id,creado);
create function public.wl_legajo_cambio_submit(p_tenant uuid,p_dni text,p_tipo text,p_foto text,p_perfil jsonb)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 if p_tipo not in ('photo','profile') or p_dni !~ '^[0-9]{7,9}$' then return false; end if;
 if not exists(select 1 from public.renmcycf_padron p join public.saas_tenants t on t.id=p.tenant_id and t.activo where p.tenant_id=p_tenant and p.dni=p_dni and p.deleted_at is null and p.estado_legal='ACTIVO') then return false; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_tenant::text||':legajo-cambios',0));
 if (select count(*) from public.wl_legajo_cambios where tenant_id=p_tenant and creado>now()-interval '1 day')>=200 or
 (select count(*) from public.wl_legajo_cambios where tenant_id=p_tenant and dni=p_dni and tipo=p_tipo and creado>now()-interval '1 day')>=3 or
 exists(select 1 from public.wl_legajo_cambios where tenant_id=p_tenant and dni=p_dni and tipo=p_tipo and estado='PENDIENTE') then return false; end if;
 insert into public.wl_legajo_cambios(tenant_id,dni,tipo,foto,perfil) values(p_tenant,p_dni,p_tipo,p_foto,p_perfil);
 return true;
end $$;
revoke all on function public.wl_legajo_cambio_submit(uuid,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.wl_legajo_cambio_submit(uuid,text,text,text,jsonb) to service_role;
create function public.wl_legajo_cambio_resolver(p_id uuid,p_tenant uuid,p_admin uuid,p_aprobar boolean,p_foto_url text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare r public.wl_legajo_cambios%rowtype;
begin
 if not exists(select 1 from public.renmcycf_roles x join public.saas_tenants t on t.id=x.tenant_id and t.activo where x.tenant_id=p_tenant and x.user_id=p_admin and x.activo and (x.rol in ('superadmin','director') or x.modulos_permitidos @> jsonb_build_array('mod-padron'))) then return false; end if;
 select * into r from public.wl_legajo_cambios where id=p_id and tenant_id=p_tenant and estado='PENDIENTE' for update;
 if not found then return false; end if;
 if p_aprobar then
  if r.tipo='photo' then
   if p_foto_url is null then return false; end if;
   update public.renmcycf_padron set foto_perfil_url=p_foto_url where tenant_id=r.tenant_id and dni=r.dni and deleted_at is null;
  else
   update public.renmcycf_padron set telefono=r.perfil->>'telefono',email=r.perfil->>'email',provincia_laboral=r.perfil->>'provincia_laboral',facebook_url=r.perfil->>'facebook_url',instagram_url=r.perfil->>'instagram_url',linkedin_url=r.perfil->>'linkedin_url',figurar_directorio=(r.perfil->>'figurar_directorio')::boolean where tenant_id=r.tenant_id and dni=r.dni and deleted_at is null;
  end if;
  if not found then return false; end if;
 end if;
 update public.wl_legajo_cambios set estado=case when p_aprobar then 'APROBADO' else 'RECHAZADO' end,resuelto=now(),resuelto_por=p_admin,foto=null,perfil=null where id=r.id;
 return true;
end $$;
revoke all on function public.wl_legajo_cambio_resolver(uuid,uuid,uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.wl_legajo_cambio_resolver(uuid,uuid,uuid,boolean,text) to service_role;

