alter table asari_arm.agents add column handler_ready boolean not null default false;
update asari_arm.agents set handler_ready=true where key='regulus';
alter table asari_arm.jobs add column result jsonb, add column started_at timestamptz, add column finished_at timestamptz;
create index arm_jobs_ready on asari_arm.jobs(agent_key,task_kind,created_at) where status='pending';
create function asari_arm.coordinate_plan(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare pr asari_arm.projects%rowtype; m jsonb; v jsonb; leads bigint; gap bigint; recommendations jsonb:='[]'::jsonb; score integer:=0;
begin
 select * into pr from asari_arm.projects where key=p_project;
 if not found then raise exception 'Proyecto no disponible' using errcode='22023'; end if;
 m:=asari_arm.connector_metrics(p_project);
 if m->>'state' is distinct from 'verified' then return jsonb_build_object('project',p_project,'state','blocked','reason',m->>'note','recommendations',recommendations); end if;
 v:=m->'metrics'; leads:=(v->>'institution_leads_month')::bigint;
 gap:=greatest(0,pr.monthly_lead_target-leads);
 if pr.monthly_lead_target=0 then recommendations:=recommendations||jsonb_build_array(jsonb_build_object('agent','regulus','task','configure_target','reason','Definir objetivo mensual de prospectos antes de evaluar cumplimiento','priority','alta'));score:=score+20; end if;
 if pr.connector_kind='local_platform' then recommendations:=recommendations||jsonb_build_array(jsonb_build_object('agent','argos','task','audit_summary','reason','Consolidar sin duplicar métricas de los tenants','priority','normal'));
 else
 if gap>0 or leads=0 then recommendations:=recommendations||jsonb_build_array(jsonb_build_object('agent','atlas','task','research_plan','reason','Identificar oportunidades institucionales en fuentes permitidas','priority',case when gap>0 then 'alta' else 'normal' end));score:=score+case when gap>0 then 40 else 15 end; end if;
 if leads>0 then recommendations:=recommendations||jsonb_build_array(jsonb_build_object('agent','orion','task','qualification_rules','reason','Calificar oportunidades con reglas autorizadas','priority','normal'));score:=score+10;end if;
 if (v->>'institution_leads_total')::bigint>(v->>'institution_adhered_status_total')::bigint then recommendations:=recommendations||jsonb_build_array(jsonb_build_object('agent','iris','task','followup_review','reason','Revisar oportunidades sin adhesión registrada; no implica que sigan abiertas','priority','normal')); end if;
 recommendations:=recommendations||jsonb_build_array(jsonb_build_object('agent','argos','task','audit_summary','reason','Verificar cobertura y calidad de las métricas','priority','normal'));
 end if;
 return jsonb_build_object('project',p_project,'state','planned','scope',m->>'scope','as_of',m->'as_of','period_start',m->'period_start','lead_target',pr.monthly_lead_target,'conversion_target',pr.monthly_conversion_target,'leads_month',leads,'lead_gap',case when pr.monthly_lead_target=0 then null else gap end,'priority_score',score,'metrics',v,'recommendations',recommendations,'execution','advisory_only','conversion_note','No se calcula conversión mensual con adhesiones históricas; falta cohorte validada');
end $$;
revoke all on function asari_arm.coordinate_plan(text) from public,anon,authenticated;
grant execute on function asari_arm.coordinate_plan(text) to service_role;
create function asari_arm.operator_plan(p_project text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501'; end if;
 return asari_arm.coordinate_plan(p_project);
end $$;
revoke all on function asari_arm.operator_plan(text) from public,anon;
grant execute on function asari_arm.operator_plan(text) to authenticated;
create function public.asari_arm_plan_preview(p_project text) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.operator_plan(p_project);$$;
revoke all on function public.asari_arm_plan_preview(text) from public,anon;
grant execute on function public.asari_arm_plan_preview(text) to authenticated;
create function asari_arm.run_one() returns jsonb language plpgsql security definer set search_path='' as $$
declare j asari_arm.jobs%rowtype; plan jsonb; code text;
begin
 perform pg_advisory_xact_lock_shared(hashtextextended('asari-arm-policy',0));
 if not exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) then return jsonb_build_object('state','paused'); end if;
 select x.* into j from asari_arm.jobs x join asari_arm.projects p on p.key=x.project_key join asari_arm.agents a on a.key=x.agent_key join asari_arm.project_agents pa on pa.project_key=x.project_key and pa.agent_key=x.agent_key
 where x.status='pending' and x.agent_key='regulus' and x.task_kind='coordinate' and p.enabled and p.connector_state='verified' and a.enabled and a.handler_ready and pa.enabled and pa.daily_task_limit>0
 order by x.created_at,x.id limit 1 for update of x skip locked;
 if not found then return jsonb_build_object('state','idle'); end if;
 perform pg_advisory_xact_lock(hashtextextended('arm-run:'||j.project_key||':'||j.agent_key,0));
 if (select count(*) from asari_arm.jobs x where x.project_key=j.project_key and x.agent_key=j.agent_key and x.started_at>=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC') >= (select daily_task_limit from asari_arm.project_agents where project_key=j.project_key and agent_key=j.agent_key) then return jsonb_build_object('state','daily_limit'); end if;
 update asari_arm.jobs set status='running',started_at=clock_timestamp(),updated_at=clock_timestamp() where id=j.id;
 insert into asari_arm.audit(project_key,agent_key,job_id,event) values(j.project_key,j.agent_key,j.id,'started');
 begin
 plan:=asari_arm.coordinate_plan(j.project_key);
 if plan->>'state' is distinct from 'planned' then raise exception 'Conector no disponible' using errcode='22023'; end if;
 update asari_arm.jobs set status='completed',result=plan,finished_at=clock_timestamp(),updated_at=clock_timestamp() where id=j.id;
 insert into asari_arm.audit(project_key,agent_key,job_id,event,details) values(j.project_key,j.agent_key,j.id,'completed',jsonb_build_object('mode','rules_only','recommendations',jsonb_array_length(plan->'recommendations')));
 return jsonb_build_object('state','completed','job_id',j.id);
 exception when others then
 get stacked diagnostics code=returned_sqlstate;
 update asari_arm.jobs set status='failed',result=jsonb_build_object('error_code',code),finished_at=clock_timestamp(),updated_at=clock_timestamp() where id=j.id;
 insert into asari_arm.audit(project_key,agent_key,job_id,event,details) values(j.project_key,j.agent_key,j.id,'failed',jsonb_build_object('error_code',code));
 return jsonb_build_object('state','failed','job_id',j.id);
 end;
end $$;
revoke all on function asari_arm.run_one() from public,anon,authenticated;
grant execute on function asari_arm.run_one() to service_role;
do $$ declare src text; begin
 select pg_get_functiondef('asari_arm.enqueue(text,text,text,uuid)'::regprocedure) into src;
 if strpos(src,'and pa.enabled and a.enabled and p.enabled')=0 then raise exception 'Unexpected queue definition'; end if;
 execute replace(src,'and pa.enabled and a.enabled and p.enabled','and pa.enabled and a.enabled and a.handler_ready and p.enabled');
end $$;
do $$ declare src text; begin
 select pg_get_functiondef('asari_arm.console(text,jsonb)'::regprocedure) into src;
 if strpos(src,'task_kind,status,created_at,updated_at from asari_arm.jobs')=0 then raise exception 'Unexpected console definition'; end if;
 execute replace(src,'task_kind,status,created_at,updated_at from asari_arm.jobs','task_kind,status,created_at,updated_at,started_at,finished_at,result from asari_arm.jobs');
end $$;
