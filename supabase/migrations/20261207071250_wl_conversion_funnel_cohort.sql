create table public.wl_analytics_funnel_config(
 tenant_id uuid primary key references public.saas_tenants(id), enabled_at timestamptz not null default now()
);
alter table public.wl_analytics_funnel_config enable row level security;
revoke all on public.wl_analytics_funnel_config from public,anon,authenticated;
grant select on public.wl_analytics_funnel_config to service_role;
insert into public.wl_analytics_funnel_config(tenant_id) select id from public.saas_tenants where slug='remaep' and activo;
create function asari_arm.funnel_report(p_project text,p_days integer default 7) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare t uuid; baseline timestamptz; since timestamptz; result jsonb; traffic jsonb; paths jsonb; devices jsonb;
begin
 if p_project is distinct from 'remaep' then return jsonb_build_object('state','blocked');end if;
 if p_days is null or p_days not in (7,30) then raise exception 'Periodo invalido' using errcode='22023';end if;
 select c.tenant_id,c.enabled_at into t,baseline from public.wl_analytics_funnel_config c join public.saas_tenants s on s.id=c.tenant_id and s.activo where s.slug=p_project;
 if t is null then return jsonb_build_object('state','blocked');end if;
 since:=greatest(baseline,now()-make_interval(days=>p_days));
 -- Only count the instrumented cohort; historical navigation cannot establish form abandonment.
 with per_session as (
 select s.session_id,s.last_seen,
 min(e.occurred_at) filter(where e.event_type='form_start' and e.section='inscripcion') started,
 min(e.occurred_at) filter(where e.event_type='section_view' and e.section='inscripcion-paso-2') step2,
 min(e.occurred_at) filter(where e.event_type='section_view' and e.section='inscripcion-paso-3') step3,
 min(e.occurred_at) filter(where e.event_type='form_complete' and e.section='inscripcion') completed,
 bool_or(e.event_type='section_view' and e.section='inscripcion') viewed,
 bool_or(e.event_type='cta_click' and e.section='inscripcion-error') had_error
 from public.wl_analytics_sessions s join public.wl_analytics_events e on e.tenant_id=s.tenant_id and e.session_id=s.session_id and e.occurred_at>=since
 where s.tenant_id=t group by s.session_id,s.last_seen
 ), cohort as (select *,started is not null and step2>=started as reached2,started is not null and step2>=started and step3>=step2 as reached3,started is not null and step2>=started and step3>=step2 and completed>=step3 as finished from per_session)
 select jsonb_build_object('sessions',count(*),'viewed',count(*) filter(where viewed),'started',count(*) filter(where started is not null),'step2',count(*) filter(where reached2),'step3',count(*) filter(where reached3),'completed',count(*) filter(where finished),'unmatched_completion',count(*) filter(where completed is not null and finished is not true),'in_progress',count(*) filter(where started is not null and completed is null and last_seen>now()-interval '30 minutes'),'inactive_incomplete',count(*) filter(where started is not null and completed is null and last_seen<=now()-interval '30 minutes'),'inactive_step1',count(*) filter(where started is not null and completed is null and reached2 is not true and last_seen<=now()-interval '30 minutes'),'inactive_step2',count(*) filter(where reached2 and reached3 is not true and completed is null and last_seen<=now()-interval '30 minutes'),'inactive_step3',count(*) filter(where reached3 and completed is null and last_seen<=now()-interval '30 minutes'),'error_sessions',count(*) filter(where had_error)) into result from cohort;
 select jsonb_build_object('sessions',count(*),'visitors',count(distinct visitor_id)) into traffic from public.wl_analytics_sessions where tenant_id=t and started_at>=now()-make_interval(days=>p_days);
 select coalesce(jsonb_agg(to_jsonb(x) order by x.sessions desc,x.section),'[]'::jsonb) into paths from (select section,count(distinct session_id) sessions,count(*) filter(where event_type='cta_click') clicks from public.wl_analytics_events where tenant_id=t and occurred_at>=since and section not like 'inscripcion-%' and event_type in ('section_view','cta_click') group by section limit 30) x;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.sessions desc),'[]'::jsonb) into devices from (select device,source,count(*) sessions from public.wl_analytics_sessions where tenant_id=t and started_at>=now()-make_interval(days=>p_days) group by device,source) x;
 return jsonb_build_object('state','ready','since',since,'days',p_days,'funnel',result,'traffic',traffic,'sections',paths,'devices',devices,'scope','Sesiones con consentimiento; señales del navegador, no pagos ni matrículas. Inactividad de 30 minutos no prueba abandono definitivo. Cohorte posterior a instrumentación; solo trámite ordinario. Cobertura parcial.');
end $$;
revoke all on function asari_arm.funnel_report(text,integer) from public,anon,authenticated;
create function asari_arm.funnel_operator(p_project text,p_days integer) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 return asari_arm.funnel_report(p_project,p_days);
end $$;
revoke all on function asari_arm.funnel_operator(text,integer) from public,anon;
grant execute on function asari_arm.funnel_operator(text,integer) to authenticated;
create function public.asari_arm_funnel(p_project text,p_days integer default 7) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.funnel_operator(p_project,p_days);$$;
revoke all on function public.asari_arm_funnel(text,integer) from public,anon;
grant execute on function public.asari_arm_funnel(text,integer) to authenticated;
