-- ARM external aggregate integration (RELAM and REGISA). No native enqueue permissions or cross-project writes.
CREATE OR REPLACE FUNCTION asari_arm.pilot_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg asari_arm.pilot%rowtype; pr record; a record; k uuid; j uuid; v jsonb; v_rows jsonb; all_rows jsonb:='[]'::jsonb; v_day date:=(now() at time zone 'UTC')::date; v_status text; any_work boolean:=false; failed boolean:=false; reason text; d jsonb;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 select * into cfg from asari_arm.pilot where singleton;
 if not exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) then return jsonb_build_object('state','paused');end if;
 if cfg.expires_at is null or cfg.expires_at<=now() then
 update asari_arm.policy set paused=true,updated_at=now() where singleton;
 insert into asari_arm.audit(event,details) values('policy_changed',jsonb_build_object('action','pilot_expired'));
 return jsonb_build_object('state','expired');end if;
 if exists(select 1 from asari_arm.projects p where p.enabled and not asari_arm.production_allowed(p.key,'argos') and not (p.key='acsa' and p.connector_kind='external_pending' and p.connector_state='pending' and not exists(select 1 from asari_arm.production_cycles pc where pc.project_key=p.key)) and not (p.key in ('relam','regisa') and p.connector_kind='external_pending' and p.connector_state='verified' and p.connector_scope='external_aggregate_metrics' and not exists(select 1 from asari_arm.production_cycles pc where pc.project_key=p.key))) then return jsonb_build_object('state','blocked');end if;
 if exists(select 1 from asari_arm.jobs where status in ('pending','running')) then return jsonb_build_object('state','queue_not_empty');end if;
 for pr in select p.key from asari_arm.projects p join asari_arm.production_cycles c on c.project_key=p.key where p.enabled and p.key<>'remaep' and c.last_day is distinct from v_day and asari_arm.production_allowed(p.key,'argos') order by (p.key='remaep') desc,p.key loop
 any_work:=true;v_rows:='[]'::jsonb;
 for a in select x.agent,x.kind from (values (1,'regulus','coordinate'),(2,'atlas','research_plan'),(3,'orion','qualification_rules'),(4,'hermes','draft_only'),(5,'iris','followup_review'),(6,'midas','quote_preview'),(7,'argos','audit_summary')) x(ord,agent,kind) join asari_arm.agents ag on ag.key=x.agent and ag.enabled and ag.handler_ready join asari_arm.project_agents pa on pa.agent_key=x.agent and pa.project_key=pr.key and pa.enabled and pa.daily_task_limit=1 where asari_arm.production_allowed(pr.key,x.agent) order by x.ord loop
 if a.agent not in ('regulus','argos') then
 d:=asari_arm.executive_dispatch(pr.key,a.agent);
 if not exists(select 1 from asari_arm.agents ag join asari_arm.project_agents pa on pa.agent_key=ag.key where ag.key='regulus' and ag.enabled and ag.handler_ready and pa.project_key=pr.key and pa.enabled) or d->>'run' is distinct from 'true' then
 v_rows:=v_rows||jsonb_build_array(jsonb_build_object('project',pr.key,'agent',a.agent,'state','skipped','reason',d->>'reason'));continue;end if;
 end if;
 k:=md5('asari-arm:'||pr.key||':'||v_day::text||':'||a.agent)::uuid;
 j:=asari_arm.enqueue(pr.key,a.agent,a.kind,k);
 select status into v_status from asari_arm.jobs where id=j;
 if v_status='pending' then v:=asari_arm.run_one();else v:=jsonb_build_object('state',v_status,'job_id',j);end if;
 v_rows:=v_rows||jsonb_build_array(jsonb_build_object('project',pr.key,'agent',a.agent,'job_id',j,'state',v->>'state'));
 if v->>'state' is distinct from 'completed' or v->>'job_id' is distinct from j::text then failed:=true;exit;end if;
 end loop;
 v:=jsonb_build_object('state',case when failed then 'attention' when jsonb_array_length(v_rows)=0 then 'no_agents' else 'completed' end,'jobs',v_rows,'day_utc',v_day);
 update asari_arm.production_cycles set last_day=v_day,last_at=clock_timestamp(),last_result=v where project_key=pr.key;
 all_rows:=all_rows||v_rows;
 if failed then exit;end if;
 end loop;
 if not any_work then return jsonb_build_object('state','already_ran');end if;
 v:=jsonb_build_object('state',case when failed then 'attention' when jsonb_array_length(all_rows)=0 then 'no_agents' else 'completed' end,'jobs',all_rows,'day_utc',v_day);
 update asari_arm.pilot set last_cycle_date=v_day,last_cycle_at=clock_timestamp(),last_result=v where singleton;
 return v;
