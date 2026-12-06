
-- 1.3: capability-based public application and protected document storage.
alter table public.wl_preautorizaciones add column upload_scope uuid not null default gen_random_uuid();
create unique index wl_preaut_code_tenant_idx on public.wl_preautorizaciones(tenant_id,codigo_hash);
alter table public.renmcycf_solicitudes add column wl_preaut_curso_id uuid references public.wl_preautorizaciones_cursos(id),
 add column wl_vigencia_meses integer check(wl_vigencia_meses in (12,24));
create unique index wl_sol_curso_unico on public.renmcycf_solicitudes(wl_preaut_curso_id) where wl_preaut_curso_id is not null;
alter table public.renmcycf_padron add column wl_preaut_curso_id uuid references public.wl_preautorizaciones_cursos(id);
create unique index wl_padron_curso_unico on public.renmcycf_padron(wl_preaut_curso_id) where wl_preaut_curso_id is not null;
alter table public.renmcycf_solicitudes alter column profesion type varchar(300);
alter table public.renmcycf_padron alter column profesion type varchar(300);

create function wl_preautorizaciones_private.staff(t uuid, modulo text) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.renmcycf_roles r join public.saas_tenants s on s.id=r.tenant_id
 where r.tenant_id=t and s.activo and r.user_id=auth.uid() and r.activo
 and (r.rol in ('superadmin','director') or r.modulos_permitidos @> jsonb_build_array(modulo)));
