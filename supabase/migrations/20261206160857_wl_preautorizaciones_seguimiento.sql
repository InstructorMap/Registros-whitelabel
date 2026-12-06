
-- Separate tracking capability never authorizes a new registration.
create table public.wl_preautorizaciones_seguimiento(
 id uuid primary key default gen_random_uuid(),
 tenant_id uuid not null references public.saas_tenants(id),
 autorizacion_id uuid not null references public.wl_preautorizaciones(id),
 codigo_hash text not null check(codigo_hash ~ '^[a-f0-9]{64}$'),
 upload_scope uuid not null default gen_random_uuid(),
 vence timestamptz not null default (now()+interval '1 year'),
 created_at timestamptz not null default now(),
 unique(tenant_id,codigo_hash)
);
alter table public.wl_preautorizaciones_seguimiento enable row level security;
revoke all on public.wl_preautorizaciones_seguimiento from public,anon,authenticated;

create function wl_preautorizaciones_private.apply_with_receipt(t uuid, token text, op text, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; aid uuid; tracking text;
begin
 result:=wl_preautorizaciones_private.public_apply(t,token,op,payload);
 if op='submit' then
   select id into strict aid from public.wl_preautorizaciones where tenant_id=t and codigo_hash=encode(sha256(convert_to(token,'UTF8')),'hex');
   tracking:=encode(extensions.gen_random_bytes(32),'hex');
   insert into public.wl_preautorizaciones_seguimiento(tenant_id,autorizacion_id,codigo_hash)
   values(t,aid,encode(sha256(convert_to(tracking,'UTF8')),'hex'));
   result:=result||jsonb_build_object('seguimiento',tracking);
 end if;
 return result;
end $$;
revoke all on function wl_preautorizaciones_private.apply_with_receipt(uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.apply_with_receipt(uuid,text,text,jsonb) to anon,authenticated;
create or replace function public.wl_preautorizaciones_inscripcion(p_tenant uuid,p_codigo text,p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$
 select wl_preautorizaciones_private.apply_with_receipt(p_tenant,p_codigo,p_op,p_payload);
$$;
revoke execute on function wl_preautorizaciones_private.public_apply(uuid,text,text,jsonb) from anon,authenticated;

create function wl_preautorizaciones_private.track(t uuid, token text, op text, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.wl_preautorizaciones_seguimiento%rowtype; sid uuid; path text; rows jsonb;
begin
 if token is null or token !~ '^[a-f0-9]{64}$' or op not in ('inspect','correct') then raise exception 'Seguimiento inválido o vencido' using errcode='42501'; end if;
 select * into a from public.wl_preautorizaciones_seguimiento q where q.tenant_id=t and q.codigo_hash=encode(sha256(convert_to(token,'UTF8')),'hex') and q.vence>now()
 and exists(select 1 from public.saas_tenants st where st.id=t and st.activo);
 if not found then raise exception 'Seguimiento inválido o vencido' using errcode='42501'; end if;
 if op='correct' then
   sid:=(payload->>'id')::uuid;path:=payload->>'archivo';
   if path is null or left(path,length(t::text||'/'||a.upload_scope::text||'/'))<>t::text||'/'||a.upload_scope::text||'/' or split_part(path,'/',3) !~ ('^correccion-'||sid::text||'-') or not exists(select 1 from storage.objects o where o.bucket_id='wl-preaut-docs' and o.name=path) then raise exception 'Archivo de subsanación inválido'; end if;
   update public.renmcycf_solicitudes s set correccion_url='wl-preaut-docs/'||path,estado='PENDIENTE'
   where s.id=sid and s.tenant_id=t and s.estado='OBSERVADO' and s.deleted_at is null
   and exists(select 1 from public.wl_preautorizaciones_cursos c where c.autorizacion_id=a.autorizacion_id and c.tenant_id=t and c.solicitud_id=s.id);
   if not found then raise exception 'Expediente no disponible para corregir'; end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'curso',c.curso,'categoria',c.categoria,'vigencia_meses',c.vigencia_meses,'estado',s.estado,'observaciones',s.observaciones) order by c.created_at,c.id),'[]')
 into rows from public.wl_preautorizaciones_cursos c join public.renmcycf_solicitudes s on s.id=c.solicitud_id and s.tenant_id=t
 where c.autorizacion_id=a.autorizacion_id and c.tenant_id=t and s.deleted_at is null;
 return jsonb_build_object('cursos',rows,'upload_scope',a.upload_scope,'vence',a.vence);
end $$;
revoke all on function wl_preautorizaciones_private.track(uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.track(uuid,text,text,jsonb) to anon,authenticated;
create function public.wl_preautorizaciones_seguir(p_tenant uuid,p_codigo text,p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$
 select wl_preautorizaciones_private.track(p_tenant,p_codigo,p_op,p_payload);
$$;
revoke all on function public.wl_preautorizaciones_seguir(uuid,text,text,jsonb) from public,anon,authenticated;


grant execute on function public.wl_preautorizaciones_seguir(uuid,text,text,jsonb) to anon,authenticated;
create function wl_preautorizaciones_private.correction_allowed(path text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.wl_preautorizaciones_seguimiento q join public.wl_preautorizaciones_cursos c on c.autorizacion_id=q.autorizacion_id and c.tenant_id=q.tenant_id
 join public.renmcycf_solicitudes s on s.id=c.solicitud_id and s.tenant_id=q.tenant_id
 where q.vence>now() and s.estado='OBSERVADO' and s.deleted_at is null
 and split_part(path,'/',1)=q.tenant_id::text and split_part(path,'/',2)=q.upload_scope::text
 and split_part(path,'/',3) ~ ('^correccion-'||s.id::text||'-[a-f0-9-]{36}\.(jpg|jpeg|png|webp|gif|heic|heif|pdf)$') and split_part(path,'/',4)='');
$$;
revoke all on function wl_preautorizaciones_private.correction_allowed(text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.correction_allowed(text) to anon,authenticated;
create policy wl_preaut_correction_upload on storage.objects for insert to anon,authenticated with check(bucket_id='wl-preaut-docs' and wl_preautorizaciones_private.correction_allowed(name));

-- Lock the normal insert path against special registrations and prevent attaching a
-- legacy padrón row to a protected special application. Other existing rows unchanged.
create function wl_preautorizaciones_private.check_legacy(t uuid,d text,c text,sid uuid) returns void
language plpgsql security definer set search_path='' as $$
declare dni_norm text;
begin
 if sid is not null and exists(select 1 from public.renmcycf_solicitudes s where s.id=sid and s.wl_preaut_curso_id is not null) then raise exception 'Usá el circuito de aprobación preautorizada' using errcode='42501'; end if;
 if t is null or d is null or c is null then return; end if;
 dni_norm:=regexp_replace(d,'[^0-9]','','g');
 perform pg_advisory_xact_lock(hashtextextended(t::text||':'||dni_norm,0));
 if exists(select 1 from public.wl_preautorizaciones_cursos k join public.wl_preautorizaciones p on p.id=k.autorizacion_id
 where k.tenant_id=t and k.dni=dni_norm and wl_preautorizaciones_private.norm(k.curso)=wl_preautorizaciones_private.norm(c)
 and (k.solicitud_id is not null or (not p.revocada and p.vence_acceso>now()))) then raise exception 'El curso pertenece a una inscripción preautorizada'; end if;
end $$;
revoke all on function wl_preautorizaciones_private.check_legacy(uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.check_legacy(uuid,text,text,uuid) to anon,authenticated;
create function wl_preautorizaciones_private.guard_legacy() returns trigger language plpgsql security invoker set search_path='' as $$
declare sid uuid;
begin
 if new.wl_preaut_curso_id is not null then return new; end if;
 if tg_table_name='renmcycf_padron' then sid:=new.solicitud_id;
 else
   if new.tipo_tramite='PREAUTORIZADA' or new.wl_vigencia_meses is not null then raise exception 'Alta especial no autorizada' using errcode='42501'; end if;
 end if;
 if tg_op='UPDATE' then
   if (new.tenant_id,new.dni,new.profesion) is not distinct from (old.tenant_id,old.dni,old.profesion) then
      if tg_table_name='renmcycf_solicitudes' then return new;
      elsif new.solicitud_id is not distinct from old.solicitud_id then return new; end if;
   end if;
 end if;
 perform wl_preautorizaciones_private.check_legacy(new.tenant_id,new.dni,new.profesion,sid);
 return new;
end $$;
revoke all on function wl_preautorizaciones_private.guard_legacy() from public,anon,authenticated;
create trigger wl_preaut_legacy_sol before insert or update on public.renmcycf_solicitudes for each row execute function wl_preautorizaciones_private.guard_legacy();
create trigger wl_preaut_legacy_padron before insert or update on public.renmcycf_padron for each row execute function wl_preautorizaciones_private.guard_legacy();
