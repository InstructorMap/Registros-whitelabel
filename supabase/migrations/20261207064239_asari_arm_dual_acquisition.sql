create table asari_arm.audience_channels(
 project_key text not null references asari_arm.projects(key),channel_key text not null,channel_name text not null,source_url text not null check(source_url ~ '^https://'),evidence text not null check(char_length(evidence) between 5 and 500),segments text[] not null check(cardinality(segments)>0 and segments <@ array['A1','A2','A3','A4']::text[]),reviewed_at timestamptz not null default now(),
 primary key(project_key,channel_key)
);
alter table asari_arm.audience_channels enable row level security;
revoke all on asari_arm.audience_channels from public,anon,authenticated;
insert into asari_arm.audience_channels(project_key,channel_key,channel_name,source_url,evidence,segments) values
('remaep','sampre','Sociedad Argentina de Medicina Prehospitalaria','https://www.sampre.com.ar/socios','Comunidad profesional de medicina prehospitalaria; su sección de socios describe perfiles de emergencias y actividades académicas. No se verificó permiso de difusión.',array['A1','A2','A4']),
('remaep','ifs-jornadas','Instituto de Formación en Salud','https://www.ifs.org.ar/jornadas/','Jornadas de emergencia y trauma de noviembre de 2026 ya realizadas. Canal institucional para explorar futuras actividades; no es un evento próximo.',array['A1','A2','A3','A4']),
('remaep','samue-formacion','Sociedad Argentina de Medicina de Urgencias y Emergencias','https://samue.org.ar/capacitaciones/paramedico-online/','Oferta de formación prehospitalaria publicada. Posible colaboración de difusión a estudiantes y egresados, sujeta a autorización.',array['A2','A3']),
('remaep','badra-formacion','Institución Badra','https://institucionbadra.org/ar/capacitaciones/paramedico-online/','Programa de formación paramédica publicado. Posible difusión institucional voluntaria a alumnos y egresados, sin acceso a sus listados.',array['A2','A3']),
('remaep','remaep-web','Portal REMAEP','https://remaep.com/','Canal propio de inscripción y consulta de categorías. Las estadísticas de navegación requieren consentimiento independiente; no equivalen a permiso de contacto.',array['A1','A2','A3','A4']);
create function asari_arm.individual_demand(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare tid uuid; p timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires'; a jsonb; s jsonb; channels jsonb; cats jsonb;
begin
 if p_project is distinct from 'remaep' then return jsonb_build_object('state','blocked');end if;
 select t.id into tid from asari_arm.projects pr join public.saas_tenants t on t.id=pr.tenant_id and t.activo where pr.key=p_project and pr.connector_state='verified';
 if tid is null then return jsonb_build_object('state','blocked');end if;
 select jsonb_build_object('sessions',count(*),'visitors',count(distinct visitor_id)) into s from public.wl_analytics_sessions where tenant_id=tid and started_at>=p;
 s:=s||jsonb_build_object('enrollment_sessions',(select count(distinct e.session_id) from public.wl_analytics_events e where e.tenant_id=tid and e.occurred_at>=p and e.section='inscripcion' and e.event_type='section_view'),'category_sessions',(select count(distinct e.session_id) from public.wl_analytics_events e where e.tenant_id=tid and e.occurred_at>=p and e.section='categorias' and e.event_type='section_view'));
 select jsonb_build_object('applications',count(*),'pending',count(*) filter(where estado='PENDIENTE'),'approved',count(*) filter(where estado='APROBADO'),'other_status',count(*) filter(where estado is null or estado not in ('PENDIENTE','APROBADO')),'preauthorized',count(*) filter(where tipo_tramite='PREAUTORIZADA')) into a from public.renmcycf_solicitudes where tenant_id=tid and deleted_at is null and created_at>=p;
 select jsonb_agg(to_jsonb(x) order by x.category) into cats from (select k.category,count(s.id) applications,count(s.id) filter(where s.estado='PENDIENTE') pending,count(s.id) filter(where s.estado='APROBADO') approved from (values ('A1'),('A2'),('A3'),('A4'),('other')) k(category) left join public.renmcycf_solicitudes s on s.tenant_id=tid and s.deleted_at is null and s.created_at>=p and (case when s.categoria in ('A1','A2','A3','A4') then s.categoria else 'other' end)=k.category group by k.category) x;
 select coalesce(jsonb_agg(jsonb_build_object('name',c.channel_name,'url',c.source_url,'evidence',c.evidence,'segments',c.segments,'reviewed_at',c.reviewed_at,'permission',case when c.channel_key='remaep-web' then 'own_channel' else 'unverified' end) order by c.channel_key),'[]') into channels from asari_arm.audience_channels c where c.project_key=p_project;
 return jsonb_build_object('state','ready','period_start',p,'as_of',now(),'analytics',s,'applications',a,'categories',cats,'channels',channels,'marketing_consent_count',null,'paid_count',null,'scope','REMAEP, cohorte mensual Argentina. Navegación consentida y solicitudes no vinculadas entre sí. Aprobado no equivale a cobro ni matrícula emitida.');
end $$;
revoke all on function asari_arm.individual_demand(text) from public,anon,authenticated;
create function asari_arm.individual_operator(p_project text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 return asari_arm.individual_demand(p_project);
end $$;
revoke all on function asari_arm.individual_operator(text) from public,anon;
grant execute on function asari_arm.individual_operator(text) to authenticated;
create function public.asari_arm_individual(p_project text default 'remaep') returns jsonb language sql security invoker set search_path='' as $$select asari_arm.individual_operator(p_project);$$;
revoke all on function public.asari_arm_individual(text) from public,anon;
grant execute on function public.asari_arm_individual(text) to authenticated;
-- Reviewed institutional sources, not automatically obtained or permission to contact.
do $$ declare x record; sid uuid; cid uuid;begin
for x in select * from (values
('geccordoba.com.ar','GEC Córdoba','https://www.geccordoba.com.ar/formacion.html','Publica formación en salud prehospitalaria, emergencias, rescate y certificación institucional. No se comprobó tecnología de emisión.','unknown',null),
('institucionbadra.org','Institución Badra','https://institucionbadra.org/ar/capacitaciones/paramedico-online/','Publica formación paramédica con certificación; su sitio anuncia descarga de certificados digitales en otras actividades.','digital_confirmed','https://institucionbadra.org/talleres/primeros-auxilios/'),
('cemic.edu.ar','Instituto Universitario CEMIC','https://www.cemic.edu.ar/iuccursos_detalle.php?id=165','Publica formación en socorrismo urbano, RCP, DEA y atención inicial de emergencias con certificado institucional. Modalidad tecnológica no confirmada.','unknown',null)
) z(domain,institution,url,note,technology,tech_url) loop
sid:=null;cid:=null;
if exists(select 1 from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where s.domain=x.domain and i.status='do_not_contact') then continue;end if;
insert into asari_arm.atlas_sources(project_key,domain,institution,source_url,evidence) values('remaep',x.domain,x.institution,x.url,x.note) on conflict(project_key,domain) do nothing returning id into sid;
if sid is null then continue;end if;
insert into asari_arm.atlas_candidates(project_key,source_id) values('remaep',sid) returning id into cid;
insert into asari_arm.orion_evidence(project_key,candidate_id,sector_fit,issues_certificates,certificate_technology,source_url,evidence_note,technology_url) values('remaep',cid,'confirmed','confirmed',x.technology,x.url,x.note,x.tech_url);
insert into asari_arm.audit(project_key,agent_key,event,details) values('remaep','atlas','policy_changed',jsonb_build_object('action','manual_public_source_research','source_id',sid));
end loop;
perform asari_arm.orion_evaluate('remaep');
end $$;
-- Add an explicit community search mode without increasing the existing quota.
alter table asari_arm.brave_usage drop constraint brave_usage_topic_check;
alter table asari_arm.brave_usage add constraint brave_usage_topic_check check(topic in ('paramedicos','socorrismo','salud','rescate','multiple','comunidades'));
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.brave_operator(text,jsonb)'::regprocedure) into src;
if strpos(src,'topic not in (''paramedicos'',''socorrismo'',''salud'',''rescate'',''multiple'')')=0 then raise exception 'Unexpected topic validation';end if;
execute replace(src,'topic not in (''paramedicos'',''socorrismo'',''salud'',''rescate'',''multiple'')','topic not in (''paramedicos'',''socorrismo'',''salud'',''rescate'',''multiple'',''comunidades'')');
end $$;
