CREATE OR REPLACE FUNCTION asari_arm.production_allowed(p_project text, p_agent text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select exists(select 1 from asari_arm.projects p left join public.saas_tenants t on t.id=p.tenant_id where p.key=p_project and p.connector_state='verified' and ((p.key in ('remaep','renmcycf') and p.connector_kind='local_tenant' and t.activo and p_agent in ('regulus','atlas','orion','hermes','iris','midas','argos')) or (p.key in ('remtyo','instructormap') and p.connector_kind='local_tenant' and t.activo and p_agent in ('regulus','argos')) or (p.key='white-label' and p.connector_kind='local_platform' and p_agent='argos')));
$function$;
CREATE OR REPLACE FUNCTION asari_arm.iris_review(p_project text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare n int; v_summary jsonb; scheduled int; overdue_actions int;
begin
 v_summary:=asari_arm.iris_summary(p_project);
 perform pg_advisory_xact_lock(hashtextextended('iris:'||p_project,0));
 with inserted as (
 insert into asari_arm.iris_followups(project_key,candidate_id)
 select c.project_key,c.id from asari_arm.atlas_candidates c join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id and a.evidence_version=e.reviewed_at
 where c.project_key=p_project and c.state<>'dismissed' and (p_project not in ('remaep','renmcycf') or (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean) and a.recommendation in ('verify_need','priority_review','complementary_review') and not exists(select 1 from asari_arm.iris_followups f where f.project_key=c.project_key and f.candidate_id=c.id)
 order by a.score desc,c.id limit 100 on conflict do nothing returning project_key,candidate_id)
 insert into asari_arm.iris_history(project_key,candidate_id,action,actor_id) select project_key,candidate_id,'created',auth.uid() from inserted;
 get diagnostics n=row_count;
 scheduled:=asari_arm.iris_auto_agenda(p_project);overdue_actions:=asari_arm.iris_overdue_actions(p_project);return jsonb_build_object('state','completed','mode','internal_review','scheduled',scheduled,'overdue_actions',overdue_actions,'new_followups',n,'summary',asari_arm.iris_summary(p_project),'messages_sent',0);
end $function$;
CREATE OR REPLACE FUNCTION asari_arm.argos_report(p_project text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare pr asari_arm.projects%rowtype; v_month timestamptz; v_ids uuid[]; v_arm jsonb; v_crm jsonb; v_jobs jsonb; v_policy jsonb; v_money jsonb; v_agents jsonb; v_alerts jsonb:='[]'::jsonb; v_connector jsonb;
begin
 select * into pr from asari_arm.projects p where p.key=p_project;
 if not found then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 v_month:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
 select jsonb_build_object('paused',p.paused,'budget_microusd',p.monthly_budget_microusd,'paid_services',p.paid_services,'external_ai',p.external_ai,'outbound_messages',p.outbound_messages,'actual_billed_cost',null) into v_policy from asari_arm.policy p where singleton;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.agent_key),'[]'::jsonb) into v_agents from (
 select a.key as agent_key,a.name,a.handler_ready,a.enabled and pa.enabled and pr.enabled and not (v_policy->>'paused')::boolean and pr.connector_state='verified' as enabled,pa.daily_task_limit,
 count(j.id) filter(where j.created_at>=v_month) as queued_month,count(j.id) filter(where j.finished_at>=v_month and j.status='completed') as completed_month,count(j.id) filter(where j.finished_at>=v_month and j.status='failed') as failed_month,
 count(j.id) filter(where j.status='pending') as pending,
 round(avg(extract(epoch from j.finished_at-j.started_at)) filter(where j.finished_at>=v_month and j.status='completed' and j.started_at is not null)::numeric,2) as avg_seconds
 from asari_arm.agents a join asari_arm.project_agents pa on pa.agent_key=a.key and pa.project_key=p_project left join asari_arm.jobs j on j.project_key=pa.project_key and j.agent_key=pa.agent_key group by a.key,a.name,a.handler_ready,a.enabled,pa.enabled,pa.daily_task_limit) x;
 select jsonb_build_object('pending',count(*) filter(where j.status='pending'),'running',count(*) filter(where j.status='running'),'failed_month',count(*) filter(where j.status='failed' and j.finished_at>=v_month),'completed_month',count(*) filter(where j.status='completed' and j.finished_at>=v_month),'pending_24h',count(*) filter(where j.status='pending' and j.created_at<now()-interval '24 hours'),'running_15m',count(*) filter(where j.status='running' and j.started_at<now()-interval '15 minutes')) into v_jobs from asari_arm.jobs j where j.project_key=p_project;
 if pr.connector_kind='local_tenant' then select array_agg(s.id) into v_ids from public.saas_tenants s where s.id=pr.tenant_id and s.activo; elsif pr.connector_kind='local_platform' then select array_agg(s.id) into v_ids from public.saas_tenants s where s.activo;end if;
 v_connector:=asari_arm.connector_metrics(p_project);
 if v_connector->>'state'='verified' and v_ids is not null then
 select jsonb_build_object('cohort_leads',count(*) filter(where l.created_at>=v_month),'cohort_adhered',count(*) filter(where l.created_at>=v_month and l.status='adherido'),'cohort_closed',count(*) filter(where l.created_at>=v_month and l.status='cerrado'),'conversion_pct',round(100.0*count(*) filter(where l.created_at>=v_month and l.status='adherido')/nullif(count(*) filter(where l.created_at>=v_month),0),2),'open_total',count(*) filter(where l.status in ('nuevo','contactado','propuesta')),'overdue_total',count(*) filter(where l.status in ('nuevo','contactado','propuesta') and l.next_followup_at<now()),'avg_hours_to_first_adherence',round(avg(extract(epoch from h.first_at-l.created_at)/3600) filter(where l.created_at>=v_month and l.status='adherido' and h.first_at>=l.created_at)::numeric,2),'with_adherence_history',count(*) filter(where l.created_at>=v_month and l.status='adherido' and h.first_at>=l.created_at)) into v_crm
 from public.wl_institution_leads l left join lateral (select min(z.created_at) as first_at from public.wl_institution_lead_history z where z.tenant_id=l.tenant_id and z.lead_id=l.id and z.to_status='adherido' and z.from_status is distinct from z.to_status) h on true where l.tenant_id=any(v_ids);
 select jsonb_build_object('identified',count(*),'identified_month',count(*) filter(where c.created_at>=v_month),'assessed',count(*) filter(where a.candidate_id is not null and a.evidence_version is not distinct from e.reviewed_at),'compatible',count(*) filter(where a.evidence_version=e.reviewed_at and a.recommendation in ('verify_need','priority_review','complementary_review')),'manual_evidence',count(*) filter(where e.certificate_technology='manual_confirmed'),'drafts',count(*) filter(where d.id is not null),'approved_texts',count(*) filter(where d.status='approved'),'contacted_declared',count(*) filter(where i.last_contact_at is not null),'replied_current',count(*) filter(where i.status='replied'),'awaiting',count(*) filter(where i.status='awaiting_reply'),'unscheduled',count(*) filter(where i.status in ('review','awaiting_reply','replied') and i.next_review_at is null),'overdue',count(*) filter(where i.status in ('review','awaiting_reply','replied') and i.next_review_at<now()),'excluded',count(*) filter(where i.status='do_not_contact'),'quote_drafts',count(*) filter(where q.status='draft'),'quote_approved',count(*) filter(where q.status='approved')) into v_arm
 from asari_arm.atlas_candidates c left join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id left join asari_arm.hermes_drafts d on d.project_key=c.project_key and d.candidate_id=c.id left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id left join asari_arm.midas_quotes q on q.project_key=c.project_key and q.candidate_id=c.id where c.project_key=p_project and c.state<>'dismissed';
 if exists(select 1 from asari_arm.midas_rates where project_key=p_project) then v_money:=asari_arm.midas_review(p_project)->'summary';end if;
 end if;
 if (v_policy->>'paused')::boolean then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','info','message','Ejecución autónoma suspendida; no interpretar cero tareas como productividad.'));end if;
 if v_connector->>'state'<>'verified' then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','warning','message','Conector pendiente o bloqueado; métricas comerciales no disponibles.'));end if;
 if (v_jobs->>'failed_month')::int>0 then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','warning','message','Hay tareas fallidas este mes.'));end if;
 if (v_jobs->>'pending_24h')::int>0 or (v_jobs->>'running_15m')::int>0 then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','warning','message','Cola con tareas demoradas; revisar ejecución.'));end if;
 if coalesce((v_arm->>'unscheduled')::int,0)>0 then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','warning','message','Hay seguimientos ARM abiertos sin fecha de revisión.'));end if;
 if coalesce((v_arm->>'overdue')::int,0)+coalesce((v_crm->>'overdue_total')::int,0)>0 then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','warning','message','Hay seguimientos vencidos.'));end if;
 if pr.monthly_lead_target=0 then v_alerts:=v_alerts||jsonb_build_array(jsonb_build_object('level','info','message','Objetivo mensual de prospectos sin definir.'));end if;
 return jsonb_build_object('state','completed','mode','audit_summary','project',p_project,'as_of',now(),'period_start',v_month,'connector_state',v_connector->>'state','connector_note',v_connector->>'note','arm_scope','Solo oportunidades del proyecto seleccionado; no consolidado de tenants','crm_scope',case when pr.connector_kind='local_platform' then 'Todos los tenants activos White Label; no sumar nuevamente' else 'Tenant local' end,'arm',v_arm,'crm',v_crm,'jobs',v_jobs,'agents',v_agents,'policy',v_policy,'quote_amounts',v_money,'external_registry_metrics',case when p_project='renmcycf' then (select coalesce(jsonb_agg(jsonb_build_object('metric',metric_key,'value',metric_value,'period_start',period_start,'observed_at',observed_at,'source',source_ref) order by metric_key),'[]'::jsonb) from asari_arm.external_metric_snapshots where project_key=p_project and period_start=v_month) else null end,'confirmed_revenue',null,'lead_target',pr.monthly_lead_target,'conversion_target',pr.monthly_conversion_target,'alerts',v_alerts,'conversion_advice',asari_arm.conversion_advice(p_project),'campaign_traffic',asari_arm.campaign_traffic(p_project,7));
end $function$;
update asari_arm.project_agents pa set enabled=true,daily_task_limit=1 where project_key='renmcycf' and agent_key in ('atlas','orion','hermes','iris','midas','argos','regulus') and exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai) and exists(select 1 from asari_arm.pilot where singleton and expires_at>now());