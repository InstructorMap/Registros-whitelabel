
create table public.wl_preautorizaciones_sesiones(
 id uuid primary key default gen_random_uuid(),
 tenant_id uuid not null references public.saas_tenants(id),
 autorizacion_id uuid not null references public.wl_preautorizaciones(id),
 codigo_hash text not null check(codigo_hash ~ '^[a-f0-9]{64}$'),
 generacion_hash text not null check(generacion_hash ~ '^[a-f0-9]{64}$'),
 upload_scope uuid not null default gen_random_uuid(),
 cantidad integer not null check(cantidad>0),
 vence timestamptz not null,
 usada_at timestamptz,
 unique(tenant_id,codigo_hash)
);
alter table public.wl_preautorizaciones_sesiones enable row level security;
revoke all on public.wl_preautorizaciones_sesiones from public,anon,authenticated;
create index wl_preaut_sesiones_scope_idx on public.wl_preautorizaciones_sesiones(tenant_id,upload_scope);
create index wl_preaut_sesiones_vence_idx on public.wl_preautorizaciones_sesiones(vence);
alter table public.wl_preautorizaciones_seguimiento add column solicitud_ids uuid[];
create table wl_preautorizaciones_private.limites_acceso(
 tenant_id uuid not null,
 ventana timestamptz not null,
 clave text not null,
 intentos integer not null default 1,
 primary key(tenant_id,ventana,clave)
);
alter table wl_preautorizaciones_private.limites_acceso enable row level security;
revoke all on wl_preautorizaciones_private.limites_acceso from public,anon,authenticated;

