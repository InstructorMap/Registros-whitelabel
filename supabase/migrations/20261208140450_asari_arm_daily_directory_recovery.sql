do $migration$ declare src text; begin
select pg_get_functiondef('asari_arm.worker_internal(text,jsonb)'::regprocedure) into src;
if strpos(src,'interval ''7 days''')=0 or strpos(src,'if exists(select 1 from asari_arm.worker_runs where day_utc=d)')=0 then raise exception 'Unexpected worker definition';end if;
src:=replace(src,'if exists(select 1 from asari_arm.worker_runs where day_utc=d) then return jsonb_build_object(''state'',''already_ran'');end if;', 'if exists(select 1 from asari_arm.worker_runs where day_utc=d and (research_id is not null or status=''running'')) then return jsonb_build_object(''state'',''already_ran'');end if;');
src:=replace(src,'interval ''7 days''','interval ''20 hours''');
src:=replace(src,'insert into asari_arm.worker_runs(day_utc,research_id,research_state) values(d,rid,case when rid is null then ''not_due'' else ''reserved'' end) returning * into w;', 'if rid is null and exists(select 1 from asari_arm.worker_runs where day_utc=d) then return jsonb_build_object(''state'',''already_ran'');end if;
 insert into asari_arm.worker_runs(day_utc,research_id,research_state) values(d,rid,case when rid is null then ''not_due'' else ''reserved'' end) on conflict(day_utc) do update set research_id=excluded.research_id,research_state=excluded.research_state,status=''running'',started_at=now(),finished_at=null returning * into w;');
src:=replace(src,'update asari_arm.research_runs set http_status=200 where id=w.research_id;', 'update asari_arm.research_runs set http_status=200,provider=case when p_payload->>''research_provider''=''overpass-api.de'' then ''overpass-api.de'' else ''overpass.private.coffee'' end where id=w.research_id;
 perform asari_arm.orion_evaluate(''remaep'');');
src:=replace(src,'reason=''Proveedor no disponible o formato inválido''','reason=case when p_payload->>''research_error'' in (''timeout'',''network_or_read_error'',''invalid_json'',''invalid_content_type'',''invalid_directory_payload'',''upstream_http'',''response_limit'') then p_payload->>''research_error'' else ''Proveedor no disponible o formato inválido'' end');
execute src;
end $migration$;
