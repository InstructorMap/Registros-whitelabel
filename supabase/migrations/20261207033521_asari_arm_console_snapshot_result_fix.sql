do $$ declare src text; begin
select pg_get_functiondef('asari_arm.console(text,jsonb)'::regprocedure) into src;
if strpos(src,'started_at,finished_at,result from asari_arm.jobs')=0 then raise exception 'Unexpected console definition'; end if;
execute replace(src,'select id,project_key,agent_key,task_kind,status,created_at,updated_at,started_at,finished_at,result from asari_arm.jobs order by created_at desc,id limit 100','select j.id,j.project_key,j.agent_key,j.task_kind,j.status,j.created_at,j.updated_at,j.started_at,j.finished_at,j.result from asari_arm.jobs j order by j.created_at desc,j.id limit 100');
end $$;
