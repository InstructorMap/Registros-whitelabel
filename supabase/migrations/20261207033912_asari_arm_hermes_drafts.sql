create table asari_arm.hermes_templates (
 project_key text primary key references asari_arm.projects(key), body text not null check(char_length(body) between 20 and 1800), version int not null default 1 check(version>0)
);
insert into asari_arm.hermes_templates(project_key,body) values
('remaep','Hola, equipo de {{institution}}. Les escribimos desde REMAEP. Estamos presentando a instituciones de capacitación una solución para emitir certificados verificables y gestionar egresados. ¿Les interesaría conocer sus funcionalidades y evaluar si complementa su sistema actual? Saludos, equipo REMAEP.'),
('renmcycf','Hola, equipo de {{institution}}. Desde RENMCYCF queremos presentar nuestras herramientas de gestión institucional y certificación verificable para centros de formación. ¿Les interesaría recibir información y evaluar una posible colaboración? Saludos, equipo RENMCYCF.'),
('remtyo','Hola, equipo de {{institution}}. Desde REMTYO queremos conversar sobre herramientas de gestión institucional y certificación verificable. ¿Les interesaría conocer la propuesta? Saludos, equipo REMTYO.'),
('instructormap','Hola, equipo de {{institution}}. Desde InstructorMap queremos presentar herramientas de gestión y certificación para instituciones educativas. ¿Les interesaría conocer la propuesta? Saludos, equipo InstructorMap.');
create table asari_arm.hermes_drafts(
 id uuid primary key default gen_random_uuid(),project_key text not null,candidate_id uuid not null,
 body text not null check(char_length(body) between 20 and 2500),template_version int not null,
 status text not null default 'draft' check(status in ('draft','approved','rejected')),
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),reviewed_by uuid,reviewed_at timestamptz,
 unique(project_key,candidate_id),foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id),
 check((status='draft' and reviewed_by is null and reviewed_at is null) or (status in ('approved','rejected') and reviewed_by is not null and reviewed_at is not null))
);
create table asari_arm.hermes_history(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null references asari_arm.hermes_drafts(id),action text not null check(action in ('created','edited','approved','rejected','reopened')),actor_id uuid,body text not null,created_at timestamptz not null default now()
);
create index arm_hermes_history_draft on asari_arm.hermes_history(draft_id,created_at desc);
alter table asari_arm.hermes_templates enable row level security;
alter table asari_arm.hermes_drafts enable row level security;
alter table asari_arm.hermes_history enable row level security;
revoke all on asari_arm.hermes_templates,asari_arm.hermes_drafts,asari_arm.hermes_history from public,anon,authenticated;
create function asari_arm.hermes_generate(p_project text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare n int; total int;
begin
 if not exists(select 1 from asari_arm.projects p join asari_arm.hermes_templates t on t.project_key=p.key where p.key=p_project and p.connector_state='verified' and p.connector_kind='local_tenant') then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('hermes:'||p_project,0));
 with inserted as (
 insert into asari_arm.hermes_drafts(project_key,candidate_id,body,template_version)
 select c.project_key,c.id,replace(t.body,'{{institution}}',s.institution),t.version from asari_arm.atlas_candidates c
 join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id
 join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id
 join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at
 join asari_arm.hermes_templates t on t.project_key=c.project_key
 where c.project_key=p_project and c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review')
 and not exists(select 1 from asari_arm.hermes_drafts d where d.project_key=c.project_key and d.candidate_id=c.id)
 order by a.score desc,c.id limit 20 on conflict do nothing returning id,body)
 insert into asari_arm.hermes_history(draft_id,action,actor_id,body) select id,'created',auth.uid(),body from inserted;
 get diagnostics n=row_count;
 select count(*) into total from asari_arm.hermes_drafts where project_key=p_project;
 return jsonb_build_object('state','completed','mode','draft_only','new_drafts',n,'total_drafts',total,'messages_sent',0);
