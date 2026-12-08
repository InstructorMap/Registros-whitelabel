do $migration$ declare src text; begin
select pg_get_functiondef('asari_arm.orion_operator(text,text,jsonb)'::regprocedure) into src;
if strpos(src,'a.assessed_at from asari_arm.atlas_candidates')=0 or strpos(src,'insert into asari_arm.audit(project_key,agent_key,event,actor_id,details)')=0 then raise exception 'Unexpected Orion operator';end if;
src:=replace(src,'a.assessed_at from asari_arm.atlas_candidates','a.assessed_at,m.segment,m.need_state,m.active_training_url,m.training_observed_on,m.recurring_certificates_url,m.commercial_channel_url from asari_arm.atlas_candidates');
src:=replace(src,'where c.project_key=p_project and c.state<>''dismissed'' order by a.score','left join asari_arm.atlas_market_profiles m on m.project_key=c.project_key and m.candidate_id=c.id and p_project=''remaep'' where c.project_key=p_project and c.state<>''dismissed'' order by a.score');
src:=replace(src,'insert into asari_arm.audit(project_key,agent_key,event,actor_id,details)','if p_project=''remaep'' and jsonb_typeof(p_payload->''market_profile'')=''object'' then
 insert into asari_arm.atlas_market_profiles(project_key,candidate_id,segment,need_state,evidence_url,evidence_note,active_training_url,training_observed_on,recurring_certificates_url,commercial_channel_url)
 values(p_project,v_id,coalesce(p_payload->''market_profile''->>''segment'',''unknown''),case when v_tech=''digital_confirmed'' then ''digital_present'' when v_tech=''manual_confirmed'' then ''confirmed'' else ''unknown'' end,v_url,left(v_note,350),nullif(trim(p_payload->''market_profile''->>''active_training_url''),''''),nullif(p_payload->''market_profile''->>''training_observed_on'','''')::date,nullif(trim(p_payload->''market_profile''->>''recurring_certificates_url''),''''),nullif(trim(p_payload->''market_profile''->>''commercial_channel_url''),''''))
 on conflict(project_key,candidate_id) do update set segment=excluded.segment,need_state=excluded.need_state,evidence_url=excluded.evidence_url,evidence_note=excluded.evidence_note,active_training_url=excluded.active_training_url,training_observed_on=excluded.training_observed_on,recurring_certificates_url=excluded.recurring_certificates_url,commercial_channel_url=excluded.commercial_channel_url,observed_at=clock_timestamp();
 end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details)');
execute src;
select pg_get_functiondef('asari_arm.iris_review(text)'::regprocedure) into src;
src:=replace(src,'and (asari_arm.cross_gate(c.project_key,c.id)->>''allowed'')::boolean','and (p_project<>''remaep'' or (asari_arm.cross_gate(c.project_key,c.id)->>''allowed'')::boolean)');
execute src;
end $migration$;
alter table asari_arm.atlas_market_profiles add constraint atlas_market_training_pair check ((active_training_url is null)=(training_observed_on is null));

