alter table asari_arm.atlas_candidates add constraint atlas_candidates_project_id_unique unique(project_key,id);
create table asari_arm.orion_evidence (
 project_key text not null, candidate_id uuid not null,
 sector_fit text not null check(sector_fit in ('confirmed','unknown','not_fit')),
 issues_certificates text not null check(issues_certificates in ('confirmed','unknown','no')),
 certificate_technology text not null check(certificate_technology in ('unknown','manual_confirmed','digital_confirmed')),
 source_url text not null check(char_length(source_url)<=600 and source_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and source_url !~ '[[:space:]]'),
 evidence_note text not null check(char_length(evidence_note) between 5 and 500),
 technology_url text check(technology_url is null or (char_length(technology_url)<=600 and technology_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and technology_url !~ '[[:space:]]')),
 reviewed_at timestamptz not null default now(), reviewed_by uuid,
 primary key(project_key,candidate_id), foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id),
 check(certificate_technology='unknown' or technology_url is not null)
);
create table asari_arm.orion_assessments(
 project_key text not null,candidate_id uuid not null,score integer not null check(score between 0 and 100),
 recommendation text not null check(recommendation in ('verify_evidence','verify_need','priority_review','complementary_review','not_fit')),
 evidence_version timestamptz, assessed_at timestamptz not null default now(),
 primary key(project_key,candidate_id), foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id)
);
alter table asari_arm.orion_evidence enable row level security;
alter table asari_arm.orion_assessments enable row level security;
revoke all on asari_arm.orion_evidence,asari_arm.orion_assessments from public,anon,authenticated;
grant select on asari_arm.orion_evidence,asari_arm.orion_assessments to service_role;
insert into asari_arm.orion_evidence(project_key,candidate_id,sector_fit,issues_certificates,certificate_technology,source_url,evidence_note)
select c.project_key,c.id,'confirmed','confirmed','unknown',v.url,v.note
from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id
join (values
('socorrismoargentina.org','https://socorrismoargentina.org/on-line-emergentologia-primaria/','Curso de emergentología con diploma anunciado. La modalidad digital o manual del certificado no se confirmó.'),
('institutotezza.edu.ar','https://institutotezza.edu.ar/cursos/','Cursos de manejo de emergencias y certificados de asistencia anunciados. No se verificó el sistema de emisión.'),
('ifs.org.ar','https://ifs.org.ar/diplo-emergencias-medicas.php','Diplomatura de emergencias y atención prehospitalaria con certificado anunciado. No se verificó el sistema de emisión.'),
('institutosanlorenzo.com.ar','https://institutosanlorenzo.com.ar/paramedico2/','Formación de paramédicos con confección de certificado anunciada. No se verificó la modalidad de emisión.'),
('inemer.com.ar','https://inemer.com.ar/catalogo','Catálogo de cursos de emergencias con certificación anunciada; campus virtual visible. No se verificó el sistema de certificados.')
) v(domain,url,note) on v.domain=s.domain where c.project_key='remaep';
create function asari_arm.orion_evaluate(p_project text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare n int; result jsonb;
begin
 if not exists(select 1 from asari_arm.projects where key=p_project and connector_state='verified' and connector_kind='local_tenant') then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 insert into asari_arm.orion_assessments(project_key,candidate_id,score,recommendation,evidence_version)
 select c.project_key,c.id,
 case when e.sector_fit='not_fit' then 0 else (case when e.sector_fit='confirmed' then 50 else 0 end)+(case when e.issues_certificates='confirmed' then 20 else 0 end)+(case when e.sector_fit='confirmed' and e.issues_certificates='confirmed' and e.certificate_technology='manual_confirmed' then 30 else 0 end) end,
 case when e.sector_fit='not_fit' then 'not_fit' when e.sector_fit is distinct from 'confirmed' or e.issues_certificates is distinct from 'confirmed' then 'verify_evidence' when e.certificate_technology='manual_confirmed' then 'priority_review' when e.certificate_technology='digital_confirmed' then 'complementary_review' else 'verify_need' end,
 e.reviewed_at
 from asari_arm.atlas_candidates c left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id
 where c.project_key=p_project and c.state<>'dismissed'
 and not exists(select 1 from asari_arm.orion_assessments a where a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version is not distinct from e.reviewed_at)
 order by c.created_at,c.id limit 100
 on conflict(project_key,candidate_id) do update set score=excluded.score,recommendation=excluded.recommendation,evidence_version=excluded.evidence_version,assessed_at=now();
 get diagnostics n=row_count;
 select coalesce(jsonb_object_agg(recommendation,total),'{}'::jsonb) into result from (select a.recommendation,count(*) total from asari_arm.orion_assessments a join asari_arm.atlas_candidates c on c.project_key=a.project_key and c.id=a.candidate_id where a.project_key=p_project and c.state<>'dismissed' group by a.recommendation) x;
 return jsonb_build_object('state','completed','mode','evidence_rules','evaluated',n,'summary',result,'contact_sent',false);
end $$;
revoke all on function asari_arm.orion_evaluate(text) from public,anon,authenticated;
create function asari_arm.orion_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_fit text; v_cert text; v_tech text; v_url text; v_note text; v_tech_url text; rows jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501'; end if;
 if not exists(select 1 from asari_arm.projects where key=p_project and connector_state='verified' and connector_kind='local_tenant') then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.score desc nulls last,x.institution),'[]'::jsonb) into rows from (select c.id,s.institution,e.sector_fit,e.issues_certificates,e.certificate_technology,e.source_url,e.evidence_note,e.technology_url,e.reviewed_at,a.score,a.recommendation,a.assessed_at from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id left join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version is not distinct from e.reviewed_at where c.project_key=p_project and c.state<>'dismissed' order by a.score desc nulls last,s.institution limit 100) x;
 return jsonb_build_object('items',rows);
 elsif p_op='evaluate' then return asari_arm.orion_evaluate(p_project);
 elsif p_op='review' then
 v_id:=(p_payload->>'candidate_id')::uuid;v_fit:=p_payload->>'sector_fit';v_cert:=p_payload->>'issues_certificates';v_tech:=p_payload->>'certificate_technology';v_url:=trim(p_payload->>'source_url');v_note:=trim(p_payload->>'evidence_note');v_tech_url:=nullif(trim(p_payload->>'technology_url'),'');
 if p_payload->>'reviewed' is distinct from 'true' or not exists(select 1 from asari_arm.atlas_candidates where project_key=p_project and id=v_id and state<>'dismissed') then raise exception 'Revisión inválida' using errcode='22023';end if;
 insert into asari_arm.orion_evidence(project_key,candidate_id,sector_fit,issues_certificates,certificate_technology,source_url,evidence_note,technology_url,reviewed_by) values(p_project,v_id,v_fit,v_cert,v_tech,v_url,v_note,v_tech_url,auth.uid()) on conflict(project_key,candidate_id) do update set sector_fit=excluded.sector_fit,issues_certificates=excluded.issues_certificates,certificate_technology=excluded.certificate_technology,source_url=excluded.source_url,evidence_note=excluded.evidence_note,technology_url=excluded.technology_url,reviewed_by=excluded.reviewed_by,reviewed_at=clock_timestamp();
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'orion','policy_changed',auth.uid(),jsonb_build_object('action','evidence_reviewed','candidate_id',v_id));
 return asari_arm.orion_evaluate(p_project);
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.orion_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.orion_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_orion(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.orion_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_orion(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_orion(text,text,jsonb) to authenticated;
do $$ declare src text; begin
 select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
 if strpos(src,'(x.agent_key=''atlas'' and x.task_kind=''research_plan'')')=0 or strpos(src,'else plan:=asari_arm.coordinate_plan(j.project_key);')=0 then raise exception 'Unexpected worker';end if;
 src:=replace(src,'(x.agent_key=''atlas'' and x.task_kind=''research_plan'')','(x.agent_key=''atlas'' and x.task_kind=''research_plan'') or (x.agent_key=''orion'' and x.task_kind=''qualification_rules'')');
 src:=replace(src,'else plan:=asari_arm.coordinate_plan(j.project_key);','elsif j.agent_key=''orion'' then plan:=asari_arm.orion_evaluate(j.project_key); else plan:=asari_arm.coordinate_plan(j.project_key);');
 execute src;
end $$;
update asari_arm.agents set handler_ready=true where key='orion';
select asari_arm.orion_evaluate('remaep');
