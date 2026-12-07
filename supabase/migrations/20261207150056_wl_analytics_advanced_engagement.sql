create table public.wl_analytics_engagement (
 tenant_id uuid not null, session_id uuid not null, event_id uuid not null, occurred_at timestamptz not null default now(),
 kind text not null check(kind in ('click','dwell','depth')), section text not null check(section in ('inicio','institucional','verificacion','tracking','mapa','categorias','comite','portal-divulgacion','biblioteca','portafolio','inscripcion','convenios-b2b','aranceles','red-empresas','alianzas-estrategicas','auditoria','institutos','demo-institucional','demo-validacion','calculadora-institucional','consulta-institucional')),
 target text, cell_x smallint, cell_y smallint, amount smallint,
 primary key(tenant_id,event_id),
 foreign key(tenant_id,session_id) references public.wl_analytics_sessions(tenant_id,session_id) on delete cascade,
 check ((kind='click' and target is not null and target in ('matricularme','legajo','convenios','verificar','seguir','iniciar-matriculacion','verificar-matricula','empezar-tramite-beneficios','empezar-tramite-proceso','cta-final-matricularme','home-seccion-inscripcion','home-seccion-convenios-b2b','home-seccion-verificacion','home-seccion-portafolio','institutos-iniciar-adhesion','institutos-conocer-programa','institutos-abrir-demo','institutos-demo-actualizar','institutos-demo-verificar','institutos-demo-whatsapp','institutos-demo-adhesion','institutos-abrir-calculadora','institutos-calculadora-adhesion','institutos-abrir-consulta','institutos-enviar-interes','demo-ampliar-qr','demo-copiar-enlace','demo-personalizada','consulta-aceptada','sin-etiqueta') and amount is null and ((cell_x is null and cell_y is null) or (cell_x is not null and cell_y is not null and cell_x between 0 and 7 and cell_y between 0 and 7))) or (kind='dwell' and target is null and cell_x is null and cell_y is null and amount=10 and amount is not null) or (kind='depth' and target is null and cell_x is null and cell_y is null and amount in (25,50,75,100) and amount is not null))
);
alter table public.wl_analytics_engagement enable row level security;
revoke all on public.wl_analytics_engagement from public,anon,authenticated;
grant select,insert on public.wl_analytics_engagement to service_role;
create index wl_analytics_engagement_time_idx on public.wl_analytics_engagement(tenant_id,occurred_at);
create index wl_analytics_engagement_session_idx on public.wl_analytics_engagement(tenant_id,session_id,occurred_at);
create function public.wl_analytics_engagement_ingest(p_tenant uuid,p_visitor uuid,p_session uuid,p_event uuid,p_kind text,p_section text,p_target text,p_x smallint,p_y smallint,p_amount smallint) returns boolean language plpgsql set search_path='' as $$
begin
 if not exists(select 1 from public.saas_tenants where id=p_tenant and activo and slug='remaep') then return false;end if;
 perform pg_advisory_xact_lock(hashtextextended(p_tenant::text,0));
 if not exists(select 1 from public.wl_analytics_sessions where tenant_id=p_tenant and session_id=p_session and visitor_id=p_visitor and last_seen>now()-interval '31 minutes') then return false;end if;
 if (select count(*) from public.wl_analytics_engagement where tenant_id=p_tenant and occurred_at>now()-interval '1 minute')>=300 or (select count(*) from public.wl_analytics_engagement where tenant_id=p_tenant and session_id=p_session and occurred_at>now()-interval '1 minute')>=30 then return false;end if;
 if p_kind='dwell' and exists(select 1 from public.wl_analytics_engagement where tenant_id=p_tenant and session_id=p_session and kind='dwell' and occurred_at>now()-interval '8 seconds') then return false;end if;
 if p_kind='depth' and exists(select 1 from public.wl_analytics_engagement where tenant_id=p_tenant and session_id=p_session and kind='depth' and section=p_section and amount=p_amount) then return true;end if;
 insert into public.wl_analytics_engagement(tenant_id,session_id,event_id,kind,section,target,cell_x,cell_y,amount) values(p_tenant,p_session,p_event,p_kind,p_section,p_target,p_x,p_y,p_amount) on conflict(tenant_id,event_id) do nothing;
 return true;
