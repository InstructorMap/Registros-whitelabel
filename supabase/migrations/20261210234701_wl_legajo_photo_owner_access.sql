create table public.wl_legajo_photo_access (
 tenant_id uuid not null references public.saas_tenants(id),
 dni text not null check(dni ~ '^[0-9]{7,9}$'),
 activation_hash text unique check(activation_hash is null or activation_hash ~ '^[a-f0-9]{64}$'),
 activation_expires timestamptz,
 session_hash text unique check(session_hash is null or session_hash ~ '^[a-f0-9]{64}$'),
 session_expires timestamptz,
 issued_by uuid not null,
 updated_at timestamptz not null default now(),
 primary key(tenant_id,dni)
);
alter table public.wl_legajo_photo_access enable row level security;
revoke all on public.wl_legajo_photo_access from public,anon,authenticated;
grant all on public.wl_legajo_photo_access to service_role;
create function public.wl_legajo_photo_activate(p_tenant uuid,p_activation_hash text,p_session_hash text)
returns text language plpgsql security invoker set search_path='' as $$
declare member_dni text;
begin
 update public.wl_legajo_photo_access a set activation_hash=null,activation_expires=null,session_hash=p_session_hash,session_expires=now()+interval '30 days',updated_at=now()
 where a.tenant_id=p_tenant and a.activation_hash=p_activation_hash and a.activation_expires>now()
 and exists(select 1 from public.saas_tenants t where t.id=a.tenant_id and t.activo)
 and exists(select 1 from public.renmcycf_padron p where p.tenant_id=a.tenant_id and p.dni=a.dni and p.deleted_at is null and p.estado_legal='ACTIVO')
 returning a.dni into member_dni;
 return member_dni;
end $$;
revoke all on function public.wl_legajo_photo_activate(uuid,text,text) from public,anon,authenticated;
grant execute on function public.wl_legajo_photo_activate(uuid,text,text) to service_role;

