alter table asari_arm.brave_usage drop constraint brave_usage_topic_check;
alter table asari_arm.brave_usage add constraint brave_usage_topic_check check(topic in ('paramedicos','socorrismo','salud','rescate','multiple'));
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.brave_operator(text,jsonb)'::regprocedure) into src;
if strpos(src,'topic not in (''paramedicos'',''socorrismo'',''salud'',''rescate'')')=0 then raise exception 'Unexpected topic validation';end if;
execute replace(src,'topic not in (''paramedicos'',''socorrismo'',''salud'',''rescate'')','topic not in (''paramedicos'',''socorrismo'',''salud'',''rescate'',''multiple'')');
end $$;