end $$;
revoke all on function public.wl_analytics_engagement_ingest(uuid,uuid,uuid,uuid,text,text,text,smallint,smallint,smallint) from public,anon,authenticated;
grant execute on function public.wl_analytics_engagement_ingest(uuid,uuid,uuid,uuid,text,text,text,smallint,smallint,smallint) to service_role;
create function wl_preautorizaciones_private.engagement_report(t uuid,d integer,device_filter text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare since timestamptz:=now()-make_interval(days=>least(90,greatest(1,coalesce(d,7)))); result jsonb;
begin
 if not wl_preautorizaciones_private.admin(t) or not exists(select 1 from auth.sessions s where s.user_id=auth.uid() and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now())) then raise exception 'Acceso denegado' using errcode='42501';end if;
 if not exists(select 1 from public.saas_tenants where id=t and slug='remaep' and activo) then return jsonb_build_object('state','blocked');end if;
 if device_filter not in ('all','desktop','mobile','tablet','unknown') or device_filter is null then raise exception 'Filtro no válido';end if;
 with e as materialized (select e.* from public.wl_analytics_engagement e join public.wl_analytics_sessions s using(tenant_id,session_id) where e.tenant_id=t and e.occurred_at>=since and (device_filter='all' or s.device=device_filter)),
 v as (select section,count(distinct session_id) sessions from public.wl_analytics_events e join public.wl_analytics_sessions s using(tenant_id,session_id) where e.tenant_id=t and e.occurred_at>=since and e.event_type='section_view' and (device_filter='all' or s.device=device_filter) group by section),
 a as (select section,count(distinct session_id) measured_sessions,count(*) filter(where kind='click') clicks,coalesce(sum(amount) filter(where kind='dwell'),0) active_seconds,count(distinct session_id) filter(where kind='dwell') dwell_sessions,count(distinct session_id) filter(where kind='depth' and amount=25) depth25,count(distinct session_id) filter(where kind='depth' and amount=50) depth50,count(distinct session_id) filter(where kind='depth' and amount=75) depth75,count(distinct session_id) filter(where kind='depth' and amount=100) depth100 from e group by section)
 select jsonb_build_object('state','ready','since',since,'sessions',(select count(distinct session_id) from e),'events',(select count(*) from e),'sections',coalesce((select jsonb_agg(to_jsonb(x) order by x.clicks desc nulls last,x.section) from (select coalesce(a.section,v.section) section,coalesce(v.sessions,0) viewed_sessions,coalesce(a.measured_sessions,0) measured_sessions,coalesce(a.clicks,0) clicks,coalesce(a.active_seconds,0) active_seconds,coalesce(a.dwell_sessions,0) dwell_sessions,coalesce(a.depth25,0) depth25,coalesce(a.depth50,0) depth50,coalesce(a.depth75,0) depth75,coalesce(a.depth100,0) depth100 from a full join v using(section)) x),'[]'::jsonb),'targets',coalesce((select jsonb_agg(to_jsonb(x) order by x.clicks desc) from (select section,target,count(*) clicks,count(distinct session_id) sessions from e where kind='click' group by section,target) x),'[]'::jsonb),'cells',coalesce((select jsonb_agg(to_jsonb(x)) from (select section,cell_x x,cell_y y,count(*) clicks from e where kind='click' and cell_x is not null group by section,cell_x,cell_y) x),'[]'::jsonb)) into result;
 return result;
end $$;
create function public.wl_engagement_report(p_tenant uuid,p_days integer,p_device text) returns jsonb language sql stable security invoker set search_path='' as $$select wl_preautorizaciones_private.engagement_report(p_tenant,p_days,p_device)$$;
revoke all on function wl_preautorizaciones_private.engagement_report(uuid,integer,text),public.wl_engagement_report(uuid,integer,text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.engagement_report(uuid,integer,text),public.wl_engagement_report(uuid,integer,text) to authenticated;
