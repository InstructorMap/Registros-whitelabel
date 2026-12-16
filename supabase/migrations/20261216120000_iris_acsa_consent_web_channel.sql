insert into asari_arm.iris_web_channels(project_key,enabled) values ('acsa',true);
alter table asari_arm.iris_web_threads add column consent_version text;
do $migration$
declare f text; before_text text; after_text text;
begin
f:=pg_get_functiondef('asari_arm.iris_web_available(text)'::regprocedure);
before_text:='select exists(select 1 from asari_arm.iris_web_channels';
after_text:='select exists(select 1 from asari_arm.iris_web_channels w join asari_arm.projects p on p.key=w.project_key join asari_arm.project_agents pa on pa.project_key=p.key join asari_arm.agents a on a.key=pa.agent_key where p_project=''acsa'' and p.key=''acsa'' and w.enabled and p.enabled and a.key=''iris'' and a.enabled and a.handler_ready and pa.enabled and exists(select from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0)) or exists(select 1 from asari_arm.iris_web_channels';
if strpos(f,before_text)=0 then raise exception 'availability changed';end if;
execute replace(f,before_text,after_text);
f:=pg_get_functiondef('asari_arm.iris_web_operator(text,text,jsonb)'::regprocedure);
before_text:='perform asari_arm.iris_summary(p_project);';
after_text:='if p_project=''acsa'' then if not asari_arm.iris_web_available(p_project) then raise exception ''Canal no habilitado'';end if;else perform asari_arm.iris_summary(p_project);end if;';
if strpos(f,before_text)=0 then raise exception 'operator changed';end if;
execute replace(f,before_text,after_text);
f:=pg_get_functiondef('public.asari_arm_iris_web_visitor(text,text,jsonb)'::regprocedure);
before_text:='insert into asari_arm.iris_web_threads(project_key,token_hash,topic) values(p_project,h,top)';
after_text:='insert into asari_arm.iris_web_threads(project_key,token_hash,topic,consent_version) values(p_project,h,top,case when p_project=''acsa'' then ''acsa-web-adult-v1'' end)';
if strpos(f,before_text)=0 then raise exception 'visitor changed';end if;
execute replace(f,before_text,after_text);
end $migration$;