$$;
revoke all on function wl_preautorizaciones_private.staff(uuid,text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.staff(uuid,text) to authenticated,anon;
grant usage on schema wl_preautorizaciones_private to anon;

-- Restrictive policies narrow legacy broad access only for the special applications.
create policy wl_preaut_sol_read on public.renmcycf_solicitudes as restrictive for select to anon,authenticated
 using (wl_preaut_curso_id is null or wl_preautorizaciones_private.staff(tenant_id,'mod-solicitudes') or wl_preautorizaciones_private.staff(tenant_id,'mod-auditoria') or wl_preautorizaciones_private.staff(tenant_id,'mod-padron'));
create policy wl_preaut_sol_update on public.renmcycf_solicitudes as restrictive for update to anon,authenticated
 using (wl_preaut_curso_id is null or wl_preautorizaciones_private.staff(tenant_id,'mod-solicitudes') or wl_preautorizaciones_private.staff(tenant_id,'mod-auditoria'))
 with check (wl_preaut_curso_id is null or wl_preautorizaciones_private.staff(tenant_id,'mod-solicitudes') or wl_preautorizaciones_private.staff(tenant_id,'mod-auditoria'));
create policy wl_preaut_sol_delete on public.renmcycf_solicitudes as restrictive for delete to anon,authenticated using (wl_preaut_curso_id is null);
create policy wl_preaut_padron_update on public.renmcycf_padron as restrictive for update to anon,authenticated
 using (wl_preaut_curso_id is null or wl_preautorizaciones_private.staff(tenant_id,'mod-padron'))
 with check (wl_preaut_curso_id is null or wl_preautorizaciones_private.staff(tenant_id,'mod-padron'));
create policy wl_preaut_padron_delete on public.renmcycf_padron as restrictive for delete to anon,authenticated using (wl_preaut_curso_id is null);

-- The privileged functions below are the only creators of special rows. Existing
-- administrative updates cannot alter the approved course, category or DNI.
create function wl_preautorizaciones_private.guard_special() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if tg_op='INSERT' then
   if new.wl_preaut_curso_id is not null and current_user in ('anon','authenticated') then
     raise exception 'Alta preautorizada mediante circuito seguro' using errcode='42501';
   end if;
   if tg_table_name='renmcycf_solicitudes' and current_user in ('anon','authenticated') then
     if new.tipo_tramite='PREAUTORIZADA' or new.wl_vigencia_meses is not null then raise exception 'Alta especial no autorizada' using errcode='42501'; end if;
   end if;
   return new;
 end if;
 if old.wl_preaut_curso_id is distinct from new.wl_preaut_curso_id then raise exception 'Vínculo inmutable' using errcode='42501'; end if;
 if old.wl_preaut_curso_id is not null then
   if (new.dni,new.tenant_id,new.profesion,new.categoria) is distinct from (old.dni,old.tenant_id,old.profesion,old.categoria) then raise exception 'Campos preautorizados inmutables' using errcode='42501'; end if;
   if tg_table_name='renmcycf_solicitudes' then
     if (new.wl_vigencia_meses,new.carnets_solicitados,new.tipo_tramite,new.comprobante_url) is distinct from (old.wl_vigencia_meses,old.carnets_solicitados,old.tipo_tramite,old.comprobante_url) then raise exception 'Condiciones preautorizadas inmutables' using errcode='42501'; end if;
     if current_user in ('anon','authenticated') and new.estado is distinct from old.estado then
       if new.estado='APROBADO' or (old.estado='EN AUDITORIA' and new.estado='RECHAZADO' and not wl_preautorizaciones_private.staff(old.tenant_id,'mod-auditoria')) or (new.estado in ('EN AUDITORIA','OBSERVADO') and not wl_preautorizaciones_private.staff(old.tenant_id,'mod-solicitudes')) or new.estado not in ('EN AUDITORIA','OBSERVADO','RECHAZADO') or old.estado in ('APROBADO','RECHAZADO') then
         raise exception 'Cambio de estado no autorizado' using errcode='42501';
       end if;
     end if;
   elsif new.solicitud_id is distinct from old.solicitud_id then raise exception 'Expediente inmutable' using errcode='42501'; end if;
 end if;
 return new;
end $$;
revoke all on function wl_preautorizaciones_private.guard_special() from public,anon,authenticated;
create trigger wl_preaut_guard_sol before insert or update on public.renmcycf_solicitudes for each row execute function wl_preautorizaciones_private.guard_special();
create trigger wl_preaut_guard_padron before insert or update on public.renmcycf_padron for each row execute function wl_preautorizaciones_private.guard_special();

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('wl-preaut-docs','wl-preaut-docs',false,15728640,array['image/jpeg','image/png','image/webp','image/gif','image/heic','image/heif','application/pdf']);
create function wl_preautorizaciones_private.upload_allowed(path text) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.wl_preautorizaciones p join public.saas_tenants t on t.id=p.tenant_id
 where t.activo and not p.revocada and p.vence_acceso>now()
 and split_part(path,'/',1)=p.tenant_id::text and split_part(path,'/',2)=p.upload_scope::text
 and split_part(path,'/',3) ~ '^(foto|frente|dorso|diploma-[0-9]{1,2})-[a-f0-9-]{36}\.(jpg|jpeg|png|webp|gif|heic|heif|pdf)$' and split_part(path,'/',4)=''
 and exists(select 1 from public.wl_preautorizaciones_cursos c where c.autorizacion_id=p.id and c.solicitud_id is null));
