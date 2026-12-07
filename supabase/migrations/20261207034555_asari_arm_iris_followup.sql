create table asari_arm.iris_followups (
 project_key text not null,candidate_id uuid not null,
 status text not null default 'review' check(status in ('review','awaiting_reply','replied','closed','do_not_contact')),
 next_review_at timestamptz, last_contact_at timestamptz,
 next_action text not null default 'Revisar evidencia y pertinencia del contacto' check(char_length(next_action)<=300),
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 primary key(project_key,candidate_id),foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id),
 check(status not in ('awaiting_reply','replied') or last_contact_at is not null),
 check(status not in ('closed','do_not_contact') or next_review_at is null)
);
create table asari_arm.iris_history(
 id uuid primary key default gen_random_uuid(),project_key text not null,candidate_id uuid not null,actor_id uuid,
 action text not null check(action in ('created','schedule','contact','reply','close','opt_out')), created_at timestamptz not null default now(),
 foreign key(project_key,candidate_id) references asari_arm.iris_followups(project_key,candidate_id)
);
create index iris_history_lookup on asari_arm.iris_history(project_key,candidate_id,created_at desc);
alter table asari_arm.iris_followups enable row level security;
alter table asari_arm.iris_history enable row level security;
revoke all on asari_arm.iris_followups,asari_arm.iris_history from public,anon,authenticated;
create function asari_arm.iris_summary(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare t uuid; arm_counts jsonb; crm_counts jsonb;
begin
 select p.tenant_id into t from asari_arm.projects p join public.saas_tenants s on s.id=p.tenant_id and s.activo where p.key=p_project and p.connector_state='verified' and p.connector_kind='local_tenant';
 if t is null then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 select jsonb_build_object('review',count(*) filter(where f.status='review'),'awaiting',count(*) filter(where f.status='awaiting_reply'),'replied',count(*) filter(where f.status='replied'),'overdue',count(*) filter(where f.status in ('review','awaiting_reply','replied') and f.next_review_at<now()),'unscheduled',count(*) filter(where f.status in ('review','awaiting_reply','replied') and f.next_review_at is null),'stale',count(*) filter(where f.status in ('review','awaiting_reply','replied') and f.updated_at<now()-interval '7 days'),'opt_out',count(*) filter(where f.status='do_not_contact')) into arm_counts from asari_arm.iris_followups f where f.project_key=p_project;
 select jsonb_build_object('open',count(*) filter(where l.status in ('nuevo','contactado','propuesta')),'overdue',count(*) filter(where l.status in ('nuevo','contactado','propuesta') and l.next_followup_at<now()),'awaiting',count(*) filter(where l.status in ('nuevo','contactado','propuesta') and l.awaiting_reply),'unscheduled',count(*) filter(where l.status in ('nuevo','contactado','propuesta') and l.next_followup_at is null)) into crm_counts from public.wl_institution_leads l where l.tenant_id=t;
 return jsonb_build_object('arm',arm_counts,'crm',crm_counts,'as_of',now());
end $$;
revoke all on function asari_arm.iris_summary(text) from public,anon,authenticated;
create function asari_arm.iris_review(p_project text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare n int; v_summary jsonb;
begin
 v_summary:=asari_arm.iris_summary(p_project);
 perform pg_advisory_xact_lock(hashtextextended('iris:'||p_project,0));
 with inserted as (
 insert into asari_arm.iris_followups(project_key,candidate_id)
 select c.project_key,c.id from asari_arm.atlas_candidates c join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id and a.evidence_version=e.reviewed_at
 where c.project_key=p_project and c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review') and not exists(select 1 from asari_arm.iris_followups f where f.project_key=c.project_key and f.candidate_id=c.id)
 order by a.score desc,c.id limit 100 on conflict do nothing returning project_key,candidate_id)
 insert into asari_arm.iris_history(project_key,candidate_id,action,actor_id) select project_key,candidate_id,'created',auth.uid() from inserted;
 get diagnostics n=row_count;
 return jsonb_build_object('state','completed','mode','internal_review','new_followups',n,'summary',asari_arm.iris_summary(p_project),'messages_sent',0);
end $$;
revoke all on function asari_arm.iris_review(text) from public,anon,authenticated;
create function asari_arm.iris_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare f asari_arm.iris_followups%rowtype; v_id uuid; v_due timestamptz; v_action text; v_status text; v_contact timestamptz; v_rows jsonb; v_summary jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 v_summary:=asari_arm.iris_summary(p_project);
 if p_op='review' then return asari_arm.iris_review(p_project);
 elsif p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.next_review_at nulls last,x.institution),'[]'::jsonb) into v_rows from (
 select f0.candidate_id,f0.status,f0.next_review_at,f0.last_contact_at,f0.next_action,f0.updated_at,s.institution,h.status as draft_status,
 (c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review') and a.evidence_version=e.reviewed_at) is true as eligible
 from asari_arm.iris_followups f0 join asari_arm.atlas_candidates c on c.project_key=f0.project_key and c.id=f0.candidate_id join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id left join asari_arm.hermes_drafts h on h.project_key=c.project_key and h.candidate_id=c.id left join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id where f0.project_key=p_project order by f0.next_review_at nulls last,s.institution limit 100) x;
 return jsonb_build_object('items',v_rows,'summary',v_summary);
 end if;
 v_id:=(p_payload->>'candidate_id')::uuid;
 select * into f from asari_arm.iris_followups i where i.project_key=p_project and i.candidate_id=v_id for update;
 if not found then raise exception 'Seguimiento no disponible' using errcode='22023';end if;
 if p_op='history' then select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v_rows from (select id,action,created_at from asari_arm.iris_history where project_key=p_project and candidate_id=v_id order by created_at desc,id limit 100) x;return jsonb_build_object('items',v_rows);end if;
 if (p_payload->>'expected_updated_at')::timestamptz is distinct from f.updated_at then raise exception 'Seguimiento modificado' using errcode='40001';end if;
 if f.status='do_not_contact' then raise exception 'Exclusión de contacto activa' using errcode='22023';end if;
 v_status:=f.status;v_due:=f.next_review_at;v_action:=f.next_action;v_contact:=f.last_contact_at;
 if p_op='opt_out' then v_status:='do_not_contact';v_due:=null;v_action:='No contactar';
 elsif p_op='close' and f.status<>'closed' then v_status:='closed';v_due:=null;v_action:='Seguimiento cerrado';
 elsif p_op='schedule' and f.status<>'closed' then v_due:=nullif(p_payload->>'next_review_at','')::timestamptz;v_action:=trim(coalesce(p_payload->>'next_action',''));
 if char_length(v_action) not between 2 and 300 or (v_due is not null and (v_due<now()-interval '1 year' or v_due>now()+interval '2 years')) then raise exception 'Agenda inválida' using errcode='22023';end if;
 elsif p_op='contact' and f.status in ('review','awaiting_reply','replied') then
 if p_payload->>'confirmed' is distinct from 'true' or p_payload->>'permitted' is distinct from 'true' then raise exception 'Confirmación del contacto requerido' using errcode='22023';end if;
 v_status:='awaiting_reply';v_contact:=clock_timestamp();v_due:=null;v_action:='Revisar si hubo respuesta';
 elsif p_op='reply' and f.status='awaiting_reply' then v_status:='replied';v_due:=null;v_action:='Evaluar respuesta recibida';
 else raise exception 'Transición inválida' using errcode='22023';end if;
 update asari_arm.iris_followups set status=v_status,next_review_at=v_due,next_action=v_action,last_contact_at=v_contact,updated_at=clock_timestamp() where project_key=p_project and candidate_id=v_id;
 insert into asari_arm.iris_history(project_key,candidate_id,actor_id,action) values(p_project,v_id,auth.uid(),p_op);
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'iris','policy_changed',auth.uid(),jsonb_build_object('action',p_op,'candidate_id',v_id));
 return jsonb_build_object('ok',true,'status',v_status,'messages_sent',0);
end $$;
revoke all on function asari_arm.iris_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.iris_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_iris(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.iris_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_iris(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_iris(text,text,jsonb) to authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
if strpos(src,'(x.agent_key=''hermes'' and x.task_kind=''draft_only'')')=0 or strpos(src,'else plan:=asari_arm.coordinate_plan(j.project_key);')=0 then raise exception 'Unexpected worker';end if;
src:=replace(src,'(x.agent_key=''hermes'' and x.task_kind=''draft_only'')','(x.agent_key=''hermes'' and x.task_kind=''draft_only'') or (x.agent_key=''iris'' and x.task_kind=''followup_review'')');
src:=replace(src,'else plan:=asari_arm.coordinate_plan(j.project_key);','elsif j.agent_key=''iris'' then plan:=asari_arm.iris_review(j.project_key); else plan:=asari_arm.coordinate_plan(j.project_key);');execute src;
end $$;
update asari_arm.agents set handler_ready=true where key='iris';
select asari_arm.iris_review('remaep');
