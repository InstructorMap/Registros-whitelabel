create extension if not exists pg_cron with schema pg_catalog;
create table asari_arm.pilot (
 singleton boolean primary key default true check(singleton), expires_at timestamptz, last_cycle_date date, last_cycle_at timestamptz, last_result jsonb
);
insert into asari_arm.pilot default values;
alter table asari_arm.pilot enable row level security;
revoke all on asari_arm.pilot from public,anon,authenticated;
create function asari_arm.pilot_tick() returns jsonb language plpgsql security invoker set search_path='' as $$
declare cfg asari_arm.pilot%rowtype; a record; k uuid; j uuid; v jsonb; v_rows jsonb:='[]'::jsonb; v_day date:=(now() at time zone 'UTC')::date; v_status text;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 select * into cfg from asari_arm.pilot where singleton;
 if not exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) then return jsonb_build_object('state','paused');end if;
 if cfg.expires_at is null or cfg.expires_at<=now() then
 update asari_arm.policy set paused=true,updated_at=now() where singleton;
 insert into asari_arm.audit(event,details) values('policy_changed',jsonb_build_object('action','pilot_expired'));
 return jsonb_build_object('state','expired');end if;
 if not exists(select 1 from asari_arm.projects p join public.saas_tenants t on t.id=p.tenant_id and t.activo where p.key='remaep' and p.enabled and p.connector_state='verified') or exists(select 1 from asari_arm.projects where enabled and key<>'remaep') then return jsonb_build_object('state','blocked');end if;
 if cfg.last_cycle_date=v_day then return jsonb_build_object('state','already_ran');end if;
 if exists(select 1 from asari_arm.jobs where status in ('pending','running')) then return jsonb_build_object('state','queue_not_empty');end if;
 for a in select x.agent,x.kind from (values (1,'regulus','coordinate'),(2,'atlas','research_plan'),(3,'orion','qualification_rules'),(4,'hermes','draft_only'),(5,'iris','followup_review'),(6,'midas','quote_preview'),(7,'argos','audit_summary')) x(ord,agent,kind) join asari_arm.agents ag on ag.key=x.agent and ag.enabled and ag.handler_ready join asari_arm.project_agents pa on pa.agent_key=x.agent and pa.project_key='remaep' and pa.enabled and pa.daily_task_limit=1 order by x.ord loop
 k:=md5('asari-arm:remaep:'||v_day::text||':'||a.agent)::uuid;
 j:=asari_arm.enqueue('remaep',a.agent,a.kind,k);
 select status into v_status from asari_arm.jobs where id=j;
 if v_status='pending' then v:=asari_arm.run_one();else v:=jsonb_build_object('state',v_status,'job_id',j);end if;
 v_rows:=v_rows||jsonb_build_array(jsonb_build_object('agent',a.agent,'job_id',j,'state',v->>'state'));
 if v->>'state' is distinct from 'completed' or v->>'job_id' is distinct from j::text then exit;end if;
 end loop;
 v:=jsonb_build_object('state',case when jsonb_array_length(v_rows)=0 then 'no_agents' when exists(select 1 from jsonb_array_elements(v_rows) z where z->>'state'<>'completed') then 'attention' else 'completed' end,'jobs',v_rows,'day_utc',v_day);
 update asari_arm.pilot set last_cycle_date=v_day,last_cycle_at=clock_timestamp(),last_result=v where singleton;
 return v;
end $$;
revoke all on function asari_arm.pilot_tick() from public,anon,authenticated,service_role;
create function asari_arm.pilot_operator(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_agent text; v_enabled boolean; v jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if p_op='status' then return jsonb_build_object('pilot',(select to_jsonb(p) from asari_arm.pilot p where singleton),'paused',(select paused from asari_arm.policy),'agents',(select jsonb_agg(jsonb_build_object('key',a.key,'name',a.name,'enabled',pa.enabled and a.enabled,'ready',a.handler_ready) order by a.key) from asari_arm.agents a join asari_arm.project_agents pa on pa.agent_key=a.key and pa.project_key='remaep'),'schedule','Cada 6 horas; máximo un ciclo por día UTC','scope','REMAEP; reglas internas sin búsqueda web ni envíos');end if;
 perform pg_advisory_xact_lock(hashtextextended('asari-arm-policy',0));
 if p_op='agent' then
 v_agent:=p_payload->>'agent';v_enabled:=(p_payload->>'enabled')::boolean;
 if v_enabled is null or not exists(select 1 from asari_arm.agents where key=v_agent and handler_ready) then raise exception 'Agente inválido' using errcode='22023';end if;
 update asari_arm.agents set enabled=v_enabled where key=v_agent;update asari_arm.project_agents set enabled=v_enabled,daily_task_limit=1 where project_key='remaep' and agent_key=v_agent;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep',v_agent,'policy_changed',auth.uid(),jsonb_build_object('action','pilot_agent','enabled',v_enabled));
 elsif p_op='resume' then
 if p_payload->>'confirmed' is distinct from 'true' or not exists(select 1 from asari_arm.projects p join public.saas_tenants t on t.id=p.tenant_id and t.activo where p.key='remaep' and p.connector_state='verified') or exists(select 1 from asari_arm.projects where key<>'remaep' and enabled) then raise exception 'Piloto no disponible' using errcode='22023';end if;
 update asari_arm.projects set enabled=true where key='remaep';update asari_arm.policy set paused=false,updated_at=now() where singleton;
 update asari_arm.pilot set expires_at=now()+interval '7 days' where singleton;
 insert into asari_arm.audit(project_key,event,actor_id,details) values('remaep','policy_changed',auth.uid(),jsonb_build_object('action','pilot_resume_7_days'));
 elsif p_op='run' then return asari_arm.pilot_tick();
 else raise exception 'Operación inválida' using errcode='22023';end if;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function asari_arm.pilot_operator(text,jsonb) from public,anon;
grant execute on function asari_arm.pilot_operator(text,jsonb) to authenticated;
create function public.asari_arm_pilot(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.pilot_operator(p_op,p_payload);$$;
revoke all on function public.asari_arm_pilot(text,jsonb) from public,anon;
grant execute on function public.asari_arm_pilot(text,jsonb) to authenticated;
select cron.schedule('asari-arm-pilot','17 */6 * * *','select asari_arm.pilot_tick();');
