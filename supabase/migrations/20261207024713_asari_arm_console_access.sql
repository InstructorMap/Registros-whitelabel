create table asari_arm.operators(
 user_id uuid primary key references auth.users(id) on delete cascade,
 request_id uuid not null unique default gen_random_uuid(),
 status text not null default 'pending' check(status in ('pending','active','revoked')),
 requested_at timestamptz not null default now()
);
alter table asari_arm.operators enable row level security;
revoke all on asari_arm.operators from public,anon,authenticated;
alter table asari_arm.projects add column monthly_lead_target integer not null default 0 check(monthly_lead_target between 0 and 10000), add column monthly_conversion_target integer not null default 0 check(monthly_conversion_target between 0 and 10000 and monthly_conversion_target<=monthly_lead_target);
alter table asari_arm.audit add column actor_id uuid, add column details jsonb not null default '{}'::jsonb;
grant usage on schema asari_arm to authenticated;
create function asari_arm.console(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); member asari_arm.operators%rowtype; k text; leads integer; conversions integer; result jsonb;
begin
 if u is null or not exists(select 1 from auth.sessions s where s.user_id=u and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now())) then raise exception 'Sesión inválida' using errcode='42501'; end if;
 select * into member from asari_arm.operators o where o.user_id=u;
 if p_op='access' then return jsonb_build_object('status',coalesce(member.status,'unregistered'),'request_id',member.request_id); end if;
 if p_op='request' then
  if member.user_id is null then
   if not exists(select 1 from public.renmcycf_roles r join public.saas_tenants t on t.id=r.tenant_id where r.user_id=u and r.activo and t.activo and r.rol in ('superadmin','director')) then raise exception 'Acceso denegado' using errcode='42501'; end if;
   insert into asari_arm.operators(user_id) values(u) on conflict(user_id) do nothing;
   select * into member from asari_arm.operators o where o.user_id=u;
  end if;
  return jsonb_build_object('status',member.status,'request_id',member.request_id);
 end if;
 if member.status is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501'; end if;
 if p_op='snapshot' then
  return jsonb_build_object('policy',(select to_jsonb(p) from asari_arm.policy p where singleton),
  'projects',(select coalesce(jsonb_agg(jsonb_build_object('key',p.key,'name',p.name,'enabled',p.enabled,'connector_state',p.connector_state,'monthly_lead_target',p.monthly_lead_target,'monthly_conversion_target',p.monthly_conversion_target) order by p.name),'[]'::jsonb) from asari_arm.projects p),
  'agents',(select coalesce(jsonb_agg(to_jsonb(a) order by a.key),'[]'::jsonb) from asari_arm.agents a),
  'assignments',(select coalesce(jsonb_agg(to_jsonb(pa) order by pa.project_key,pa.agent_key),'[]'::jsonb) from asari_arm.project_agents pa),
  'jobs',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) from (select id,project_key,agent_key,task_kind,status,created_at,updated_at from asari_arm.jobs order by created_at desc,id limit 100) x),
  'job_counts',(select coalesce(jsonb_object_agg(x.status,x.n),'{}'::jsonb) from (select status,count(*) n from asari_arm.jobs group by status) x),
  'audit',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) from (select id,project_key,agent_key,event,created_at,details from asari_arm.audit order by created_at desc,id limit 100) x));
 elsif p_op='pause' then
  perform pg_advisory_xact_lock(hashtextextended('asari-arm-policy',0));
  update asari_arm.policy set paused=true,updated_at=now() where singleton;
  insert into asari_arm.audit(event,actor_id,details) values('policy_changed',u,jsonb_build_object('paused',true));
  return jsonb_build_object('ok',true);
 elsif p_op='targets' then
  k:=p_payload->>'project'; leads:=(p_payload->>'leads')::integer; conversions:=(p_payload->>'conversions')::integer;
  if leads is null or conversions is null or leads not between 0 and 10000 or conversions not between 0 and leads then raise exception 'Objetivos inválidos' using errcode='22023'; end if;
  update asari_arm.projects set monthly_lead_target=leads,monthly_conversion_target=conversions where key=k;
  if not found then raise exception 'Proyecto inválido' using errcode='22023'; end if;
  insert into asari_arm.audit(project_key,event,actor_id,details) values(k,'policy_changed',u,jsonb_build_object('monthly_lead_target',leads,'monthly_conversion_target',conversions));
  return jsonb_build_object('ok',true);
 end if;
 raise exception 'Operación no disponible' using errcode='22023';
end $$;
revoke all on function asari_arm.console(text,jsonb) from public,anon;
grant execute on function asari_arm.console(text,jsonb) to authenticated;
create function public.asari_arm_console(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select asari_arm.console(p_op,p_payload); $$;
revoke all on function public.asari_arm_console(text,jsonb) from public,anon;
grant execute on function public.asari_arm_console(text,jsonb) to authenticated;
do $$ declare src text; begin select pg_get_functiondef('asari_arm.enqueue(text,text,text,uuid)'::regprocedure) into src; if strpos(src,'perform pg_advisory_xact_lock(hashtextextended(''arm:''')=0 then raise exception 'Unexpected queue function'; end if; execute replace(src,'perform pg_advisory_xact_lock(hashtextextended(''arm:''','perform pg_advisory_xact_lock_shared(hashtextextended(''asari-arm-policy'',0)); perform pg_advisory_xact_lock(hashtextextended(''arm:'''); end $$;
