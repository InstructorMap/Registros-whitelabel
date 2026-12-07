create table asari_arm.production_cycles (
 project_key text primary key references asari_arm.projects(key),last_day date,last_at timestamptz,last_result jsonb
);
alter table asari_arm.production_cycles enable row level security;
revoke all on asari_arm.production_cycles from public,anon,authenticated;
insert into asari_arm.production_cycles(project_key,last_day,last_at,last_result)
select 'remaep',last_cycle_date,last_cycle_at,last_result from asari_arm.pilot where singleton;
insert into asari_arm.production_cycles(project_key) values('renmcycf'),('remtyo'),('instructormap'),('white-label');
create function asari_arm.production_allowed(p_project text,p_agent text) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from asari_arm.projects p left join public.saas_tenants t on t.id=p.tenant_id where p.key=p_project and p.connector_state='verified' and ((p.key='remaep' and p.connector_kind='local_tenant' and t.activo and p_agent in ('regulus','atlas','orion','hermes','iris','midas','argos')) or (p.key in ('renmcycf','remtyo','instructormap') and p.connector_kind='local_tenant' and t.activo and p_agent in ('regulus','argos')) or (p.key='white-label' and p.connector_kind='local_platform' and p_agent='argos')));
$$;
revoke all on function asari_arm.production_allowed(text,text) from public,anon,authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.enqueue(text,text,text,uuid)'::regprocedure) into src;
if strpos(src,'p_project<>''remaep'' or not exists')=0 then raise exception 'Unexpected enqueue';end if;
src:=replace(src,'p_project<>''remaep'' or not exists','not asari_arm.production_allowed(p_project,p_agent) or not exists');execute src;
select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
if strpos(src,'where x.status=''pending'' and ((')=0 then raise exception 'Unexpected worker';end if;
execute replace(src,'where x.status=''pending'' and ((','where x.status=''pending'' and asari_arm.production_allowed(x.project_key,x.agent_key) and ((');
end $$;
create or replace function asari_arm.pilot_tick() returns jsonb language plpgsql security invoker set search_path='' as $$
declare cfg asari_arm.pilot%rowtype; pr record; a record; k uuid; j uuid; v jsonb; v_rows jsonb; all_rows jsonb:='[]'::jsonb; v_day date:=(now() at time zone 'UTC')::date; v_status text; any_work boolean:=false; failed boolean:=false; reason text; d jsonb;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 select * into cfg from asari_arm.pilot where singleton;
 if not exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) then return jsonb_build_object('state','paused');end if;
 if cfg.expires_at is null or cfg.expires_at<=now() then
 update asari_arm.policy set paused=true,updated_at=now() where singleton;
 insert into asari_arm.audit(event,details) values('policy_changed',jsonb_build_object('action','pilot_expired'));
 return jsonb_build_object('state','expired');end if;
 if exists(select 1 from asari_arm.projects p where p.enabled and not asari_arm.production_allowed(p.key,'argos')) then return jsonb_build_object('state','blocked');end if;
 if exists(select 1 from asari_arm.jobs where status in ('pending','running')) then return jsonb_build_object('state','queue_not_empty');end if;
 for pr in select p.key from asari_arm.projects p join asari_arm.production_cycles c on c.project_key=p.key where p.enabled and c.last_day is distinct from v_day and asari_arm.production_allowed(p.key,'argos') order by (p.key='remaep') desc,p.key loop
 any_work:=true;v_rows:='[]'::jsonb;
 for a in select x.agent,x.kind from (values (1,'regulus','coordinate'),(2,'atlas','research_plan'),(3,'orion','qualification_rules'),(4,'hermes','draft_only'),(5,'iris','followup_review'),(6,'midas','quote_preview'),(7,'argos','audit_summary')) x(ord,agent,kind) join asari_arm.agents ag on ag.key=x.agent and ag.enabled and ag.handler_ready join asari_arm.project_agents pa on pa.agent_key=x.agent and pa.project_key=pr.key and pa.enabled and pa.daily_task_limit=1 where asari_arm.production_allowed(pr.key,x.agent) order by x.ord loop
 if a.agent not in ('regulus','argos') then
 d:=asari_arm.executive_dispatch(pr.key,a.agent);
 if not exists(select 1 from asari_arm.agents ag join asari_arm.project_agents pa on pa.agent_key=ag.key where ag.key='regulus' and ag.enabled and ag.handler_ready and pa.project_key=pr.key and pa.enabled) or d->>'run' is distinct from 'true' then
 v_rows:=v_rows||jsonb_build_array(jsonb_build_object('project',pr.key,'agent',a.agent,'state','skipped','reason',d->>'reason'));continue;end if;
 end if;
 k:=md5('asari-arm:'||pr.key||':'||v_day::text||':'||a.agent)::uuid;
 j:=asari_arm.enqueue(pr.key,a.agent,a.kind,k);
 select status into v_status from asari_arm.jobs where id=j;
 if v_status='pending' then v:=asari_arm.run_one();else v:=jsonb_build_object('state',v_status,'job_id',j);end if;
 v_rows:=v_rows||jsonb_build_array(jsonb_build_object('project',pr.key,'agent',a.agent,'job_id',j,'state',v->>'state'));
 if v->>'state' is distinct from 'completed' or v->>'job_id' is distinct from j::text then failed:=true;exit;end if;
 end loop;
 v:=jsonb_build_object('state',case when failed then 'attention' when jsonb_array_length(v_rows)=0 then 'no_agents' else 'completed' end,'jobs',v_rows,'day_utc',v_day);
 update asari_arm.production_cycles set last_day=v_day,last_at=clock_timestamp(),last_result=v where project_key=pr.key;
 all_rows:=all_rows||v_rows;
 if failed then exit;end if;
 end loop;
 if not any_work then return jsonb_build_object('state','already_ran');end if;
 v:=jsonb_build_object('state',case when failed then 'attention' when jsonb_array_length(all_rows)=0 then 'no_agents' else 'completed' end,'jobs',all_rows,'day_utc',v_day);
 update asari_arm.pilot set last_cycle_date=v_day,last_cycle_at=clock_timestamp(),last_result=v where singleton;
 return v;
