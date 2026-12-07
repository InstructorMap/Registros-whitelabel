create schema asari_arm;
revoke all on schema asari_arm from public,anon,authenticated;
grant usage on schema asari_arm to service_role;
create table asari_arm.projects (
 key text primary key check(key ~ '^[a-z0-9-]{2,40}$'),
 name text not null, tenant_id uuid references public.saas_tenants(id),
 connector_kind text not null check(connector_kind in ('local_tenant','local_platform','external_pending')),
 enabled boolean not null default false,
 connector_state text not null default 'pending' check(connector_state in ('pending','verified','blocked')),
 created_at timestamptz not null default now(),
 check((connector_kind='local_tenant')=(tenant_id is not null))
);
create table asari_arm.agents (
 key text primary key, name text not null, purpose text not null, enabled boolean not null default false
);
create table asari_arm.project_agents (
 project_key text not null references asari_arm.projects(key),
 agent_key text not null references asari_arm.agents(key),
 enabled boolean not null default false, daily_task_limit integer not null default 10 check(daily_task_limit between 0 and 100),
 primary key(project_key,agent_key)
);
create table asari_arm.policy (
 singleton boolean primary key default true check(singleton),
 paused boolean not null default true,
 monthly_budget_microusd bigint not null default 0 check(monthly_budget_microusd=0),
 paid_services boolean not null default false check(not paid_services),
 outbound_messages boolean not null default false check(not outbound_messages),
 external_ai boolean not null default false check(not external_ai),
 updated_at timestamptz not null default now()
);
create table asari_arm.jobs (
 id uuid primary key default gen_random_uuid(), project_key text not null, agent_key text not null,
 task_kind text not null check(task_kind in ('research_plan','qualification_rules','draft_only','followup_review','quote_preview','audit_summary','coordinate')),
 status text not null default 'pending' check(status in ('pending','running','completed','failed','cancelled')),
 idempotency_key uuid not null, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 foreign key(project_key,agent_key) references asari_arm.project_agents(project_key,agent_key),
 unique(project_key,idempotency_key)
);
create table asari_arm.audit (
 id uuid primary key default gen_random_uuid(), project_key text references asari_arm.projects(key),
 agent_key text references asari_arm.agents(key), job_id uuid references asari_arm.jobs(id),
 event text not null check(event in ('queued','started','completed','failed','cancelled','policy_denied','policy_changed')),
 created_at timestamptz not null default now()
);
create index arm_jobs_queue on asari_arm.jobs(status,created_at);
create index arm_jobs_project_daily on asari_arm.jobs(project_key,agent_key,created_at);
create index arm_audit_project on asari_arm.audit(project_key,created_at desc);
insert into asari_arm.policy default values;
insert into asari_arm.projects(key,name,tenant_id,connector_kind) select slug,case slug when 'remaep' then 'REMAEP' when 'renmcycf' then 'RENMCYCF' when 'remtyo' then 'REMTYO' when 'instructormap' then 'InstructorMap' else slug end,id,'local_tenant' from public.saas_tenants where activo and slug in ('remaep','renmcycf','remtyo','instructormap');
insert into asari_arm.projects(key,name,connector_kind,connector_state) values ('white-label','Registros White Label','local_platform','pending'),('relam','RELAM','external_pending','pending'),('yuna-academy','Yuna Academy','external_pending','blocked');
insert into asari_arm.agents(key,name,purpose) values ('regulus','RÉGULUS','Coordinación'),('atlas','ATLAS','Prospección'),('orion','ORION','Calificación'),('hermes','HERMES','Borradores de comunicación'),('iris','IRIS','Seguimiento'),('midas','MIDAS','Propuestas'),('argos','ARGOS','Auditoría');
insert into asari_arm.project_agents(project_key,agent_key) select p.key,a.key from asari_arm.projects p cross join asari_arm.agents a;
alter table asari_arm.projects enable row level security;
alter table asari_arm.agents enable row level security;
alter table asari_arm.project_agents enable row level security;
alter table asari_arm.policy enable row level security;
alter table asari_arm.jobs enable row level security;
alter table asari_arm.audit enable row level security;
revoke all on all tables in schema asari_arm from public,anon,authenticated;
grant select on all tables in schema asari_arm to service_role;
create function asari_arm.enqueue(p_project text,p_agent text,p_kind text,p_key uuid) returns uuid language plpgsql security invoker set search_path='' as $$
declare j uuid; max_tasks integer; allowed_kind text;
begin
 if p_key is null then raise exception 'Idempotency key required' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended('arm:'||coalesce(p_project,'')||':'||coalesce(p_agent,''),0));
 if not exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) then raise exception 'ARM paused' using errcode='42501'; end if;
 select pa.daily_task_limit into max_tasks from asari_arm.project_agents pa join asari_arm.projects p on p.key=pa.project_key join asari_arm.agents a on a.key=pa.agent_key where pa.project_key=p_project and pa.agent_key=p_agent and pa.enabled and a.enabled and p.enabled and p.connector_state='verified';
 if not found then raise exception 'Project or agent disabled' using errcode='42501'; end if;
 allowed_kind:=case p_agent when 'regulus' then 'coordinate' when 'atlas' then 'research_plan' when 'orion' then 'qualification_rules' when 'hermes' then 'draft_only' when 'iris' then 'followup_review' when 'midas' then 'quote_preview' when 'argos' then 'audit_summary' end;
 if p_kind is distinct from allowed_kind then raise exception 'Task not permitted' using errcode='42501'; end if;
 select id into j from asari_arm.jobs where project_key=p_project and idempotency_key=p_key and agent_key=p_agent and task_kind=p_kind;
 if found then return j; end if;
 if (select count(*) from asari_arm.jobs where project_key=p_project and agent_key=p_agent and created_at>=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC')>=max_tasks then raise exception 'Daily task limit' using errcode='42501'; end if;
 insert into asari_arm.jobs(project_key,agent_key,task_kind,idempotency_key) values(p_project,p_agent,p_kind,p_key) returning id into j;
 insert into asari_arm.audit(project_key,agent_key,job_id,event) values(p_project,p_agent,j,'queued');
 return j;
end $$;
revoke all on function asari_arm.enqueue(text,text,text,uuid) from public,anon,authenticated;
grant execute on function asari_arm.enqueue(text,text,text,uuid) to service_role;
grant insert on asari_arm.jobs,asari_arm.audit to service_role;
