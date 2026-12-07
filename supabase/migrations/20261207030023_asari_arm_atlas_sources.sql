create table asari_arm.atlas_sources(
 id uuid primary key default gen_random_uuid(), project_key text not null references asari_arm.projects(key),
 domain text not null check(domain ~ '^[a-z0-9][a-z0-9.-]{2,150}[a-z0-9]$'),
 institution text not null check(char_length(institution) between 2 and 150),
 source_url text not null check(char_length(source_url)<=600 and source_url like 'https://%'),
 evidence text not null check(char_length(evidence) between 2 and 350),
 country text not null default 'Argentina', reviewed_at timestamptz not null default now(),
 unique(project_key,domain), unique(project_key,id)
);
create table asari_arm.atlas_candidates(
 id uuid primary key default gen_random_uuid(), project_key text not null, source_id uuid not null,
 created_at timestamptz not null default now(), state text not null default 'pending_review' check(state in ('pending_review','qualified','dismissed')),
 unique(project_key,source_id), foreign key(project_key,source_id) references asari_arm.atlas_sources(project_key,id)
);
alter table asari_arm.atlas_sources enable row level security;
alter table asari_arm.atlas_candidates enable row level security;
revoke all on asari_arm.atlas_sources,asari_arm.atlas_candidates from public,anon,authenticated;
grant select on asari_arm.atlas_sources,asari_arm.atlas_candidates to service_role;
insert into asari_arm.atlas_sources(project_key,domain,institution,source_url,evidence) values
('remaep','socorrismoargentina.org','Socorrismo Argentina','https://socorrismoargentina.org/cursos/','Publica cursos de socorrismo; infraestructura de certificación no verificada.'),
('remaep','institutotezza.edu.ar','Instituto Tezza','https://institutotezza.edu.ar/cursos/','Ofrece formación sobre emergencias en salud y anuncia certificados de asistencia.'),
('remaep','ifs.org.ar','Instituto de Formación en Salud','https://www.ifs.org.ar/','Publica diplomatura de emergencias y atención prehospitalaria y cursos certificados.'),
('remaep','institutosanlorenzo.com.ar','Instituto San Lorenzo','https://institutosanlorenzo.com.ar/','Publica formación de paramédicos con certificación propia.'),
('remaep','inemer.com.ar','INEMER','https://inemer.com.ar/catalogo','Catálogo de formación en primeros auxilios, emergencias y rescate.');
insert into asari_arm.atlas_candidates(project_key,source_id) select project_key,id from asari_arm.atlas_sources where project_key='remaep' on conflict do nothing;
create function asari_arm.atlas_discover(p_project text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare n integer; total integer;
begin
 if not exists(select 1 from asari_arm.projects where key=p_project and connector_state='verified' and enabled) then raise exception 'Proyecto no disponible' using errcode='42501';end if;
 insert into asari_arm.atlas_candidates(project_key,source_id) select s.project_key,s.id from asari_arm.atlas_sources s where s.project_key=p_project and not exists(select 1 from asari_arm.atlas_candidates c where c.project_key=s.project_key and c.source_id=s.id) order by s.reviewed_at,s.id limit 20 on conflict do nothing;
 get diagnostics n=row_count;
 select count(*) into total from asari_arm.atlas_candidates where project_key=p_project;
 return jsonb_build_object('state','completed','mode','curated_public_sources','new_candidates',n,'total_candidates',total,'external_search',false,'contact_sent',false);
end $$;
revoke all on function asari_arm.atlas_discover(text) from public,anon,authenticated;
create function asari_arm.atlas_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare nm text; url text; domain text; evidence text; sid uuid; n integer; result jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501'; end if;
 if not exists(select 1 from asari_arm.projects where key=p_project and connector_state='verified' and connector_kind='local_tenant') then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into result from (select c.id,c.state,c.created_at,s.institution,s.domain,s.source_url,s.evidence,s.reviewed_at from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id where c.project_key=p_project order by c.created_at desc,c.id limit 100) x;
 return jsonb_build_object('items',result,'total',(select count(*) from asari_arm.atlas_candidates where project_key=p_project));
 elsif p_op='add' then
 nm:=trim(coalesce(p_payload->>'institution',''));url:=trim(coalesce(p_payload->>'source_url',''));evidence:=trim(coalesce(p_payload->>'evidence',''));
 domain:=regexp_replace(lower(coalesce(substring(url from '^https://([A-Za-z0-9.-]+)(/|$)'),'')),'^www\.','');
 if char_length(nm) not between 2 and 150 or char_length(url)>600 or domain !~ '^[a-z0-9][a-z0-9.-]{2,150}[a-z0-9]$' or domain !~ '\.[a-z]{2,}$' or char_length(evidence) not between 2 and 350 or url ~ '[[:space:]]' or p_payload->>'reviewed' is distinct from 'true' then raise exception 'Fuente inválida' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('atlas-source:'||p_project,0));
 if (select count(*) from asari_arm.atlas_sources where project_key=p_project and reviewed_at>=now()-interval '1 day')>=100 then raise exception 'Límite de fuentes' using errcode='22023';end if;
 insert into asari_arm.atlas_sources(project_key,domain,institution,source_url,evidence) values(p_project,domain,nm,url,evidence) on conflict(project_key,domain) do nothing returning id into sid;
 if sid is null then select s.id into sid from asari_arm.atlas_sources s where s.project_key=p_project and s.domain=atlas_operator.domain;end if;
 insert into asari_arm.atlas_candidates(project_key,source_id) values(p_project,sid) on conflict do nothing;
 get diagnostics n=row_count;
 if n>0 then insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'atlas','policy_changed',auth.uid(),jsonb_build_object('action','source_reviewed_and_registered','source_id',sid));end if;
 return jsonb_build_object('ok',true,'new_candidate',n=1);
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.atlas_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.atlas_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_atlas(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.atlas_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_atlas(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_atlas(text,text,jsonb) to authenticated;
do $$ declare src text; begin
 select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
 if strpos(src,'x.agent_key=''regulus'' and x.task_kind=''coordinate''')=0 or strpos(src,'plan:=asari_arm.coordinate_plan(j.project_key);')=0 then raise exception 'Unexpected worker';end if;
 src:=replace(src,'x.agent_key=''regulus'' and x.task_kind=''coordinate''','((x.agent_key=''regulus'' and x.task_kind=''coordinate'') or (x.agent_key=''atlas'' and x.task_kind=''research_plan''))');
 src:=replace(src,'plan:=asari_arm.coordinate_plan(j.project_key);','if j.agent_key=''atlas'' then plan:=asari_arm.atlas_discover(j.project_key); else plan:=asari_arm.coordinate_plan(j.project_key); end if;');
 src:=replace(src,'if plan->>''state'' is distinct from ''planned''','if plan->>''state'' not in (''planned'',''completed'')');
 src:=replace(src,'jsonb_array_length(plan->''recommendations'')','coalesce(jsonb_array_length(plan->''recommendations''),0)');
 execute src;
end $$;
update asari_arm.agents set handler_ready=true where key='atlas';
