create function asari_arm.argos_report(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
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
 return jsonb_build_object('state','completed','mode','audit_summary','project',p_project,'as_of',now(),'period_start',v_month,'connector_state',v_connector->>'state','connector_note',v_connector->>'note','arm_scope','Solo oportunidades del proyecto seleccionado; no consolidado de tenants','crm_scope',case when pr.connector_kind='local_platform' then 'Todos los tenants activos White Label; no sumar nuevamente' else 'Tenant local' end,'arm',v_arm,'crm',v_crm,'jobs',v_jobs,'agents',v_agents,'policy',v_policy,'quote_amounts',v_money,'confirmed_revenue',null,'lead_target',pr.monthly_lead_target,'conversion_target',pr.monthly_conversion_target,'alerts',v_alerts);
end $$;
revoke all on function asari_arm.argos_report(text) from public,anon,authenticated;
create function asari_arm.argos_operator(p_project text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 return asari_arm.argos_report(p_project);
end $$;
revoke all on function asari_arm.argos_operator(text) from public,anon;
grant execute on function asari_arm.argos_operator(text) to authenticated;
create function public.asari_arm_argos(p_project text) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.argos_operator(p_project);$$;
revoke all on function public.asari_arm_argos(text) from public,anon;
grant execute on function public.asari_arm_argos(text) to authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
if strpos(src,'(x.agent_key=''midas'' and x.task_kind=''quote_preview'')')=0 or strpos(src,'else plan:=asari_arm.coordinate_plan(j.project_key);')=0 then raise exception 'Unexpected worker';end if;
src:=replace(src,'(x.agent_key=''midas'' and x.task_kind=''quote_preview'')','(x.agent_key=''midas'' and x.task_kind=''quote_preview'') or (x.agent_key=''argos'' and x.task_kind=''audit_summary'')');
src:=replace(src,'else plan:=asari_arm.coordinate_plan(j.project_key);','elsif j.agent_key=''argos'' then plan:=asari_arm.argos_report(j.project_key); else plan:=asari_arm.coordinate_plan(j.project_key);');execute src;
end $$;
update asari_arm.agents set handler_ready=true where key='argos';
