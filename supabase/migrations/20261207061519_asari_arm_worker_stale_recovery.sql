do $$ declare src text;begin
select pg_get_functiondef('asari_arm.worker_internal(text,jsonb)'::regprocedure) into src;
if strpos(src,'if p_op=''reserve'' then')=0 then raise exception 'Unexpected worker';end if;
src:=replace(src,'if p_op=''reserve'' then','if p_op=''reserve'' then
 update asari_arm.research_runs r set status=''failed'',finished_at=now(),reason=''Ejecución interrumpida'' where status=''pending'' and exists(select 1 from asari_arm.worker_runs w0 where w0.research_id=r.id and w0.status=''running'' and w0.started_at<now()-interval ''10 minutes'');
 update asari_arm.worker_runs set status=''failed'',finished_at=now(),metrics_state=''failed'',research_state=case when research_id is not null then ''failed'' else ''not_due'' end where status=''running'' and started_at<now()-interval ''10 minutes'';');
execute src;
end $$;