$$;
revoke all on function wl_preautorizaciones_private.upload_allowed(text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.upload_allowed(text) to anon,authenticated;
create policy wl_preaut_upload on storage.objects for insert to anon,authenticated with check(bucket_id='wl-preaut-docs' and wl_preautorizaciones_private.upload_allowed(name));
create policy wl_preaut_docs_staff on storage.objects for select to authenticated using(bucket_id='wl-preaut-docs' and case when split_part(name,'/',1) ~ '^[a-f0-9-]{36}$' then (wl_preautorizaciones_private.staff(split_part(name,'/',1)::uuid,'mod-solicitudes') or wl_preautorizaciones_private.staff(split_part(name,'/',1)::uuid,'mod-auditoria') or wl_preautorizaciones_private.staff(split_part(name,'/',1)::uuid,'mod-padron')) else false end);

-- New code rotation also rotates the upload capability, without deleting submitted files.
create function wl_preautorizaciones_private.rotate_scope() returns trigger language plpgsql set search_path='' as $$
begin if new.codigo_hash is distinct from old.codigo_hash then new.upload_scope=gen_random_uuid(); end if; return new; end $$;
revoke all on function wl_preautorizaciones_private.rotate_scope() from public,anon,authenticated;
create trigger wl_preaut_rotate_scope before update on public.wl_preautorizaciones for each row execute function wl_preautorizaciones_private.rotate_scope();

create function wl_preautorizaciones_private.public_apply(t uuid, token text, op text, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.wl_preautorizaciones%rowtype; c public.wl_preautorizaciones_cursos%rowtype;
 s uuid; ids jsonb:='[]'; cursos jsonb; paths jsonb; v text; prefix text; n integer; k text; docs jsonb;
begin
 if op not in ('inspect','submit') or token is null or token !~ '^[a-f0-9]{64}$' then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
 select * into a from public.wl_preautorizaciones p where p.tenant_id=t and p.codigo_hash=encode(sha256(convert_to(token,'UTF8')),'hex')
 and exists(select 1 from public.saas_tenants st where st.id=t and st.activo);
 if not found or a.revocada or a.vence_acceso<=now() then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
 if op='submit' then
   perform pg_advisory_xact_lock(hashtextextended(t::text||':'||a.dni,0));
   select * into a from public.wl_preautorizaciones p where p.id=a.id and p.tenant_id=t and p.codigo_hash=encode(sha256(convert_to(token,'UTF8')),'hex') for update;
   if not found or a.revocada or a.vence_acceso<=now() then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('curso',x.curso,'categoria',x.categoria,'vigencia_meses',x.vigencia_meses,'estado',coalesce(s0.estado,'PENDIENTE')) order by x.created_at,x.id),'[]') into cursos
 from public.wl_preautorizaciones_cursos x left join public.renmcycf_solicitudes s0 on s0.id=x.solicitud_id and s0.tenant_id=t
 where x.autorizacion_id=a.id and x.tenant_id=t and x.solicitud_id is not null;
 select count(*) into n from public.wl_preautorizaciones_cursos x where x.autorizacion_id=a.id and x.tenant_id=t and x.solicitud_id is null;
 if op='inspect' then
   return jsonb_build_object('dni',a.dni,'vence_acceso',a.vence_acceso,'upload_scope',case when n>0 then a.upload_scope else null end,'enviadas',cursos,
    'cursos',(select coalesce(jsonb_agg(jsonb_build_object('curso',x.curso,'categoria',x.categoria,'vigencia_meses',x.vigencia_meses) order by x.created_at,x.id),'[]') from public.wl_preautorizaciones_cursos x where x.autorizacion_id=a.id and x.tenant_id=t and x.solicitud_id is null));
 end if;
 if n=0 then raise exception 'Este acceso ya fue utilizado'; end if;
 foreach k in array array['nombres','apellidos','email','telefono','provincia_laboral','grupo_sanguineo','como_nos_conocio'] loop
   if nullif(btrim(payload->>k),'') is null then raise exception 'Completá todos los campos requeridos'; end if;
 end loop;
 if length(payload->>'nombres')>255 or length(payload->>'apellidos')>255 or length(payload->>'email')>255 or length(payload->>'telefono')>50 or length(payload->>'provincia_laboral')>100 or (payload->>'email') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Datos personales inválidos'; end if;
 if payload->>'como_nos_conocio' not in ('CONVENIO','REDES SOCIALES','PROFESIONAL CONOCIDO','BUSQUEDA WEB','EVENTO O CAPACITACION','OTRO') or (payload->>'como_nos_conocio'='CONVENIO' and nullif(btrim(payload->>'entidad_referente'),'') is null) then raise exception 'Completá el origen de la inscripción'; end if;
 if payload->'terminos_aceptados' is distinct from 'true'::jsonb then raise exception 'Aceptación requerida'; end if;
 if jsonb_typeof(payload->'diplomas') is distinct from 'array' then raise exception 'Diplomas requeridos'; end if;
 if jsonb_array_length(payload->'diplomas') not between 1 and 30 then raise exception 'Adjuntá entre 1 y 30 títulos'; end if;
 prefix:=t::text||'/'||a.upload_scope::text||'/';
 paths:=jsonb_build_array(payload->>'foto',payload->>'frente',payload->>'dorso')||(payload->'diplomas');
 for v in select value from jsonb_array_elements_text(paths) loop
   if v is null or left(v,length(prefix))<>prefix or not exists(select 1 from storage.objects o where o.bucket_id='wl-preaut-docs' and o.name=v) then raise exception 'Documentación no válida o incompleta'; end if;
 end loop;
 if split_part(payload->>'foto','/',3) !~ '^foto-' or split_part(payload->>'frente','/',3) !~ '^frente-' or split_part(payload->>'dorso','/',3) !~ '^dorso-' or exists(select 1 from jsonb_array_elements_text(payload->'diplomas') d where split_part(d,'/',3) !~ '^diploma-') then raise exception 'Tipo de documento inválido'; end if;
 if payload->>'foto' ~ '\.pdf$' then raise exception 'La foto debe ser una imagen'; end if;
 select jsonb_agg('wl-preaut-docs/'||d) into docs from jsonb_array_elements_text(payload->'diplomas') d;
 for c in select * from public.wl_preautorizaciones_cursos x where x.autorizacion_id=a.id and x.tenant_id=t and x.solicitud_id is null order by x.id for update loop
   if exists(select 1 from public.renmcycf_padron p where p.tenant_id=t and regexp_replace(p.dni,'[^0-9]','','g')=a.dni and wl_preautorizaciones_private.norm(p.profesion)=wl_preautorizaciones_private.norm(c.curso))
   or exists(select 1 from public.renmcycf_solicitudes p where p.tenant_id=t and regexp_replace(p.dni,'[^0-9]','','g')=a.dni and p.deleted_at is null and lower(coalesce(p.estado,'')) not in ('rechazado','rechazada','cancelado','cancelada') and wl_preautorizaciones_private.norm(p.profesion)=wl_preautorizaciones_private.norm(c.curso)) then raise exception 'Ya existe una solicitud o matrícula para uno de los cursos'; end if;
   insert into public.renmcycf_solicitudes(tenant_id,dni,nombres,apellidos,email,telefono,provincia_laboral,grupo_sanguineo,como_nos_conocio,entidad_referente,profesion,categoria,especialidades,figurar_directorio,foto_perfil_url,dni_frente_url,dni_dorso_url,diploma_url,diplomas_urls,estado,tipo_tramite,terminos_aceptados,fecha_aceptacion_terminos,carnets_solicitados,wl_preaut_curso_id,wl_vigencia_meses)
   values(t,a.dni,upper(btrim(payload->>'nombres')),upper(btrim(payload->>'apellidos')),lower(btrim(payload->>'email')),btrim(payload->>'telefono'),upper(btrim(payload->>'provincia_laboral')),payload->>'grupo_sanguineo',payload->>'como_nos_conocio',case when payload->>'como_nos_conocio'='CONVENIO' then payload->>'entidad_referente' end,c.curso,c.categoria,'[]',coalesce((payload->>'figurar_directorio')::boolean,false),'wl-preaut-docs/'||(payload->>'foto'),'wl-preaut-docs/'||(payload->>'frente'),'wl-preaut-docs/'||(payload->>'dorso'),docs->>0,docs,'PENDIENTE','PREAUTORIZADA',true,now(),1,c.id,c.vigencia_meses) returning id into s;
   update public.wl_preautorizaciones_cursos set solicitud_id=s where id=c.id and tenant_id=t;
   ids:=ids||jsonb_build_array(s);
 end loop;
 return jsonb_build_object('cantidad',jsonb_array_length(ids),'estado','PENDIENTE');
