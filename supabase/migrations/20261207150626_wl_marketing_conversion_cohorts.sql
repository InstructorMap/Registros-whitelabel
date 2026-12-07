create table public.wl_marketing_sessions(
 tenant_id uuid not null, session_id uuid not null, campaign text not null check(campaign in ('sin-campana','otra-campana','remaep-a1','remaep-a2','remaep-a3','remaep-a4','remaep-institutos','remaep-institutos-demo','remaep-institutos-certificados')),
 channel text not null check(channel in ('direct','search','social','referral','campaign','unknown','whatsapp','facebook','instagram','google','email','arm')), created_at timestamptz not null default now(), primary key(tenant_id,session_id), foreign key(tenant_id,session_id) references public.wl_analytics_sessions(tenant_id,session_id) on delete cascade);
create table public.wl_marketing_stages(
 tenant_id uuid not null, session_id uuid not null, stage text not null check(stage in ('visit','b2b-view','b2b-demo','b2b-verify-open','b2b-calculator','b2b-whatsapp','b2b-lead-accepted','b2c-view','b2c-start','b2c-complete','ab-exposure','ab-click')), variant text, occurred_at timestamptz not null default now(), primary key(tenant_id,session_id,stage), foreign key(tenant_id,session_id) references public.wl_marketing_sessions(tenant_id,session_id) on delete cascade, check((stage in ('ab-exposure','ab-click') and variant is not null and variant in ('A','B')) or (stage not in ('ab-exposure','ab-click') and variant is null)));
alter table public.wl_marketing_sessions enable row level security;
alter table public.wl_marketing_stages enable row level security;
revoke all on public.wl_marketing_sessions,public.wl_marketing_stages from public,anon,authenticated;
grant select,insert on public.wl_marketing_sessions,public.wl_marketing_stages to service_role;
create index wl_marketing_sessions_period_idx on public.wl_marketing_sessions(tenant_id,created_at);
create index wl_marketing_stages_period_idx on public.wl_marketing_stages(tenant_id,occurred_at);
create function public.wl_marketing_ingest(p_tenant uuid,p_visitor uuid,p_session uuid,p_stage text,p_campaign text,p_channel text,p_variant text) returns boolean language plpgsql set search_path='' as $$
begin
 if not exists(select 1 from public.saas_tenants where id=p_tenant and activo and slug='remaep') then return false;end if;
 perform pg_advisory_xact_lock(hashtextextended(p_tenant::text||':marketing',0));
 if not exists(select 1 from public.wl_analytics_sessions where tenant_id=p_tenant and session_id=p_session and visitor_id=p_visitor and last_seen>now()-interval '31 minutes') then return false;end if;
 if (select count(*) from public.wl_marketing_stages where tenant_id=p_tenant and occurred_at>now()-interval '1 minute')>=300 then return false;end if;
 insert into public.wl_marketing_sessions(tenant_id,session_id,campaign,channel) values(p_tenant,p_session,p_campaign,p_channel) on conflict do nothing;
 if p_stage='ab-click' and not exists(select 1 from public.wl_marketing_stages where tenant_id=p_tenant and session_id=p_session and stage='ab-exposure' and variant=p_variant) then return false;end if;
 insert into public.wl_marketing_stages(tenant_id,session_id,stage,variant) values(p_tenant,p_session,p_stage,p_variant) on conflict do nothing;
 return true;
