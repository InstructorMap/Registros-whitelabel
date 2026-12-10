do $$ declare s text; begin
select pg_get_functiondef('public.asari_arm_iris_web_visitor(text,text,jsonb)'::regprocedure) into s;
if strpos(s,'delete from asari_arm.iris_web_threads where project_key=p_project and token_hash=h;')=0 then raise exception 'Unexpected definition';end if;
s:=replace(s,'delete from asari_arm.iris_web_threads where project_key=p_project and token_hash=h;','update asari_arm.iris_web_threads set messages=''[]''::jsonb,status=''closed'',updated_at=clock_timestamp() where project_key=p_project and token_hash=h;');
execute s;
select pg_get_functiondef('asari_arm.iris_web_operator(text,text,jsonb)'::regprocedure) into s;
if strpos(s,'where project_key=p_project and expires_at>now() order by updated_at desc limit 100')=0 then raise exception 'Unexpected definition';end if;
s:=replace(s,'where project_key=p_project and expires_at>now() order by updated_at desc limit 100','where project_key=p_project and expires_at>now() and jsonb_array_length(messages)>0 order by updated_at desc limit 100');
execute s;
end $$;