create function wl_preautorizaciones_private.gate(t uuid,d text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.wl_preautorizaciones%rowtype; n integer; count_network integer; count_total integer;
 token text; ventana timestamptz:=date_trunc('minute',now()); h jsonb; net text;
begin
 if d is null or d !~ '^[0-9]{6,9}$' or not exists(select 1 from public.saas_tenants x where x.id=t and x.activo) then return jsonb_build_object('estado','invalido'); end if;
 h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 net:=left(coalesce(nullif(h->>'x-real-ip',''),nullif(split_part(h->>'x-forwarded-for',',',1),''),'desconocido'),128);
 insert into wl_preautorizaciones_private.limites_acceso(tenant_id,ventana,clave) values(t,ventana,'total')
 on conflict(tenant_id,ventana,clave) do update set intentos=limites_acceso.intentos+1 returning intentos into count_total;
 if count_total>250 then return jsonb_build_object('estado','limite'); end if;
 insert into wl_preautorizaciones_private.limites_acceso(tenant_id,ventana,clave) values(t,ventana,encode(sha256(convert_to(net,'UTF8')),'hex'))
 on conflict(tenant_id,ventana,clave) do update set intentos=limites_acceso.intentos+1 returning intentos into count_network;
 if count_network>15 then return jsonb_build_object('estado','limite'); end if;
 if count_total=1 then delete from wl_preautorizaciones_private.limites_acceso where ventana<now()-interval '1 day'; end if;
 select * into a from public.wl_preautorizaciones p where p.tenant_id=t and p.dni=d and not p.revocada and p.vence_acceso>now();
 if not found then return jsonb_build_object('estado','sin_autorizacion'); end if;
 select count(*) into n from public.wl_preautorizaciones_cursos c where c.autorizacion_id=a.id and c.tenant_id=t and c.solicitud_id is null;
 if n=0 then return jsonb_build_object('estado','sin_autorizacion'); end if;
 token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.wl_preautorizaciones_sesiones(tenant_id,autorizacion_id,codigo_hash,generacion_hash,cantidad,vence)
 values(t,a.id,encode(sha256(convert_to(token,'UTF8')),'hex'),a.codigo_hash,n,least(a.vence_acceso,now()+interval '2 hours'));
 return jsonb_build_object('estado','autorizado','sesion',token);
end $$;
revoke all on function wl_preautorizaciones_private.gate(uuid,text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.gate(uuid,text) to anon,authenticated;
create function public.wl_preautorizaciones_acceso(p_tenant uuid,p_dni text) returns jsonb language sql security invoker set search_path='' as $$
 select wl_preautorizaciones_private.gate(p_tenant,p_dni);
$$;
revoke all on function public.wl_preautorizaciones_acceso(uuid,text) from public,anon,authenticated;
grant execute on function public.wl_preautorizaciones_acceso(uuid,text) to anon,authenticated;

CREATE OR REPLACE FUNCTION wl_preautorizaciones_private.general_apply(t uuid, token text, op text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.wl_preautorizaciones%rowtype; c public.wl_preautorizaciones_cursos%rowtype;
 sess public.wl_preautorizaciones_sesiones%rowtype; s uuid; ids jsonb:='[]'; cursos jsonb; paths jsonb; v text; prefix text; n integer; k text; docs jsonb;
begin
 if op not in ('inspect','submit') or token is null or token !~ '^[a-f0-9]{64}$' then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
 select * into sess from public.wl_preautorizaciones_sesiones q where q.tenant_id=t and q.codigo_hash=encode(sha256(convert_to(token,'UTF8')),'hex') and q.vence>now() and q.usada_at is null;
 if not found then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
 select * into a from public.wl_preautorizaciones p where p.id=sess.autorizacion_id and p.tenant_id=t and p.codigo_hash=sess.generacion_hash and not p.revocada and p.vence_acceso>now() and exists(select 1 from public.saas_tenants st where st.id=t and st.activo);
 if not found then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
 if op='submit' then
   perform pg_advisory_xact_lock(hashtextextended(t::text||':'||a.dni,0));
   select * into a from public.wl_preautorizaciones p where p.id=sess.autorizacion_id and p.tenant_id=t and p.codigo_hash=sess.generacion_hash and not p.revocada and p.vence_acceso>now() for update;
   if not found then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
   select * into sess from public.wl_preautorizaciones_sesiones q where q.id=sess.id and q.vence>now() and q.usada_at is null for update;
   if not found then raise exception 'Acceso inválido o vencido' using errcode='42501'; end if;
   if (payload->>'cantidad_confirmada')::integer is distinct from sess.cantidad then raise exception 'La autorización cambió. Volvé a consultar tu DNI.'; end if;
 end if;
 select count(*) into n from public.wl_preautorizaciones_cursos x where x.autorizacion_id=a.id and x.tenant_id=t and x.solicitud_id is null;
 if n<>sess.cantidad then raise exception 'La autorización cambió. Volvé a consultar tu DNI.'; end if;
 if op='inspect' then
   return jsonb_build_object('dni',a.dni,'cantidad',n,'upload_scope',case when n>0 then sess.upload_scope else null end,'cursos','[]'::jsonb);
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
 prefix:=t::text||'/'||sess.upload_scope::text||'/';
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
 update public.wl_preautorizaciones_sesiones set usada_at=now() where id=sess.id;
 return jsonb_build_object('cantidad',jsonb_array_length(ids),'estado','PENDIENTE','solicitudes',ids,'autorizacion_id',a.id);
end $function$
;
revoke all on function wl_preautorizaciones_private.general_apply(uuid,text,text,jsonb) from public,anon,authenticated;
create function wl_preautorizaciones_private.general_receipt(t uuid,token text,op text,payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; tracking text; ids uuid[];
begin
 result:=wl_preautorizaciones_private.general_apply(t,token,op,payload);
 if op='submit' then
   select array_agg(value::uuid) into ids from jsonb_array_elements_text(result->'solicitudes');
   tracking:=encode(extensions.gen_random_bytes(32),'hex');
   insert into public.wl_preautorizaciones_seguimiento(tenant_id,autorizacion_id,codigo_hash,solicitud_ids)
   values(t,(result->>'autorizacion_id')::uuid,encode(sha256(convert_to(tracking,'UTF8')),'hex'),ids);
   result:=(result-'solicitudes'-'autorizacion_id')||jsonb_build_object('seguimiento',tracking);
 end if;
 return result;
end $$;
revoke all on function wl_preautorizaciones_private.general_receipt(uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.general_receipt(uuid,text,text,jsonb) to anon,authenticated;
create function public.wl_preautorizaciones_formulario(p_tenant uuid,p_codigo text,p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$
 select wl_preautorizaciones_private.general_receipt(p_tenant,p_codigo,p_op,p_payload);
$$;
revoke all on function public.wl_preautorizaciones_formulario(uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.wl_preautorizaciones_formulario(uuid,text,text,jsonb) to anon,authenticated;

create function wl_preautorizaciones_private.general_upload(path text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.wl_preautorizaciones_sesiones s join public.wl_preautorizaciones p on p.id=s.autorizacion_id and p.tenant_id=s.tenant_id join public.saas_tenants t on t.id=p.tenant_id
 where t.activo and not p.revocada and p.vence_acceso>now() and p.codigo_hash=s.generacion_hash and s.vence>now() and s.usada_at is null
 and split_part(path,'/',1)=s.tenant_id::text and split_part(path,'/',2)=s.upload_scope::text
 and split_part(path,'/',3) ~ '^(foto|frente|dorso|diploma-[0-9]{1,2})-[a-f0-9-]{36}\.(jpg|jpeg|png|webp|gif|heic|heif|pdf)$' and split_part(path,'/',4)=''
 and exists(select 1 from public.wl_preautorizaciones_cursos c where c.autorizacion_id=p.id and c.tenant_id=p.tenant_id and c.solicitud_id is null));
$$;
revoke all on function wl_preautorizaciones_private.general_upload(text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.general_upload(text) to anon,authenticated;
create policy wl_preaut_general_upload on storage.objects for insert to anon,authenticated with check(bucket_id='wl-preaut-docs' and wl_preautorizaciones_private.general_upload(name));

CREATE OR REPLACE FUNCTION wl_preautorizaciones_private.track(t uuid, token text, op text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   and exists(select 1 from public.wl_preautorizaciones_cursos c where c.autorizacion_id=a.autorizacion_id and c.tenant_id=t and c.solicitud_id=s.id and (a.solicitud_ids is null or s.id=any(a.solicitud_ids)));
   if not found then raise exception 'Expediente no disponible para corregir'; end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'curso',case when a.solicitud_ids is null or s.estado='APROBADO' then c.curso else 'Matrícula preautorizada' end,'categoria',case when a.solicitud_ids is null or s.estado='APROBADO' then c.categoria else null end,'vigencia_meses',case when a.solicitud_ids is null or s.estado='APROBADO' then c.vigencia_meses else null end,'estado',s.estado,'observaciones',s.observaciones) order by c.created_at,c.id),'[]')
 into rows from public.wl_preautorizaciones_cursos c join public.renmcycf_solicitudes s on s.id=c.solicitud_id and s.tenant_id=t
 where c.autorizacion_id=a.autorizacion_id and c.tenant_id=t and s.deleted_at is null and (a.solicitud_ids is null or s.id=any(a.solicitud_ids));
 return jsonb_build_object('cursos',rows,'upload_scope',a.upload_scope,'vence',a.vence);
end $function$
;
CREATE OR REPLACE FUNCTION wl_preautorizaciones_private.correction_allowed(path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.wl_preautorizaciones_seguimiento q join public.wl_preautorizaciones_cursos c on c.autorizacion_id=q.autorizacion_id and c.tenant_id=q.tenant_id
 join public.renmcycf_solicitudes s on s.id=c.solicitud_id and s.tenant_id=q.tenant_id
 where (q.solicitud_ids is null or s.id=any(q.solicitud_ids)) and q.vence>now() and s.estado='OBSERVADO' and s.deleted_at is null
 and split_part(path,'/',1)=q.tenant_id::text and split_part(path,'/',2)=q.upload_scope::text
 and split_part(path,'/',3) ~ ('^correccion-'||s.id::text||'-[a-f0-9-]{36}\.(jpg|jpeg|png|webp|gif|heic|heif|pdf)$') and split_part(path,'/',4)='');
$function$
;
CREATE OR REPLACE FUNCTION public.wl_preautorizaciones_legajo(p_tenant uuid, p_codigo text)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select coalesce(jsonb_agg(to_jsonb(p) order by p.fecha_alta desc,p.id),'[]'::jsonb)
 from public.wl_preautorizaciones_seguimiento q
 join public.wl_preautorizaciones_cursos c on c.autorizacion_id=q.autorizacion_id and c.tenant_id=q.tenant_id
 join public.renmcycf_solicitudes s on s.id=c.solicitud_id and s.tenant_id=q.tenant_id and s.estado='APROBADO'
 join public.renmcycf_padron p on p.solicitud_id=s.id and p.wl_preaut_curso_id=c.id and p.tenant_id=q.tenant_id
 join public.saas_tenants t on t.id=q.tenant_id and t.activo
 where q.tenant_id=p_tenant and p_codigo ~ '^[a-f0-9]{64}$'
 and q.codigo_hash=encode(sha256(convert_to(p_codigo,'UTF8')),'hex') and q.vence>now()
 and s.deleted_at is null and p.deleted_at is null and (q.solicitud_ids is null or s.id=any(q.solicitud_ids));
$function$
;
