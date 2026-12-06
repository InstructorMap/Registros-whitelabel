-- Administrative preauthorizations; never expose stored hashes to browser clients.
create schema if not exists wl_preautorizaciones_private;
revoke all on schema wl_preautorizaciones_private from public, anon, authenticated;
grant usage on schema wl_preautorizaciones_private to authenticated;

create function wl_preautorizaciones_private.role_manager(t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
 select auth.uid() is not null and (
 exists(select 1 from auth.users u where u.id=auth.uid() and u.email_confirmed_at is not null
 and encode(sha256(convert_to(lower(u.email),'UTF8')),'hex')='f855b1e5d055fe3ceaf0d62012f3ba08303e466e4604f9c6f24b34abee0b95ae')
 or exists(select 1 from public.renmcycf_roles r where r.tenant_id=t and r.user_id=auth.uid() and r.activo
 and (r.rol in ('superadmin','director') or r.modulos_permitidos @> '["mod-sistema"]'::jsonb)));
$$;
revoke all on function wl_preautorizaciones_private.role_manager(uuid) from public, anon, authenticated;

-- The legacy roles table allows broad writes. Protect the authorization source
-- without changing existing authorized role-management or own last-login flows.
create function wl_preautorizaciones_private.guard_roles() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
 if current_setting('role',true) not in ('anon','authenticated') and auth.uid() is null then
   if tg_op='DELETE' then return old; else return new; end if;
 end if;
 if auth.uid() is null then raise exception 'Acceso denegado' using errcode='42501'; end if;
 if tg_op='UPDATE' and old.user_id=auth.uid() and old.activo
 and (to_jsonb(new)-'ultimo_acceso')=(to_jsonb(old)-'ultimo_acceso') then return new; end if;
 if tg_op='INSERT' then
   if wl_preautorizaciones_private.role_manager(new.tenant_id) then return new; end if;
 elsif tg_op='DELETE' then
   if wl_preautorizaciones_private.role_manager(old.tenant_id) then return old; end if;
 else
   if wl_preautorizaciones_private.role_manager(old.tenant_id) and wl_preautorizaciones_private.role_manager(new.tenant_id) then return new; end if;
 end if;
 raise exception 'Acceso denegado a gestión de roles' using errcode='42501';
end $$;
revoke all on function wl_preautorizaciones_private.guard_roles() from public, anon, authenticated;
create trigger wl_preaut_guard_roles before insert or update or delete on public.renmcycf_roles
for each row execute function wl_preautorizaciones_private.guard_roles();
revoke insert,update,delete,truncate,trigger on public.renmcycf_roles from public,anon;
revoke truncate,trigger on public.renmcycf_roles from authenticated;

create table public.wl_preautorizaciones_auditoria (
 id uuid primary key default gen_random_uuid(),
 tenant_id uuid not null references public.saas_tenants(id),
 autorizacion_id uuid not null references public.wl_preautorizaciones(id),
 actor_id uuid not null,
 accion text not null check(accion in ('crear','agregar_cursos','revocar','regenerar')),
 detalles jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
alter table public.wl_preautorizaciones_auditoria enable row level security;
revoke all on public.wl_preautorizaciones_auditoria from public,anon,authenticated;
create index wl_preaut_audit_tenant_idx on public.wl_preautorizaciones_auditoria(tenant_id,created_at desc);

create function wl_preautorizaciones_private.admin(t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
 select auth.uid() is not null and exists(select 1 from public.saas_tenants s where s.id=t and s.activo)
 and exists(select 1 from public.renmcycf_roles r where r.tenant_id=t and r.user_id=auth.uid()
 and r.activo and r.rol in ('superadmin','director'));
$$;
revoke all on function wl_preautorizaciones_private.admin(uuid) from public,anon,authenticated;

create function wl_preautorizaciones_private.norm(v text) returns text
language sql immutable set search_path = '' as $$
 select lower(regexp_replace(btrim(coalesce(v,'')),'[[:space:]]+',' ','g'));
$$;
revoke all on function wl_preautorizaciones_private.norm(text) from public,anon,authenticated;

create function wl_preautorizaciones_private.manage(t uuid, op text, payload jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
 a public.wl_preautorizaciones%rowtype;
 d text; c jsonb; nombre text; cat text; meses integer; dias integer;
 codigo text; n integer; salida jsonb; evento text; filtro text;
begin
 if not wl_preautorizaciones_private.admin(t) then raise exception 'Acceso denegado' using errcode='42501'; end if;
 if op='list' then
   filtro:=coalesce(payload->>'estado','todos');
   select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) into salida
   from (select * from (
    select p.id,p.dni,p.vence_acceso,p.created_at,
     case when not exists(select 1 from public.wl_preautorizaciones_cursos k where k.autorizacion_id=p.id and k.tenant_id=t and k.solicitud_id is null) then 'utilizada'
     when p.revocada then 'revocada' when p.vence_acceso<=now() then 'vencida' else 'pendiente' end as estado,
     (select coalesce(jsonb_agg(jsonb_build_object('id',k.id,'curso',k.curso,'categoria',k.categoria,'vigencia_meses',k.vigencia_meses,'utilizado',k.solicitud_id is not null) order by k.created_at,k.id),'[]'::jsonb)
      from public.wl_preautorizaciones_cursos k where k.autorizacion_id=p.id and k.tenant_id=t) cursos
    from public.wl_preautorizaciones p where p.tenant_id=t and (coalesce(payload->>'dni','')='' or p.dni=payload->>'dni')
   ) z where filtro='todos' or z.estado=filtro order by created_at desc,id limit 100 offset greatest(0,coalesce((payload->>'offset')::integer,0))) q;
   return salida;
 elsif op='audit' then
   select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc),'[]'::jsonb) into salida from
   (select accion,autorizacion_id,actor_id,detalles,created_at from public.wl_preautorizaciones_auditoria where tenant_id=t
    and autorizacion_id=(payload->>'id')::uuid order by created_at desc limit 100) q;
   return salida;
 end if;
 if op not in ('create','revoke','regenerate') then raise exception 'Operación inválida'; end if;
 dias:=coalesce((payload->>'dias')::integer,30);
 if dias not between 1 and 90 then raise exception 'El acceso debe durar entre 1 y 90 días'; end if;
 if op='create' then
   d:=btrim(coalesce(payload->>'dni',''));
   if d !~ '^[0-9]{6,9}$' then raise exception 'DNI inválido'; end if;
   if jsonb_typeof(payload->'cursos') is distinct from 'array' then raise exception 'Cursos requeridos'; end if;
   n:=jsonb_array_length(payload->'cursos');
   if n not between 1 and 30 then raise exception 'Ingresá entre 1 y 30 cursos'; end if;
   perform pg_advisory_xact_lock(hashtextextended(t::text||':'||d,0));
   select * into a from public.wl_preautorizaciones where tenant_id=t and dni=d for update;
   evento:=case when found then 'agregar_cursos' else 'crear' end;
   for c in select value from jsonb_array_elements(payload->'cursos') loop
     nombre:=btrim(coalesce(c->>'curso','')); cat:=c->>'categoria'; meses:=(c->>'vigencia_meses')::integer;
     if length(nombre) not between 1 and 300 or cat is null or cat not in ('A1','A2','A3','A4') or meses is null or meses not in (12,24) then raise exception 'Curso, categoría o vigencia inválidos'; end if;
     if exists(select 1 from public.renmcycf_padron p where p.tenant_id=t and regexp_replace(p.dni,'[^0-9]','','g')=d and wl_preautorizaciones_private.norm(p.profesion)=wl_preautorizaciones_private.norm(nombre))
     or exists(select 1 from public.renmcycf_solicitudes s where s.tenant_id=t and regexp_replace(s.dni,'[^0-9]','','g')=d and s.deleted_at is null and lower(coalesce(s.estado,'')) not in ('rechazado','rechazada','cancelado','cancelada') and wl_preautorizaciones_private.norm(s.profesion)=wl_preautorizaciones_private.norm(nombre))
     or exists(select 1 from public.wl_preautorizaciones_cursos k where k.tenant_id=t and k.dni=d and wl_preautorizaciones_private.norm(k.curso)=wl_preautorizaciones_private.norm(nombre))
     then raise exception 'El DNI ya tiene registrado o autorizado el curso indicado'; end if;
   end loop;
   codigo:=encode(extensions.gen_random_bytes(32),'hex');
   if a.id is null then
      insert into public.wl_preautorizaciones(tenant_id,dni,codigo_hash,vence_acceso)
      values(t,d,encode(sha256(convert_to(codigo,'UTF8')),'hex'),now()+make_interval(days=>dias)) returning * into a;
   else
      update public.wl_preautorizaciones set codigo_hash=encode(sha256(convert_to(codigo,'UTF8')),'hex'),vence_acceso=now()+make_interval(days=>dias),revocada=false where id=a.id and tenant_id=t returning * into a;
   end if;
   for c in select value from jsonb_array_elements(payload->'cursos') loop
      insert into public.wl_preautorizaciones_cursos(autorizacion_id,tenant_id,dni,curso,categoria,vigencia_meses)
      values(a.id,t,d,btrim(c->>'curso'),c->>'categoria',(c->>'vigencia_meses')::integer);
   end loop;
 else
   select * into a from public.wl_preautorizaciones where id=(payload->>'id')::uuid and tenant_id=t for update;
   if not found then raise exception 'Autorización inexistente'; end if;
   if not exists(select 1 from public.wl_preautorizaciones_cursos k where k.autorizacion_id=a.id and k.tenant_id=t and k.solicitud_id is null) then raise exception 'Todos los cursos ya fueron utilizados'; end if;
   if op='revoke' then
     if a.revocada then raise exception 'La autorización ya está revocada'; end if;
     update public.wl_preautorizaciones set revocada=true where id=a.id and tenant_id=t returning * into a;
     evento:='revocar';
   else
     codigo:=encode(extensions.gen_random_bytes(32),'hex');
     update public.wl_preautorizaciones set codigo_hash=encode(sha256(convert_to(codigo,'UTF8')),'hex'),vence_acceso=now()+make_interval(days=>dias),revocada=false where id=a.id and tenant_id=t returning * into a;
     evento:='regenerar';
   end if;
 end if;
 insert into public.wl_preautorizaciones_auditoria(tenant_id,autorizacion_id,actor_id,accion,detalles)
 values(t,a.id,auth.uid(),evento,jsonb_build_object('cursos_agregados',coalesce(n,0),'vence_acceso',a.vence_acceso));
 return jsonb_build_object('id',a.id,'codigo',codigo,'vence_acceso',a.vence_acceso);
end $$;
revoke all on function wl_preautorizaciones_private.manage(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.manage(uuid,text,jsonb) to authenticated;

create function public.wl_preautorizaciones_admin(p_tenant uuid,p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path = '' as $$
 select wl_preautorizaciones_private.manage(p_tenant,p_op,p_payload);
$$;
revoke all on function public.wl_preautorizaciones_admin(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.wl_preautorizaciones_admin(uuid,text,jsonb) to authenticated;
