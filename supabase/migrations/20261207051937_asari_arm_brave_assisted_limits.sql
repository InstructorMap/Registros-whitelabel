create table asari_arm.brave_control(singleton boolean primary key default true check(singleton),enabled boolean not null default false,confirmed_at timestamptz,confirmed_until timestamptz,confirmed_by uuid);
insert into asari_arm.brave_control(singleton) values(true);
create table asari_arm.brave_usage(day_utc date primary key,topic text not null check(topic in ('paramedicos','socorrismo','salud','rescate')),reserved_at timestamptz not null default now());
alter table asari_arm.brave_control enable row level security;
alter table asari_arm.brave_usage enable row level security;
revoke all on asari_arm.brave_control,asari_arm.brave_usage from public,anon,authenticated;
create function asari_arm.brave_operator(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg asari_arm.brave_control%rowtype; d date:=(now() at time zone 'UTC')::date; n int; topic text;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 perform pg_advisory_xact_lock_shared(hashtextextended('asari-arm-policy',0));
 perform pg_advisory_xact_lock(hashtextextended('asari-arm-brave',0));
 select * into cfg from asari_arm.brave_control where singleton;
 select count(*) into n from asari_arm.brave_usage u where u.day_utc>=date_trunc('month',d::timestamp)::date and u.day_utc<date_trunc('month',d::timestamp)::date+interval '1 month';
 if p_op='status' then
 return jsonb_build_object('state','ready','enabled',cfg.enabled and coalesce(cfg.confirmed_until>now(),false),'allowed',asari_arm.research_allowed(),'confirmed_until',cfg.confirmed_until,'month_reserved',n,'month_limit',20,'day_reserved',exists(select 1 from asari_arm.brave_usage u where u.day_utc=d),'storage','transient_only');
 elsif p_op='disable' then
 update asari_arm.brave_control set enabled=false where singleton;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','atlas','policy_changed',auth.uid(),jsonb_build_object('action','brave_disabled'));
 return jsonb_build_object('state','disabled');
 elsif p_op='enable' then
 if p_payload->>'prepaid_zero' is distinct from 'true' or p_payload->>'auto_reload_off' is distinct from 'true' or p_payload->>'transient_only' is distinct from 'true' or not asari_arm.research_allowed() then raise exception 'Confirmación de límites y política requerida' using errcode='22023';end if;
 update asari_arm.brave_control set enabled=true,confirmed_at=now(),confirmed_until=least((select expires_at from asari_arm.pilot where singleton),(date_trunc('month',now() at time zone 'UTC')+interval '1 month') at time zone 'UTC'),confirmed_by=auth.uid() where singleton;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','atlas','policy_changed',auth.uid(),jsonb_build_object('action','brave_assisted_enabled','max_daily',1,'max_monthly',20,'storage','transient_only'));
 return jsonb_build_object('state','enabled');
 elsif p_op='reserve' then
 topic:=p_payload->>'topic';
 if topic is null or topic not in ('paramedicos','socorrismo','salud','rescate') then raise exception 'Consulta inválida' using errcode='22023';end if;
 if not asari_arm.research_allowed() or not cfg.enabled or cfg.confirmed_until is null or cfg.confirmed_until<=now() then return jsonb_build_object('state','disabled');end if;
 if n>=20 or exists(select 1 from asari_arm.brave_usage u where u.day_utc=d) then return jsonb_build_object('state','rate_limited');end if;
 insert into asari_arm.brave_usage(day_utc,topic) values(d,topic);
 return jsonb_build_object('state','reserved','month_reserved',n+1);
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.brave_operator(text,jsonb) from public,anon;
grant execute on function asari_arm.brave_operator(text,jsonb) to authenticated;
create function public.asari_arm_brave(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.brave_operator(p_op,p_payload);$$;
revoke all on function public.asari_arm_brave(text,jsonb) from public,anon;
grant execute on function public.asari_arm_brave(text,jsonb) to authenticated;
