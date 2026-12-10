
create table public.wl_legajo_photo_key (
 tenant_id uuid not null references public.saas_tenants(id),
 dni text not null,
 object_id uuid not null default gen_random_uuid(),
 primary key(tenant_id,dni),
 unique(object_id)
);
alter table public.wl_legajo_photo_key enable row level security;
revoke all on public.wl_legajo_photo_key from public,anon,authenticated;
grant all on public.wl_legajo_photo_key to service_role;
create function public.wl_legajo_photo_object(p_tenant uuid,p_dni text) returns uuid
language plpgsql security invoker set search_path='' as $$
declare k uuid;
begin
 if p_dni !~ '^[0-9]{7,9}$' or not exists(select 1 from public.renmcycf_padron p where p.tenant_id=p_tenant and p.dni=p_dni and p.deleted_at is null) then return null; end if;
 insert into public.wl_legajo_photo_key(tenant_id,dni) values(p_tenant,p_dni)
 on conflict(tenant_id,dni) do nothing;
 select object_id into k from public.wl_legajo_photo_key where tenant_id=p_tenant and dni=p_dni;
 return k;
end $$;
revoke all on function public.wl_legajo_photo_object(uuid,text) from public,anon,authenticated;
grant execute on function public.wl_legajo_photo_object(uuid,text) to service_role;
-- Only the service may write into the reserved canonical photo directory.
create policy wl_legajo_canonical_photo_insert on storage.objects as restrictive for insert to anon,authenticated
with check(not (bucket_id='renmcycf-media' and name like 'legajo-canonical/%'));
create policy wl_legajo_canonical_photo_update on storage.objects as restrictive for update to anon,authenticated
using(not (bucket_id='renmcycf-media' and name like 'legajo-canonical/%'))
with check(not (bucket_id='renmcycf-media' and name like 'legajo-canonical/%'));
create policy wl_legajo_canonical_photo_delete on storage.objects as restrictive for delete to anon,authenticated
using(not (bucket_id='renmcycf-media' and name like 'legajo-canonical/%'));
-- A new credential inherits the existing profile photo instead of creating a separate reference.
create function wl_preautorizaciones_private.wl_photo_inherit() returns trigger language plpgsql security invoker set search_path='' as $$
declare existing text; n bigint;
begin
 if new.tenant_id is null or new.dni is null or new.deleted_at is not null then return new; end if;
 if tg_op='UPDATE' then
  if (new.tenant_id,new.dni) is not distinct from (old.tenant_id,old.dni) then return new; end if;
 end if;
 select count(distinct nullif(trim(p.foto_perfil_url),'')),min(nullif(trim(p.foto_perfil_url),''))
 into n,existing from public.renmcycf_padron p where p.tenant_id=new.tenant_id and p.dni=new.dni and p.id<>new.id and p.deleted_at is null;
 if n=1 then new.foto_perfil_url:=existing; end if;
 return new;
end $$;
revoke all on function wl_preautorizaciones_private.wl_photo_inherit() from public,anon,authenticated;
create trigger wl_photo_inherit before insert or update of dni,tenant_id on public.renmcycf_padron for each row execute function wl_preautorizaciones_private.wl_photo_inherit();
-- Propagate explicit photo edits to every credential for the exact DNI and tenant.
create function wl_preautorizaciones_private.wl_photo_sync() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if new.tenant_id is null or new.dni is null or new.deleted_at is not null or nullif(trim(new.foto_perfil_url),'') is null then return new; end if;
 if tg_op='UPDATE' then
  if new.foto_perfil_url is not distinct from old.foto_perfil_url then return new; end if;
 end if;
 update public.renmcycf_padron p set foto_perfil_url=new.foto_perfil_url
 where p.tenant_id=new.tenant_id and p.dni=new.dni and p.id<>new.id and p.deleted_at is null and p.foto_perfil_url is distinct from new.foto_perfil_url;
 return new;
end $$;
revoke all on function wl_preautorizaciones_private.wl_photo_sync() from public,anon,authenticated;
create trigger wl_photo_sync after update of foto_perfil_url on public.renmcycf_padron for each row execute function wl_preautorizaciones_private.wl_photo_sync();

