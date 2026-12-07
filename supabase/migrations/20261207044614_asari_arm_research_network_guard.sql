create function asari_arm.research_network_safe() returns boolean language sql stable security invoker set search_path='' as $$
 select not (has_schema_privilege('anon','net','USAGE') and (has_function_privilege('anon','net.http_get(text,jsonb,jsonb,integer)','EXECUTE') or has_table_privilege('anon','net._http_response','SELECT'))) and not (has_schema_privilege('authenticated','net','USAGE') and (has_function_privilege('authenticated','net.http_get(text,jsonb,jsonb,integer)','EXECUTE') or has_table_privilege('authenticated','net._http_response','SELECT')));
$$;
revoke all on function asari_arm.research_network_safe() from public,anon,authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.research_request()'::regprocedure) into src;
if strpos(src,'if not asari_arm.research_allowed()')=0 then raise exception 'Unexpected request';end if;
execute replace(src,'if not asari_arm.research_allowed()','if not asari_arm.research_network_safe() then return jsonb_build_object(''state'',''network_permissions_blocked'');end if; if not asari_arm.research_allowed()');
select pg_get_functiondef('asari_arm.research_operator(text,text,jsonb)'::regprocedure) into src;
execute replace(src,'''allowed'',asari_arm.research_allowed()','''allowed'',asari_arm.research_allowed() and asari_arm.research_network_safe(),''network_safe'',asari_arm.research_network_safe()');
end $$;
