
alter table public.wl_legajo_photo_access
 add column pin_hash text,
 add column pin_initial boolean not null default false,
 add column pin_expires timestamptz,
 add column pin_attempts int not null default 0,
 add column pin_window timestamptz;
create function public.wl_legajo_pin_issue(p_tenant uuid,p_dni text,p_admin uuid,p_pin text)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 if p_pin is null or p_pin !~ '^[0-9]{6}$' or not exists(select 1 from public.renmcycf_roles r join public.saas_tenants t on t.id=r.tenant_id and t.activo where r.tenant_id=p_tenant and r.user_id=p_admin and r.activo and r.rol in ('director','superadmin')) or not exists(select 1 from public.renmcycf_padron p where p.tenant_id=p_tenant and p.dni=p_dni and p.deleted_at is null and p.estado_legal='ACTIVO') then return false; end if;
 insert into public.wl_legajo_photo_access(tenant_id,dni,issued_by,pin_hash,pin_initial,pin_expires)
 values(p_tenant,p_dni,p_admin,extensions.crypt(p_pin,extensions.gen_salt('bf',10)),true,now()+interval '7 days')
 on conflict(tenant_id,dni) do update set issued_by=excluded.issued_by,pin_hash=excluded.pin_hash,pin_initial=true,pin_expires=excluded.pin_expires,pin_attempts=0,pin_window=null,activation_hash=null,activation_expires=null,session_hash=null,session_expires=null,updated_at=now();
 return true;
end $$;
create function public.wl_legajo_pin_login(p_tenant uuid,p_dni text,p_pin text,p_session_hash text,p_remember boolean)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare a public.wl_legajo_photo_access%rowtype; ttl integer;
begin
 if p_pin is null or p_pin !~ '^[0-9]{6}$' or p_session_hash is null or p_session_hash !~ '^[a-f0-9]{64}$' then return null; end if;
 select * into a from public.wl_legajo_photo_access where tenant_id=p_tenant and dni=p_dni for update;
 if not found or a.pin_hash is null or (a.pin_initial and (a.pin_expires is null or a.pin_expires<=now())) or not exists(select 1 from public.saas_tenants t where t.id=p_tenant and t.activo) or not exists(select 1 from public.renmcycf_padron p where p.tenant_id=p_tenant and p.dni=p_dni and p.deleted_at is null and p.estado_legal='ACTIVO') then return null; end if;
 if a.pin_window is null or a.pin_window<=now()-interval '15 minutes' then a.pin_attempts:=0;a.pin_window:=now();end if;
 if a.pin_attempts>=5 then return null;end if;
 if extensions.crypt(p_pin,a.pin_hash) is distinct from a.pin_hash then
 update public.wl_legajo_photo_access set pin_attempts=a.pin_attempts+1,pin_window=a.pin_window where tenant_id=p_tenant and dni=p_dni;
 return null;end if;
 ttl:=case when a.pin_initial then 600 when p_remember then 2592000 else 3600 end;
 update public.wl_legajo_photo_access set session_hash=p_session_hash,session_expires=now()+make_interval(secs=>ttl),pin_attempts=0,pin_window=null,updated_at=now() where tenant_id=p_tenant and dni=p_dni;
 return jsonb_build_object('initial',a.pin_initial,'expiresIn',ttl);
end $$;
create function public.wl_legajo_pin_change(p_tenant uuid,p_dni text,p_session_hash text,p_pin text,p_new_session_hash text,p_remember boolean)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 if p_pin is null or p_pin !~ '^[0-9]{6}$' or p_pin=right(p_dni,6) or p_pin in ('123456','654321','000000','111111','222222','333333','444444','555555','666666','777777','888888','999999') or p_new_session_hash is null or p_new_session_hash !~ '^[a-f0-9]{64}$' then return false;end if;
 update public.wl_legajo_photo_access a set pin_hash=extensions.crypt(p_pin,extensions.gen_salt('bf',10)),pin_initial=false,pin_expires=null,pin_attempts=0,pin_window=null,activation_hash=null,activation_expires=null,session_hash=p_new_session_hash,session_expires=now()+case when p_remember then interval '30 days' else interval '1 hour' end,updated_at=now()
 where a.tenant_id=p_tenant and a.dni=p_dni and a.session_hash=p_session_hash and a.session_expires>now()
 and exists(select 1 from public.saas_tenants t where t.id=a.tenant_id and t.activo)
 and exists(select 1 from public.renmcycf_padron p where p.tenant_id=a.tenant_id and p.dni=a.dni and p.deleted_at is null and p.estado_legal='ACTIVO');
 return found;
end $$;
revoke all on function public.wl_legajo_pin_issue(uuid,text,uuid,text),public.wl_legajo_pin_login(uuid,text,text,text,boolean),public.wl_legajo_pin_change(uuid,text,text,text,text,boolean) from public,anon,authenticated;
grant execute on function public.wl_legajo_pin_issue(uuid,text,uuid,text),public.wl_legajo_pin_login(uuid,text,text,text,boolean),public.wl_legajo_pin_change(uuid,text,text,text,text,boolean) to service_role;

