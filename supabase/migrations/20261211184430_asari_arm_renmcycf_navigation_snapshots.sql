CREATE OR REPLACE FUNCTION asari_arm.worker_internal(p_op text, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare w asari_arm.worker_runs%rowtype; d date:=(now() at time zone 'UTC')::date; rid uuid; n int; m jsonb; period timestamptz; v1 bigint;v2 bigint; ms text; rs text; v_status int; now_period timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
begin
 perform pg_advisory_xact_lock(hashtextextended('asari-arm-policy',0));
 if p_op='reserve' then
 update asari_arm.research_runs r set status='failed',finished_at=now(),reason='Ejecución interrumpida' where status='pending' and exists(select 1 from asari_arm.worker_runs w0 where w0.research_id=r.id and w0.status='running' and w0.started_at<now()-interval '10 minutes');
 update asari_arm.worker_runs set status='failed',finished_at=now(),metrics_state='failed',research_state=case when research_id is not null then 'failed' else 'not_due' end where status='running' and started_at<now()-interval '10 minutes';
 if not asari_arm.worker_allowed() then return jsonb_build_object('state','paused');end if;
 if exists(select 1 from asari_arm.worker_runs where day_utc=d and (research_id is not null or status='running')) then return jsonb_build_object('state','already_ran');end if;
 -- Only one new directory request per 7 days; old pg_net jobs remain disabled.
 if asari_arm.research_allowed() and not exists(select 1 from asari_arm.research_runs where status='pending' or started_at>now()-interval '20 hours' and provider='overpass.private.coffee' and status='completed') and not exists(select 1 from asari_arm.worker_runs where research_id is not null and started_at>now()-interval '20 hours') then
 insert into asari_arm.research_runs(project_key,source,provider) values('remaep','osm_overpass','overpass.private.coffee') returning id into rid;
 end if;
 if rid is null and exists(select 1 from asari_arm.worker_runs where day_utc=d) then return jsonb_build_object('state','already_ran');end if;
 insert into asari_arm.worker_runs(day_utc,research_id,research_state) values(d,rid,case when rid is null then 'not_due' else 'reserved' end) on conflict(day_utc) do update set research_id=excluded.research_id,research_state=excluded.research_state,status='running',started_at=now(),finished_at=null returning * into w;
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
 if jsonb_typeof(m->'renmcycf_navigation')='object' then
  begin
   if not exists(select 1 from asari_arm.projects where key='renmcycf' and enabled and connector_state='verified') then raise exception 'RENMCYCF connector disabled'; end if;
   if jsonb_typeof(m->'renmcycf_navigation'->'sessions_month') is distinct from 'number' or (m->'renmcycf_navigation'->>'sessions_month')::numeric < 0 or (m->'renmcycf_navigation'->>'sessions_month')::numeric > 1000000000000000 or trunc((m->'renmcycf_navigation'->>'sessions_month')::numeric) <> (m->'renmcycf_navigation'->>'sessions_month')::numeric or jsonb_typeof(m->'renmcycf_navigation'->'events_month') is distinct from 'number' or (m->'renmcycf_navigation'->>'events_month')::numeric < 0 or (m->'renmcycf_navigation'->>'events_month')::numeric > 1000000000000000 or trunc((m->'renmcycf_navigation'->>'events_month')::numeric) <> (m->'renmcycf_navigation'->>'events_month')::numeric or jsonb_typeof(m->'renmcycf_navigation'->'clicks_month') is distinct from 'number' or (m->'renmcycf_navigation'->>'clicks_month')::numeric < 0 or (m->'renmcycf_navigation'->>'clicks_month')::numeric > 1000000000000000 or trunc((m->'renmcycf_navigation'->>'clicks_month')::numeric) <> (m->'renmcycf_navigation'->>'clicks_month')::numeric or jsonb_typeof(m->'renmcycf_navigation'->'heat_clicks_month') is distinct from 'number' or (m->'renmcycf_navigation'->>'heat_clicks_month')::numeric < 0 or (m->'renmcycf_navigation'->>'heat_clicks_month')::numeric > 1000000000000000 or trunc((m->'renmcycf_navigation'->>'heat_clicks_month')::numeric) <> (m->'renmcycf_navigation'->>'heat_clicks_month')::numeric or jsonb_typeof(m->'renmcycf_navigation'->'registry_entries_month') is distinct from 'number' or (m->'renmcycf_navigation'->>'registry_entries_month')::numeric < 0 or (m->'renmcycf_navigation'->>'registry_entries_month')::numeric > 1000000000000000 or trunc((m->'renmcycf_navigation'->>'registry_entries_month')::numeric) <> (m->'renmcycf_navigation'->>'registry_entries_month')::numeric then raise exception 'Invalid navigation metrics';end if;
   if (m->'renmcycf_navigation'->>'heat_clicks_month')::bigint>(m->'renmcycf_navigation'->>'clicks_month')::bigint or (m->'renmcycf_navigation'->>'clicks_month')::bigint>(m->'renmcycf_navigation'->>'events_month')::bigint or (m->'renmcycf_navigation'->>'sessions_month')::bigint>(m->'renmcycf_navigation'->>'events_month')::bigint then raise exception 'Inconsistent navigation metrics';end if;
   insert into asari_arm.external_metric_snapshots(project_key,source_ref,metric_key,metric_value,period_start,observed_at) values ('renmcycf','RENMCYCF independiente / navegación consentida y altas','sessions_month',(m->'renmcycf_navigation'->>'sessions_month')::bigint,period,now()),
('renmcycf','RENMCYCF independiente / navegación consentida y altas','events_month',(m->'renmcycf_navigation'->>'events_month')::bigint,period,now()),
('renmcycf','RENMCYCF independiente / navegación consentida y altas','clicks_month',(m->'renmcycf_navigation'->>'clicks_month')::bigint,period,now()),
('renmcycf','RENMCYCF independiente / navegación consentida y altas','heat_clicks_month',(m->'renmcycf_navigation'->>'heat_clicks_month')::bigint,period,now()),
('renmcycf','RENMCYCF independiente / navegación consentida y altas','registry_entries_month',(m->'renmcycf_navigation'->>'registry_entries_month')::bigint,period,now())
   on conflict(project_key,source_ref,metric_key) do update set metric_value=excluded.metric_value,period_start=excluded.period_start,observed_at=excluded.observed_at;
  exception when others then null;
  end;
 end if;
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
 update asari_arm.research_runs set http_status=200,provider=case when p_payload->>'research_provider'='overpass-api.de' then 'overpass-api.de' else 'overpass.private.coffee' end where id=w.research_id;
 perform asari_arm.orion_evaluate('remaep');
 rs:='completed';
 exception when others then
 update asari_arm.research_runs set status='failed',http_status=v_status,finished_at=now(),reason=case when p_payload->>'research_error' in ('timeout','network_or_read_error','invalid_json','invalid_content_type','invalid_directory_payload','upstream_http','response_limit') then p_payload->>'research_error' else 'Proveedor no disponible o formato inválido' end where id=w.research_id and status='pending';rs:='failed';
 end;
 end if;
 end if;
 update asari_arm.worker_runs set status=case when ms='completed' and rs in ('completed','not_due') then 'completed' when ms='completed' or rs='completed' then 'partial' else 'failed' end,metrics_state=ms,research_state=rs,finished_at=now() where run_id=w.run_id returning * into w;
 return jsonb_build_object('state',w.status,'metrics',ms,'research',rs,'new_findings',coalesce(n,0));
 end if;raise exception 'Operation invalid' using errcode='22023';
end $function$;