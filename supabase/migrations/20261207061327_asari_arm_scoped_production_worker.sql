create table asari_arm.worker_runs (
 day_utc date primary key,run_id uuid not null default gen_random_uuid() unique,started_at timestamptz not null default now(),finished_at timestamptz,
 status text not null default 'running' check(status in ('running','completed','partial','failed','discarded')),research_id uuid references asari_arm.research_runs(id),metrics_state text not null default 'pending',research_state text not null default 'not_due'
);
alter table asari_arm.worker_runs enable row level security;
revoke all on asari_arm.worker_runs from public,anon,authenticated;
create function asari_arm.worker_allowed() returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) and exists(select 1 from asari_arm.pilot where singleton and expires_at>now()) and exists(select 1 from asari_arm.projects p join asari_arm.project_agents pa on pa.project_key=p.key and pa.agent_key='argos' and pa.enabled join asari_arm.agents a on a.key='argos' and a.enabled and a.handler_ready where p.key='renmcycf' and p.enabled and p.connector_state='verified');
$$;
revoke all on function asari_arm.worker_allowed() from public,anon,authenticated;
create function public.asari_arm_worker(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security invoker set search_path='' as $$
declare w asari_arm.worker_runs%rowtype; d date:=(now() at time zone 'UTC')::date; rid uuid; n int; m jsonb; period timestamptz; v1 bigint;v2 bigint; ms text; rs text; v_status int; now_period timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
begin
 if current_user<>'service_role' then raise exception 'Server only' using errcode='42501';end if;
 -- Invoker wrapper delegates to a private definer, which is also server-only.
 return asari_arm.worker_internal(p_op,p_payload);
end $$;
create function asari_arm.worker_internal(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare w asari_arm.worker_runs%rowtype; d date:=(now() at time zone 'UTC')::date; rid uuid; n int; m jsonb; period timestamptz; v1 bigint;v2 bigint; ms text; rs text; v_status int; now_period timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
begin
 perform pg_advisory_xact_lock(hashtextextended('asari-arm-policy',0));
 if p_op='reserve' then
 if not asari_arm.worker_allowed() then return jsonb_build_object('state','paused');end if;
 if exists(select 1 from asari_arm.worker_runs where day_utc=d) then return jsonb_build_object('state','already_ran');end if;
 -- Only one new directory request per 7 days; old pg_net jobs remain disabled.
 if asari_arm.research_allowed() and not exists(select 1 from asari_arm.research_runs where status='pending' or started_at>now()-interval '7 days' and provider='overpass.private.coffee' and status='completed') and not exists(select 1 from asari_arm.worker_runs where research_id is not null and started_at>now()-interval '7 days') then
 insert into asari_arm.research_runs(project_key,source,provider) values('remaep','osm_overpass','overpass.private.coffee') returning id into rid;
 end if;
 insert into asari_arm.worker_runs(day_utc,research_id,research_state) values(d,rid,case when rid is null then 'not_due' else 'reserved' end) returning * into w;
 return jsonb_build_object('state','reserved','run_id',w.run_id,'research',rid is not null);
 elsif p_op='finish' then
 select * into w from asari_arm.worker_runs where run_id=(p_payload->>'run_id')::uuid and status='running' for update;
 if not found then raise exception 'Run unavailable' using errcode='22023';end if;
 if not asari_arm.worker_allowed() or w.started_at<now()-interval '10 minutes' then
 update asari_arm.research_runs set status='discarded',finished_at=now(),reason='Operación suspendida o vencida' where id=w.research_id and status='pending';
 update asari_arm.worker_runs set status='discarded',finished_at=now(),metrics_state='discarded',research_state='discarded' where run_id=w.run_id;
 return jsonb_build_object('state','discarded');end if;
 ms:='failed';rs:=w.research_state;m:=p_payload->'metrics';
 if jsonb_typeof(m)='object' then
 begin
 period:=(m->>'period_start')::timestamptz;v1:=(m->>'renmcycf')::bigint;v2:=(m->>'relam')::bigint;
 if period is distinct from now_period or v1 is null or v2 is null or v1<0 or v2<0 then raise exception 'Invalid aggregate';end if;
 insert into asari_arm.external_metric_snapshots(project_key,source_ref,metric_key,metric_value,period_start,observed_at) values
 ('renmcycf','RENMCYCF independiente / solicitudes','applications_month',v1,period,now()),
 ('relam','RENMCYCF independiente / acreditaciones RELAM','applications_month',v2,period,now())
 on conflict(project_key,source_ref,metric_key) do update set metric_value=excluded.metric_value,period_start=excluded.period_start,observed_at=excluded.observed_at;
 ms:='completed';
 exception when others then ms:='failed';end;
 end if;
 if w.research_id is not null then
 if not asari_arm.research_allowed() then update asari_arm.research_runs set status='discarded',finished_at=now(),reason='Piloto ATLAS suspendido' where id=w.research_id;rs:='discarded';
 else
 begin
 v_status:=nullif(p_payload->>'research_http','')::int;
 if v_status is distinct from 200 or jsonb_typeof(p_payload->'research_data') is distinct from 'object' or octet_length((p_payload->'research_data')::text)>80000 then raise exception 'Invalid response';end if;
 n:=asari_arm.research_ingest(w.research_id,p_payload->'research_data');
 update asari_arm.research_runs set http_status=200 where id=w.research_id;
 rs:='completed';
 exception when others then
 update asari_arm.research_runs set status='failed',http_status=v_status,finished_at=now(),reason='Proveedor no disponible o formato inválido' where id=w.research_id and status='pending';rs:='failed';
 end;
 end if;
 end if;
 update asari_arm.worker_runs set status=case when ms='completed' and rs in ('completed','not_due') then 'completed' when ms='completed' or rs='completed' then 'partial' else 'failed' end,metrics_state=ms,research_state=rs,finished_at=now() where run_id=w.run_id returning * into w;
 return jsonb_build_object('state',w.status,'metrics',ms,'research',rs,'new_findings',coalesce(n,0));
 end if;raise exception 'Operation invalid' using errcode='22023';
end $$;
revoke all on function asari_arm.worker_internal(text,jsonb) from public,anon,authenticated;
grant execute on function asari_arm.worker_internal(text,jsonb) to service_role;
grant usage on schema asari_arm to service_role;
revoke all on function public.asari_arm_worker(text,jsonb) from public,anon,authenticated;
grant execute on function public.asari_arm_worker(text,jsonb) to service_role;
-- Status is metadata only; existing public operator gate remains in place.
do $$ declare src text;begin
 select pg_get_functiondef('asari_arm.production_status()'::regprocedure) into src;
 if strpos(src,'''outbound_ready'',false')=0 then raise exception 'Unexpected status';end if;
 execute replace(src,'''outbound_ready'',false','''outbound_ready'',false,''worker_runs'',(select coalesce(jsonb_agg(to_jsonb(x) order by x.day_utc desc),''[]''::jsonb) from (select day_utc,started_at,finished_at,status,metrics_state,research_state from asari_arm.worker_runs order by day_utc desc limit 7) x)');
end $$;
