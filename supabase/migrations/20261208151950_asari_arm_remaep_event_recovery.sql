-- Internal, zero-cost REMAEP processing only. Preserve existing external quotas and pilot expiry.
update asari_arm.project_agents set daily_task_limit=3
where project_key='remaep' and enabled and daily_task_limit=1
and agent_key in ('regulus','atlas','orion','hermes','iris','midas','argos');
create or replace function asari_arm.remaep_commercial_tick() returns jsonb
language plpgsql security invoker set search_path='' as $$
declare d date:=(now() at time zone 'UTC')::date; stage record; j uuid; v jsonb; rows jsonb:='[]'::jsonb;
 prior text; failed boolean:=false; did_work boolean:=false; code text; n int; cap int;
 last_argos timestamptz; new_work boolean; signals jsonb; last_state text; run_key uuid:=gen_random_uuid();
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 if not asari_arm.research_allowed() then return jsonb_build_object('state','paused_or_expired');end if;
 if exists(select 1 from asari_arm.jobs where status in ('pending','running')) then return jsonb_build_object('state','queue_not_empty');end if;
 select max(finished_at) into last_argos from asari_arm.jobs where project_key='remaep' and agent_key='argos' and status='completed' and created_at>=d::timestamp at time zone 'UTC';
 select last_result->>'state' into last_state from asari_arm.production_cycles where project_key='remaep';
 signals:=asari_arm.executive_signals('remaep');
 new_work:= last_argos is null or last_state='attention'
 or exists(select 1 from asari_arm.atlas_sources where project_key='remaep' and reviewed_at>last_argos)
 or exists(select 1 from asari_arm.orion_evidence where project_key='remaep' and reviewed_at>last_argos)
 or exists(select 1 from asari_arm.iris_followups where project_key='remaep' and status='replied' and updated_at>last_argos)
 or coalesce((signals->>'sources_pending')::int,0)+coalesce((signals->>'scores_pending')::int,0)+coalesce((signals->>'drafts_missing')::int,0)+coalesce((signals->>'followups_missing')::int,0)>0
 or asari_arm.midas_ready('remaep')>0;
 if not coalesce(new_work,true) then return jsonb_build_object('state','idle','reason','No new actionable work','messages_sent',0);end if;
 for stage in select * from (values (1,'regulus','coordinate'),(2,'atlas','research_plan'),(3,'orion','qualification_rules'),(4,'hermes','draft_only'),(5,'iris','followup_review'),(6,'midas','quote_preview'),(7,'argos','audit_summary')) s(ord,agent,kind) order by ord loop
 j:=null;prior:=null;cap:=null;
 select pa.daily_task_limit into cap from asari_arm.agents ag join asari_arm.project_agents pa on pa.agent_key=ag.key where ag.key=stage.agent and ag.enabled and ag.handler_ready and pa.project_key='remaep' and pa.enabled and pa.daily_task_limit>0;
 if cap is null or not asari_arm.production_allowed('remaep',stage.agent) then
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','disabled'));failed:=true;continue;
 end if;
 if failed and stage.agent<>'argos' then rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','skipped','reason','Dependencia pendiente o fallida'));continue;end if;
 select count(*) into n from asari_arm.jobs where project_key='remaep' and agent_key=stage.agent and created_at>=d::timestamp at time zone 'UTC';
 if n>=least(cap,3) then rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','daily_limit'));failed:=true;continue;end if;
 begin
 j:=asari_arm.enqueue('remaep',stage.agent,stage.kind,md5(run_key::text||':'||stage.agent)::uuid);
 v:=asari_arm.run_one();did_work:=true;
 if v->>'job_id' is distinct from j::text or v->>'state' is distinct from 'completed' then failed:=true;end if;
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'job_id',j,'state',coalesce(v->>'state','unknown')));
 exception when others then
 get stacked diagnostics code=returned_sqlstate;failed:=true;
 rows:=rows||jsonb_build_array(jsonb_build_object('project','remaep','agent',stage.agent,'state','failed','error_code',code));
 end;
 end loop;
 v:=jsonb_build_object('state',case when failed then 'attention' when did_work then 'completed' else 'idle' end,'cycle_id',run_key,'jobs',rows,'day_utc',d,'external_search',false,'messages_sent',0);
 update asari_arm.production_cycles set last_day=d,last_at=clock_timestamp(),last_result=v where project_key='remaep';
 return v;
end $$;
revoke all on function asari_arm.remaep_commercial_tick() from public,anon,authenticated,service_role;
-- One hourly check, no external calls. Existing name updates the scheduled job.
select cron.schedule('asari-arm-remaep-commercial','47 * * * *','select asari_arm.remaep_commercial_tick();');