end $$;
revoke all on function asari_arm.hermes_generate(text) from public,anon,authenticated;
create function asari_arm.hermes_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare d asari_arm.hermes_drafts%rowtype; v_id uuid; v_body text; v_action text; v_status text; rows jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if not exists(select 1 from asari_arm.projects p join asari_arm.hermes_templates t on t.project_key=p.key where p.key=p_project and p.connector_state='verified' and p.connector_kind='local_tenant') then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 if p_op='generate' then return asari_arm.hermes_generate(p_project);
 elsif p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc,x.id),'[]'::jsonb) into rows from (
 select d0.id,d0.body,d0.status,d0.updated_at,d0.reviewed_at,s.institution,s.source_url,
 (c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review') and a.evidence_version=e.reviewed_at) is true as eligible
 from asari_arm.hermes_drafts d0 join asari_arm.atlas_candidates c on c.project_key=d0.project_key and c.id=d0.candidate_id join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id left join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id where d0.project_key=p_project order by d0.updated_at desc,d0.id limit 100) x;
 return jsonb_build_object('items',rows,'total',(select count(*) from asari_arm.hermes_drafts where project_key=p_project));
 end if;
 v_id:=(p_payload->>'id')::uuid;
 select * into d from asari_arm.hermes_drafts h where h.id=v_id and h.project_key=p_project for update;
 if not found then raise exception 'Borrador no disponible' using errcode='22023';end if;
 if p_op='history' then select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into rows from (select id,action,body,created_at from asari_arm.hermes_history where draft_id=d.id order by created_at desc,id limit 100) x;return jsonb_build_object('items',rows);end if;
 if (p_payload->>'expected_updated_at')::timestamptz is distinct from d.updated_at then raise exception 'Borrador modificado' using errcode='40001';end if;
 v_body:=d.body;v_status:=d.status;
 if p_op='edit' and d.status='draft' then v_body:=trim(p_payload->>'body');v_action:='edited';
 elsif p_op='approve' and d.status='draft' then
 if p_payload->>'reviewed' is distinct from 'true' or not exists(select 1 from asari_arm.atlas_candidates c join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at where c.project_key=p_project and c.id=d.candidate_id and c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review')) then raise exception 'Revisión requerida' using errcode='22023';end if;
 v_status:='approved';v_action:='approved';
 elsif p_op='reject' and d.status='draft' then v_status:='rejected';v_action:='rejected';
 elsif p_op='reopen' and d.status in ('approved','rejected') then v_status:='draft';v_action:='reopened';
 else raise exception 'Transición inválida' using errcode='22023';end if;
 if v_body is null or char_length(v_body) not between 20 and 2500 then raise exception 'Texto inválido' using errcode='22023';end if;
 update asari_arm.hermes_drafts set body=v_body,status=v_status,updated_at=clock_timestamp(),reviewed_by=case when v_status='draft' then null else auth.uid() end,reviewed_at=case when v_status='draft' then null else clock_timestamp() end where id=d.id;
 insert into asari_arm.hermes_history(draft_id,action,actor_id,body) values(d.id,v_action,auth.uid(),v_body);
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'hermes','policy_changed',auth.uid(),jsonb_build_object('action',v_action,'draft_id',d.id));
 return jsonb_build_object('ok',true,'status',v_status,'messages_sent',0);
end $$;
revoke all on function asari_arm.hermes_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.hermes_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_hermes(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.hermes_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_hermes(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_hermes(text,text,jsonb) to authenticated;
do $$ declare src text;begin
 select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
 if strpos(src,'(x.agent_key=''orion'' and x.task_kind=''qualification_rules'')')=0 or strpos(src,'else plan:=asari_arm.coordinate_plan(j.project_key);')=0 then raise exception 'Unexpected worker';end if;
 src:=replace(src,'(x.agent_key=''orion'' and x.task_kind=''qualification_rules'')','(x.agent_key=''orion'' and x.task_kind=''qualification_rules'') or (x.agent_key=''hermes'' and x.task_kind=''draft_only'')');
 src:=replace(src,'else plan:=asari_arm.coordinate_plan(j.project_key);','elsif j.agent_key=''hermes'' then plan:=asari_arm.hermes_generate(j.project_key); else plan:=asari_arm.coordinate_plan(j.project_key);');
 execute src;
end $$;
update asari_arm.agents set handler_ready=true where key='hermes';
select asari_arm.hermes_generate('remaep');
