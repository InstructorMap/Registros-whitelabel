do $migration$
declare src text; needle text:='elsif p_op in (''consent'',''finish'',''reset'') then';
begin
 select pg_get_functiondef('public.asari_arm_iris_telegram_session(text,text,text,bigint,jsonb)'::regprocedure) into src;
 if strpos(src,needle)=0 then raise exception 'Unexpected session function';end if;
 execute replace(src,needle,$branch$elsif p_op='authorize' then
  return jsonb_build_object('state',case when exists(select 1 from asari_arm.iris_telegram_sessions where project_key=p_project and chat_hash=p_chat_hash and last_update=p_update and expires_at>now()) then 'ready' else 'stale' end);
 elsif p_op in ('consent','finish','reset') then$branch$);
end $migration$;