end $$;
revoke all on function public.wl_marketing_ingest(uuid,uuid,uuid,text,text,text,text) from public,anon,authenticated;
grant execute on function public.wl_marketing_ingest(uuid,uuid,uuid,text,text,text,text) to service_role;
create function wl_preautorizaciones_private.marketing_report(t uuid,d integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare since timestamptz:=now()-make_interval(days=>least(90,greatest(1,coalesce(d,7)))); r jsonb;
begin
 if not wl_preautorizaciones_private.admin(t) or not exists(select 1 from auth.sessions s where s.user_id=auth.uid() and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now())) then raise exception 'Acceso denegado' using errcode='42501';end if;
 if not exists(select 1 from public.saas_tenants where id=t and slug='remaep' and activo) then return jsonb_build_object('state','blocked');end if;
 with m as materialized (select * from public.wl_marketing_sessions where tenant_id=t and created_at>=since),
 stages as materialized (select e.* from public.wl_marketing_stages e join m using(tenant_id,session_id)),
 per_session as (select m.session_id,m.campaign,m.channel,coalesce(array_agg(e.stage) filter(where e.stage is not null),array[]::text[]) steps from m left join stages e using(tenant_id,session_id) group by m.session_id,m.campaign,m.channel),
 applications as materialized (select id from public.renmcycf_solicitudes where tenant_id=t and deleted_at is null and tipo_tramite='ALTA' and created_at>=since),
 leads as materialized (select id,status from public.wl_institution_leads where tenant_id=t and created_at>=since),
 ab as (select a.variant,count(*) exposures,count(b.session_id) clicks from stages a left join stages b on b.session_id=a.session_id and b.stage='ab-click' and b.variant=a.variant and b.occurred_at>=a.occurred_at where a.stage='ab-exposure' group by a.variant)
 select jsonb_build_object('state','ready','since',since,'sessions',(select count(*) from m),
 'stages',coalesce((select jsonb_object_agg(stage,n) from (select stage,count(*) n from stages group by stage) x),'{}'::jsonb),
 'campaigns',coalesce((select jsonb_agg(to_jsonb(x) order by x.sessions desc) from (select campaign,channel,count(*) sessions,count(*) filter(where 'b2b-view'=any(steps)) b2b_views,count(*) filter(where 'b2b-demo'=any(steps)) demos,count(*) filter(where 'b2b-whatsapp'=any(steps)) whatsapp,count(*) filter(where 'b2b-lead-accepted'=any(steps)) accepted_sessions,count(*) filter(where 'b2c-start'=any(steps)) starts,count(*) filter(where 'b2c-complete'=any(steps)) completions from per_session group by campaign,channel) x),'[]'::jsonb),
 'experiment',coalesce((select jsonb_agg(to_jsonb(ab) order by variant) from ab),'[]'::jsonb),
 'outcomes',jsonb_build_object('institution_leads',(select count(*) from leads),'institution_adhered',(select count(*) from leads where status='adherido'),'applications',(select count(*) from applications),'issued_applications',(select count(*) from applications a where exists(select 1 from public.renmcycf_padron p where p.tenant_id=t and p.solicitud_id=a.id and p.deleted_at is null)),'paid_applications',(select count(*) from applications a where exists(select 1 from asari_arm.growth_payment_links l join public.payhub_orders o on o.id=l.order_id join public.payhub_accounts pa on pa.id=o.account_id and pa.tenant_id=t and pa.environment=o.environment where l.tenant_id=t and l.application_id=a.id and o.environment='production' and o.status='approved'))),
 'attributed_applications',coalesce((select jsonb_agg(to_jsonb(x) order by x.campaign_key) from (select i.campaign_key,count(*) applications,count(*) filter(where exists(select 1 from public.renmcycf_padron p where p.tenant_id=t and p.solicitud_id=a.id and p.deleted_at is null)) issued from applications a join asari_arm.growth_intake i on i.tenant_id=t and i.application_id=a.id where i.campaign_key is not null group by i.campaign_key) x),'[]'::jsonb)) into r;
 return r;
end $$;
create function public.wl_marketing_report(p_tenant uuid,p_days integer) returns jsonb language sql stable security invoker set search_path='' as $$select wl_preautorizaciones_private.marketing_report(p_tenant,p_days)$$;
revoke all on function wl_preautorizaciones_private.marketing_report(uuid,integer),public.wl_marketing_report(uuid,integer) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.marketing_report(uuid,integer),public.wl_marketing_report(uuid,integer) to authenticated;