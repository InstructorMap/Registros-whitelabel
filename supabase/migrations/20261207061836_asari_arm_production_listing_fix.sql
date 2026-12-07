do $$ declare src text; begin
select pg_get_functiondef('asari_arm.research_operator(text,text,jsonb)'::regprocedure) into src;
if strpos(src,'http_status,found,inserted,reason from asari_arm.research_runs')=0 then raise exception 'Unexpected research listing';end if;
execute replace(src,'http_status,found,inserted,reason from asari_arm.research_runs','http_status,rr.found,inserted,reason from asari_arm.research_runs rr');
end $$;
update asari_arm.projects set connector_note='RENMCYCF independiente: sincronización diaria de totales configurada y primera lectura verificada; sin acceso a registros personales.' where key='relam';
update asari_arm.projects set connector_note='Tenant White Label local; sincronización diaria separada de totales de RENMCYCF independiente, primera lectura verificada.' where key='renmcycf';
do $$ declare src text;begin select pg_get_functiondef('asari_arm.production_status()'::regprocedure) into src;execute replace(src,'when p.key=''relam'' then ''snapshot_only''','when p.key=''relam'' then ''aggregate_sync''');end $$;