end $$;
revoke all on function wl_preautorizaciones_private.public_apply(uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.public_apply(uuid,text,text,jsonb) to anon,authenticated;
create function public.wl_preautorizaciones_inscripcion(p_tenant uuid,p_codigo text,p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$
 select wl_preautorizaciones_private.public_apply(p_tenant,p_codigo,p_op,p_payload);
$$;
revoke all on function public.wl_preautorizaciones_inscripcion(uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.wl_preautorizaciones_inscripcion(uuid,text,text,jsonb) to anon,authenticated;

create function wl_preautorizaciones_private.approve(t uuid, sid uuid, mat text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s public.renmcycf_solicitudes%rowtype; c public.wl_preautorizaciones_cursos%rowtype; pid uuid; vence timestamptz;
begin
 if not wl_preautorizaciones_private.staff(t,'mod-auditoria') then raise exception 'Acceso denegado' using errcode='42501'; end if;
 if mat is null or btrim(mat)='' or length(mat)>100 then raise exception 'Número de matrícula inválido'; end if;
 select * into s from public.renmcycf_solicitudes where id=sid and tenant_id=t and wl_preaut_curso_id is not null for update;
 if not found or s.estado<>'EN AUDITORIA' or s.deleted_at is not null then raise exception 'Expediente no disponible para aprobar'; end if;
 select * into c from public.wl_preautorizaciones_cursos where id=s.wl_preaut_curso_id and tenant_id=t and solicitud_id=sid;
 if not found then raise exception 'Vínculo de autorización inválido'; end if;
 perform pg_advisory_xact_lock(hashtextextended(t::text||':'||c.dni,0));
 if exists(select 1 from public.renmcycf_padron p where p.tenant_id=t and regexp_replace(p.dni,'[^0-9]','','g')=c.dni and wl_preautorizaciones_private.norm(p.profesion)=wl_preautorizaciones_private.norm(c.curso)) then raise exception 'Curso ya matriculado'; end if;
 vence:=now()+make_interval(months=>c.vigencia_meses);
 insert into public.renmcycf_padron(tenant_id,solicitud_id,wl_preaut_curso_id,matricula_oficial,fecha_alta,fecha_vencimiento,nombres,apellidos,dni,grupo_sanguineo,profesion,categoria,foto_perfil_url,dni_frente_url,dni_dorso_url,diploma_url,diplomas_urls,estado_legal,email,telefono,provincia_laboral,especialidades,figurar_directorio,terminos_aceptados,fecha_aceptacion_terminos)
 values(t,s.id,c.id,btrim(mat),now(),vence,s.nombres,s.apellidos,c.dni,s.grupo_sanguineo,c.curso,c.categoria,s.foto_perfil_url,s.dni_frente_url,s.dni_dorso_url,s.diploma_url,s.diplomas_urls,'ACTIVO',s.email,s.telefono,s.provincia_laboral,s.especialidades,s.figurar_directorio,s.terminos_aceptados,s.fecha_aceptacion_terminos) returning id into pid;
 update public.renmcycf_solicitudes set estado='APROBADO' where id=sid and tenant_id=t;
 return jsonb_build_object('id',pid,'matricula',mat,'vence',vence);
end $$;
revoke all on function wl_preautorizaciones_private.approve(uuid,uuid,text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.approve(uuid,uuid,text) to authenticated;
create function public.wl_preautorizaciones_aprobar(p_tenant uuid,p_solicitud uuid,p_matricula text) returns jsonb language sql security invoker set search_path='' as $$
 select wl_preautorizaciones_private.approve(p_tenant,p_solicitud,p_matricula);
$$;
revoke all on function public.wl_preautorizaciones_aprobar(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.wl_preautorizaciones_aprobar(uuid,uuid,text) to authenticated;
