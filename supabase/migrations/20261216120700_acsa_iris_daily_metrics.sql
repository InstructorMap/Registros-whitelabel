create table asari_arm.acsa_iris_daily(
 day_ar date primary key, observed timestamptz not null, courses jsonb not null check(jsonb_typeof(courses)='array' and jsonb_array_length(courses) between 1 and 200));
alter table asari_arm.acsa_iris_daily enable row level security;
revoke all on asari_arm.acsa_iris_daily from public,anon,authenticated;
create function asari_arm.store_acsa_iris(p jsonb) returns integer language plpgsql security definer set search_path='' as $$
declare ts timestamptz:=(p->>'observed')::timestamptz; a jsonb:=p->'courses'; rec jsonb; n int;
begin
if ts is null or ts>now()+interval '2 minutes' or ts<now()-interval '1 hour' or jsonb_typeof(a) is distinct from 'array' then raise exception 'snapshot unavailable';end if;
if (select count(distinct value->>'course') from jsonb_array_elements(a))<>jsonb_array_length(a) then raise exception 'duplicate';end if;
for rec in select value from jsonb_array_elements(a) loop
 if rec->>'course' !~ '^[a-z][a-z0-9-]{1,79}$' or rec-array['course','requests','first_paid','linked','applied','contracts','paid','activated']<>'{}'::jsonb
 or exists(select from unnest(array['requests','first_paid','linked','applied','contracts','paid','activated']) k where jsonb_typeof(rec->k) is distinct from 'number' or rec->>k !~ '^[0-9]{1,9}$')
 or (rec->>'first_paid')::int>(rec->>'requests')::int or (rec->>'paid')::int>least((rec->>'first_paid')::int,(rec->>'contracts')::int) or greatest((rec->>'contracts')::int,(rec->>'activated')::int)>(rec->>'applied')::int or (rec->>'applied')::int>least((rec->>'requests')::int,(rec->>'linked')::int)
 then raise exception 'invalid funnel';end if;
end loop;
insert into asari_arm.acsa_iris_daily values ((ts at time zone 'America/Argentina/Buenos_Aires')::date,ts,a)
on conflict(day_ar) do update set observed=excluded.observed,courses=excluded.courses where excluded.observed>asari_arm.acsa_iris_daily.observed;
get diagnostics n=row_count;return n;
end $$;
revoke all on function asari_arm.store_acsa_iris(jsonb) from public,anon,authenticated;
create function public.arm_acsa_iris_funnel() returns jsonb language plpgsql security definer set search_path='' as $$
begin
if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' or not asari_arm.iris_web_available('acsa') then raise exception 'Sin acceso';end if;
return (select jsonb_build_object('observed',observed,'courses',courses) from asari_arm.acsa_iris_daily order by observed desc limit 1);
end $$;
revoke all on function public.arm_acsa_iris_funnel() from public,anon;
grant execute on function public.arm_acsa_iris_funnel() to authenticated;