end $function$
;
CREATE OR REPLACE FUNCTION asari_arm.production_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
begin
 return jsonb_build_object('projects',(select coalesce(jsonb_agg(to_jsonb(x) order by x.key),'[]'::jsonb) from (select p.key,p.name,p.connector_state,p.connector_note,p.enabled,case when p.key='remaep' then 'commercial_internal' when p.key in ('renmcycf','remtyo','instructormap','white-label') then 'supervision' when p.key in ('relam','regisa') then 'aggregate_sync' else 'blocked' end as mode,c.last_at,c.last_result,(select count(*) from asari_arm.project_agents pa join asari_arm.agents a on a.key=pa.agent_key where pa.project_key=p.key and pa.enabled and a.enabled and p.enabled and (asari_arm.production_allowed(p.key,pa.agent_key) or (p.key in ('relam','regisa') and p.connector_kind='external_pending' and p.connector_state='verified' and p.connector_scope='external_aggregate_metrics'))) as assigned from asari_arm.projects p left join asari_arm.production_cycles c on c.project_key=p.key) x),'external_snapshots',(select coalesce(jsonb_agg(to_jsonb(x) order by x.project_key),'[]'::jsonb) from asari_arm.external_metric_snapshots x),'policy',(select to_jsonb(p) from asari_arm.policy p where singleton),'expiry',(select expires_at from asari_arm.pilot where singleton),'research_safe',asari_arm.research_network_safe(),'research_active',exists(select 1 from cron.job where jobname='asari-arm-research-request' and active),'scheduler_active',exists(select 1 from cron.job where jobname='asari-arm-pilot' and active),'actual_billed_cost',null,'outbound_ready',false,'worker_runs',(select coalesce(jsonb_agg(to_jsonb(x) order by x.day_utc desc),'[]'::jsonb) from (select day_utc,started_at,finished_at,status,metrics_state,research_state from asari_arm.worker_runs order by day_utc desc limit 7) x));
