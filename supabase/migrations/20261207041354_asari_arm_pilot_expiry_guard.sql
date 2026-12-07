do $$ declare src text;begin
select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
if strpos(src,'select x.* into j')=0 then raise exception 'Unexpected worker';end if;
execute replace(src,'select x.* into j','if not exists(select 1 from asari_arm.pilot where singleton and expires_at>now()) then return jsonb_build_object(''state'',''expired'');end if; select x.* into j');
select pg_get_functiondef('asari_arm.enqueue(text,text,text,uuid)'::regprocedure) into src;
if strpos(src,'select pa.daily_task_limit into max_tasks')=0 then raise exception 'Unexpected enqueue';end if;
execute replace(src,'select pa.daily_task_limit into max_tasks','if p_project<>''remaep'' or not exists(select 1 from asari_arm.pilot where singleton and expires_at>now()) then raise exception ''Piloto no autorizado'' using errcode=''42501'';end if; select pa.daily_task_limit into max_tasks');
end $$;
