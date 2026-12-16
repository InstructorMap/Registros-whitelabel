begin;
create temp table test_jobs(like asari_arm.jobs including defaults);
create temp table test_audit(like asari_arm.audit including defaults);
create temp table test_events(like public.academic_site_events including defaults);
do $test$
declare src text:=pg_get_functiondef('asari_arm.academic_cycle(text)'::regprocedure);
begin
src:=replace(src,'FUNCTION asari_arm.academic_cycle(','FUNCTION pg_temp.test_cycle(');
if strpos(src,'FUNCTION pg_temp.test_cycle(')=0 then raise exception 'unexpected definition';end if;
execute replace(replace(replace(src,'asari_arm.jobs','pg_temp.test_jobs'),'asari_arm.audit','pg_temp.test_audit'),'public.academic_site_events','pg_temp.test_events');
end $test$;
do $t$
declare a jsonb:=pg_temp.test_cycle('acsa');b jsonb:=pg_temp.test_cycle('acsa');
begin
if (select count(*) from jsonb_array_elements(a->'agents') x where x->>'state'='completed')<>7 or (select count(*) from jsonb_array_elements(b->'agents') x where x->>'state'='already_run')<>7 then raise exception 'cycle failed';end if;
end $t$;
select count(*) tasks,count(distinct agent_key) agents,(select count(*) from test_audit) audits, bool_or(result#>>'{operational,approved_plans}' is not null) midas_ok, bool_or(result->>'publication'='draft_only') hermes_ok from test_jobs;
rollback;