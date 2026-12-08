create function asari_arm.remaep_commercial_tick() returns jsonb
language plpgsql security invoker set search_path='' as $$
declare d date:=(now() at time zone 'UTC')::date; stage record; j uuid; v jsonb; rows jsonb:='[]'::jsonb; prior text; failed boolean:=false; did_work boolean:=false; code text;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 if not asari_arm.research_allowed() then return jsonb_build_object('state','paused_or_expired');end if;
 if exists(select 1 from asari_arm.jobs where status in ('pending','running')) then return jsonb_build_object('state','queue_not_empty');end if;
 for stage in select * from (values (1,'regulus','coordinate'),(2,'atlas','research_plan'),(3,'orion','qualification_rules'),(4,'hermes','draft_only'),(5,'iris','followup_review'),(6,'midas','quote_preview'),(7,'argos','audit_summary')) s(ord,agent,kind) order by ord loop
 j:=null;prior:=null;
 if not exists(select 1 from asari_arm.agents ag join asari_arm.project_agents pa on pa.agent_key=ag.key where ag.key=stage.agent and ag.enabled and ag.handler_ready and pa.project_key='remaep' and pa.enabled and pa.daily_task_limit>0) or not asari_arm.production_allowed('remaep',stage.agent) then
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','disabled'));failed:=true;continue;
 end if;
 if failed and stage.agent<>'argos' then rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','skipped','reason','Dependencia pendiente o fallida'));continue;end if;
 select id,status into j,prior from asari_arm.jobs where project_key='remaep' and agent_key=stage.agent and created_at>=d::timestamp at time zone 'UTC' order by created_at desc limit 1;
 if j is not null then
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'job_id',j,'state',prior,'reused',true));
 if prior<>'completed' then failed:=true;end if;continue;
 end if;
 begin
 j:=asari_arm.enqueue('remaep',stage.agent,stage.kind,md5('asari-arm:remaep:'||d::text||':'||stage.agent)::uuid);
 v:=asari_arm.run_one();did_work:=true;
 if v->>'job_id' is distinct from j::text or v->>'state' is distinct from 'completed' then
 failed:=true;
 end if;
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'job_id',j,'state',coalesce(v->>'state','unknown')));
 exception when others then
 get stacked diagnostics code=returned_sqlstate;
 failed:=true;
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','failed','error_code',code));
 end;
 end loop;
 v:=jsonb_build_object('state',case when failed then 'attention' when did_work then 'completed' else 'already_ran' end,'jobs',rows,'day_utc',d,'external_search',false,'messages_sent',0);
 update asari_arm.production_cycles set last_day=d,last_at=clock_timestamp(),last_result=v where project_key='remaep';
 return v;
end $$;
revoke all on function asari_arm.remaep_commercial_tick() from public,anon,authenticated,service_role;
do $migration$ declare src text; begin
 select pg_get_functiondef('asari_arm.pilot_tick()'::regprocedure) into src;
 if strpos(src,'where p.enabled and c.last_day is distinct from v_day')=0 then raise exception 'Unexpected pilot definition';end if;
 execute replace(src,'where p.enabled and c.last_day is distinct from v_day','where p.enabled and p.key<>''remaep'' and c.last_day is distinct from v_day');
end $migration$;
select cron.schedule('asari-arm-remaep-commercial','47 12,18 * * *','select asari_arm.remaep_commercial_tick();');

