alter table asari_arm.brave_usage add column reservation_id uuid not null default gen_random_uuid();
alter table asari_arm.brave_usage drop constraint brave_usage_pkey, add primary key(reservation_id);
create index brave_usage_day_idx on asari_arm.brave_usage(day_utc);
do $migration$ declare src text; begin
select pg_get_functiondef('asari_arm.brave_operator(text,jsonb)'::regprocedure) into src;
if strpos(src,'if n>=20 or exists(select 1 from asari_arm.brave_usage u where u.day_utc=d)')=0 or strpos(src,'''month_limit'',20')=0 then raise exception 'Unexpected Brave quota definition';end if;
src:=replace(src,'''month_limit'',20,''day_reserved'',exists(select 1 from asari_arm.brave_usage u where u.day_utc=d)', '''month_limit'',1000,''daily_limit'',40,''daily_reserved'',(select count(*) from asari_arm.brave_usage u where u.day_utc=d),''day_reserved'',(select count(*) from asari_arm.brave_usage u where u.day_utc=d)>=40');
src:=replace(src,'''max_daily'',1,''max_monthly'',20','''max_daily'',40,''max_monthly'',1000');
src:=replace(src,'if n>=20 or exists(select 1 from asari_arm.brave_usage u where u.day_utc=d)','if n>=1000 or (select count(*) from asari_arm.brave_usage u where u.day_utc=d)>=40');
execute src;
insert into asari_arm.audit(project_key,agent_key,event,details) values('remaep','atlas','policy_changed',jsonb_build_object('action','brave_internal_quota_expanded','max_daily',40,'max_monthly',1000,'storage','transient_only','requires_existing_prepaid_zero_confirmation',true));
end $migration$;