end $$;
revoke all on function asari_arm.pilot_tick() from public,anon,authenticated,service_role;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.pilot_operator(text,jsonb)'::regprocedure) into src;
if strpos(src,'where key<>''remaep'' and enabled')=0 then raise exception 'Unexpected pilot operator';end if;
src:=replace(src,'where key<>''remaep'' and enabled','where enabled and not asari_arm.production_allowed(key,''argos'')');
src:=replace(src,'REMAEP; reglas internas sin búsqueda web ni envíos','REMAEP comercial interno; RENMCYCF local, REMTYO, InstructorMap y White Label en supervisión; sin búsqueda web ni envíos');
src:=replace(src,'Cada 6 horas; máximo un ciclo por día UTC','Cada 6 horas; máximo un ciclo por proyecto por día UTC; hasta 14 tareas diarias');
execute src;
end $$;
create table asari_arm.external_metric_snapshots(
 project_key text not null references asari_arm.projects(key),source_ref text not null,metric_key text not null,metric_value bigint not null check(metric_value>=0),period_start timestamptz,observed_at timestamptz not null default now(),primary key(project_key,source_ref,metric_key)
);
alter table asari_arm.external_metric_snapshots enable row level security;
revoke all on asari_arm.external_metric_snapshots from public,anon,authenticated;
insert into asari_arm.external_metric_snapshots(project_key,source_ref,metric_key,metric_value,period_start) values
('renmcycf','RENMCYCF independiente / solicitudes','applications_month',0,date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires'),
('relam','RENMCYCF independiente / acreditaciones RELAM','applications_month',0,date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires');
update asari_arm.projects set connector_note='Backend confirmado: acreditaciones RELAM en RENMCYCF independiente. Lectura puntual agregada disponible; sincronización permanente pendiente.' where key='relam';
update asari_arm.projects set connector_note='Tenant White Label local; base RENMCYCF independiente confirmada, con lectura puntual agregada separada.' where key='renmcycf';
create function asari_arm.production_status() returns jsonb language plpgsql stable security invoker set search_path='' as $$
begin
 return jsonb_build_object('projects',(select coalesce(jsonb_agg(to_jsonb(x) order by x.key),'[]'::jsonb) from (select p.key,p.name,p.connector_state,p.connector_note,p.enabled,case when p.key='remaep' then 'commercial_internal' when p.key in ('renmcycf','remtyo','instructormap','white-label') then 'supervision' when p.key='relam' then 'snapshot_only' else 'blocked' end as mode,c.last_at,c.last_result,(select count(*) from asari_arm.project_agents pa join asari_arm.agents a on a.key=pa.agent_key where pa.project_key=p.key and pa.enabled and a.enabled and p.enabled and asari_arm.production_allowed(p.key,pa.agent_key)) as assigned from asari_arm.projects p left join asari_arm.production_cycles c on c.project_key=p.key) x),'external_snapshots',(select coalesce(jsonb_agg(to_jsonb(x) order by x.project_key),'[]'::jsonb) from asari_arm.external_metric_snapshots x),'policy',(select to_jsonb(p) from asari_arm.policy p where singleton),'expiry',(select expires_at from asari_arm.pilot where singleton),'research_safe',asari_arm.research_network_safe(),'research_active',exists(select 1 from cron.job where jobname='asari-arm-research-request' and active),'scheduler_active',exists(select 1 from cron.job where jobname='asari-arm-pilot' and active),'actual_billed_cost',null,'outbound_ready',false);
end $$;
revoke all on function asari_arm.production_status() from public,anon,authenticated;
create function asari_arm.production_operator() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 return asari_arm.production_status();
end $$;
revoke all on function asari_arm.production_operator() from public,anon;
grant execute on function asari_arm.production_operator() to authenticated;
create function public.asari_arm_production() returns jsonb language sql security invoker set search_path='' as $$select asari_arm.production_operator();$$;
revoke all on function public.asari_arm_production() from public,anon;
grant execute on function public.asari_arm_production() to authenticated;
-- Disable only research schedules owned by ARM while networking is blocked.
select cron.alter_job(job_id:=jobid,active:=false) from cron.job where jobname in ('asari-arm-research-request','asari-arm-research-collect');
-- Local supervision only, no reactivation or authorization of external connectors.
update asari_arm.projects p set enabled=true where p.key in ('renmcycf','remtyo','instructormap','white-label') and asari_arm.production_allowed(p.key,'argos');
update asari_arm.project_agents pa set enabled=true,daily_task_limit=1 where pa.project_key in ('renmcycf','remtyo','instructormap','white-label') and asari_arm.production_allowed(pa.project_key,pa.agent_key);
insert into asari_arm.audit(event,details) values('policy_changed',jsonb_build_object('action','production_local_expansion','scope','local_supervision','external_messages',false));