end $function$
;
CREATE OR REPLACE FUNCTION asari_arm.connector_metrics(p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare p asari_arm.projects%rowtype; start_month timestamptz; ids uuid[]; j jsonb; cut_ref text; cut_at timestamptz; cut_period timestamptz;
begin
 select * into p from asari_arm.projects where key=p_key;
 if not found then raise exception 'Proyecto no disponible' using errcode='22023'; end if;
 if p.enabled and p.key in ('relam','regisa') and p.connector_kind='external_pending' and p.connector_state='verified' and p.connector_scope='external_aggregate_metrics' then
  select s.source_ref,s.observed_at,s.period_start into cut_ref,cut_at,cut_period
  from asari_arm.external_metric_snapshots s where s.project_key=p.key and s.source_ref like case when p.key='relam' then 'renmcycf:relam:arm-daily:%' else 'yuna:regisa:arm-daily:%' end
  group by s.source_ref,s.observed_at,s.period_start
  having count(*)=case when p.key='relam' then 8 else 26 end
  order by s.observed_at desc limit 1;
  if cut_at is null or cut_at<now()-interval '36 hours' then return jsonb_build_object('project',p.key,'state','pending','scope',p.connector_scope,'note','Sin corte agregado completo reciente; no interpretar como cero','as_of',cut_at,'metrics',null);end if;
  select jsonb_object_agg(s.metric_key,s.metric_value) into j from asari_arm.external_metric_snapshots s where s.project_key=p.key and s.source_ref=cut_ref and s.observed_at=cut_at and s.period_start=cut_period;
  return jsonb_build_object('project',p.key,'state','verified','scope',p.connector_scope,'note','Lectura agregada por informe diario; no conciliación bancaria','period_start',cut_period,'as_of',cut_at,'metrics',j);
 end if;
 if p.connector_state<>'verified' or p.connector_kind not in ('local_tenant','local_platform') then return jsonb_build_object('project',p.key,'state',p.connector_state,'scope',p.connector_scope,'note',p.connector_note,'metrics',null); end if;
 if p.connector_kind='local_tenant' then select array_agg(t.id) into ids from public.saas_tenants t where t.id=p.tenant_id and t.activo; else select array_agg(t.id) into ids from public.saas_tenants t where t.activo; end if;
 if ids is null then return jsonb_build_object('project',p.key,'state','blocked','scope',p.connector_scope,'note','Sin tenant activo','metrics',null); end if;
 start_month:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
 select jsonb_build_object('institution_leads_month',(select count(*) from public.wl_institution_leads where tenant_id=any(ids) and created_at>=start_month),'institution_leads_total',(select count(*) from public.wl_institution_leads where tenant_id=any(ids)),'institution_adhered_status_total',(select count(*) from public.wl_institution_leads where tenant_id=any(ids) and status='adherido'),'applications_month',(select count(*) from public.renmcycf_solicitudes where tenant_id=any(ids) and deleted_at is null and created_at>=start_month),'agreements_month',(select count(*) from public.renmcycf_convenios where tenant_id=any(ids) and deleted_at is null and created_at>=start_month),'active_partners',(select count(*) from public.renmcycf_aliados where tenant_id=any(ids) and deleted_at is null and activo),'analytics_sessions_month',case when p.key in ('remaep','white-label') then (select count(*) from public.wl_analytics_sessions s join public.saas_tenants t on t.id=s.tenant_id where s.tenant_id=any(ids) and t.slug='remaep' and s.started_at>=start_month) else null end) into j;
 return jsonb_build_object('project',p.key,'state','verified','scope',p.connector_scope,'note',p.connector_note,'period_start',start_month,'as_of',now(),'metrics',j);
end $function$
;
-- External projects are monitored only by the existing consolidated daily ARM report.
-- No new cron, native job writer, provider permission or external data access is granted.
insert into asari_arm.projects(key,name,connector_kind,enabled,connector_state,connector_scope,connector_note,connector_checked_at)
values ('regisa','REGISA','external_pending',true,'verified','external_aggregate_metrics','YUNA / REGISA: lectura agregada verificada; sincronización por informe diario ARM, sin trabajos nativos ni acciones en origen.',now())
on conflict(key) do update set enabled=true,connector_state='verified',connector_scope='external_aggregate_metrics',connector_note=excluded.connector_note,connector_checked_at=now()
where asari_arm.projects.connector_kind='external_pending' and asari_arm.projects.tenant_id is null;
update asari_arm.projects set enabled=true,connector_state='verified',connector_scope='external_aggregate_metrics',connector_note='Base RENMCYCF independiente / RELAM: lectura agregada verificada; sincronización por informe diario ARM, sin trabajos nativos ni acciones en origen.',connector_checked_at=now() where key='relam' and connector_kind='external_pending' and tenant_id is null;
insert into asari_arm.project_agents(project_key,agent_key,enabled,daily_task_limit)
select p.key,a.key,true,1 from asari_arm.projects p cross join asari_arm.agents a where p.key in ('relam','regisa') and p.enabled and p.connector_scope='external_aggregate_metrics' and a.key in ('regulus','atlas','orion','hermes','iris','midas','argos')
on conflict(project_key,agent_key) do update set enabled=true,daily_task_limit=1;
insert into asari_arm.campaign_profiles(project_key,profile) values('regisa','{"brand":"REGISA","locale":"es-AR","market":"Argentina y mercado hispanohablante","timezone":"America/Argentina/Buenos_Aires","currency":"ARS","public_brand_only":true,"commercial":{"outbound":false,"paid_ads":false,"charges_enabled":false,"max_discount_pct":0,"base_price_changes":"owner_approval"},"agent_rules":{"regulus":"Coordinar REGISA de forma independiente, supervisión diaria y priorización según datos agregados.","atlas":"Investigar necesidades y fuentes institucionales públicas relacionadas con verificaciones y certificación privada; no prospectar con datos personales.","orion":"Revisar oportunidades, condiciones de admisión y alcance documental; no emitir dictámenes.","hermes":"Preparar propuestas informativas no publicadas, sin afirmar avales ni matrícula oficial.","iris":"Revisar conteos de solicitudes y orientación, sin leer mensajes ni contactar.","midas":"Separar expedientes, evaluaciones, credenciales, órdenes y cobros registrados en ARS; no ejecutar pagos.","argos":"Verificar fuentes, catálogo, habilitación académica, privacidad, estados del portal y discrepancias; no cambiar controles."}}'::jsonb) on conflict(project_key) do nothing;
