do $migration$
declare src text; needle text:='channel not in (''email'',''whatsapp'')';
begin
 select pg_get_functiondef('asari_arm.conversion_handoff(text,jsonb)'::regprocedure) into src;
 if strpos(src,needle)=0 or strpos(src,'manual_packet_prepared')=0 then raise exception 'Unexpected handoff definition';end if;
 execute replace(src,needle,'channel not in (''email'',''whatsapp'',''telegram'')');
end $migration$;
