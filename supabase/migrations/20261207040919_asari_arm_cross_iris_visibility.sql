do $$ declare src text;begin
select pg_get_functiondef('asari_arm.iris_operator(text,text,jsonb)'::regprocedure) into src;
if strpos(src,'h.status as draft_status,')=0 then raise exception 'Unexpected IRIS list';end if;
execute replace(src,'h.status as draft_status,','h.status as draft_status,asari_arm.cross_gate(f0.project_key,f0.candidate_id) as cross_gate,');
end $$;
