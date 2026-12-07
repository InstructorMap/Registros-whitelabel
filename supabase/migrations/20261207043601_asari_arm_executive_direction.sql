create function asari_arm.executive_signals(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare pr asari_arm.projects%rowtype; a jsonb; v jsonb; pending_sources bigint; pending_evidence bigint; pending_scores bigint; missing_drafts bigint; missing_followups bigint; pending_quotes bigint; pending_reviews bigint; tech_unknown bigint; cross_pending bigint;
begin
 select * into pr from asari_arm.projects where key=p_project;
 if not found then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 a:=asari_arm.argos_report(p_project);
 if a->>'connector_state'<>'verified' or pr.connector_kind<>'local_tenant' then return jsonb_build_object('report',a,'covered',false);end if;
 select count(*) into pending_sources from asari_arm.atlas_sources s where s.project_key=p_project and not exists(select 1 from asari_arm.atlas_candidates c where c.project_key=s.project_key and c.source_id=s.id);
 select count(*) filter(where e.candidate_id is null),count(*) filter(where e.candidate_id is not null and a0.evidence_version is distinct from e.reviewed_at),count(*) filter(where e.certificate_technology='unknown') into pending_evidence,pending_scores,tech_unknown from asari_arm.atlas_candidates c left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id left join asari_arm.orion_assessments a0 on a0.project_key=c.project_key and a0.candidate_id=c.id where c.project_key=p_project and c.state<>'dismissed';
 select count(*) filter(where h.id is null and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean and exists(select 1 from asari_arm.hermes_templates t where t.project_key=c.project_key)),count(*) filter(where i.candidate_id is null),count(*) filter(where i.status='replied' and q.id is null and exists(select 1 from asari_arm.midas_rates r where r.project_key=c.project_key) and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean),count(*) filter(where h.status='draft' and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean) into missing_drafts,missing_followups,pending_quotes,pending_reviews
 from asari_arm.atlas_candidates c join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments o on o.project_key=c.project_key and o.candidate_id=c.id and o.evidence_version=e.reviewed_at
 left join asari_arm.hermes_drafts h on h.project_key=c.project_key and h.candidate_id=c.id left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id left join asari_arm.midas_quotes q on q.project_key=c.project_key and q.candidate_id=c.id
 where c.project_key=p_project and c.state<>'dismissed' and o.recommendation in ('verify_need','priority_review','complementary_review') and coalesce(i.status,'review') not in ('closed','do_not_contact');
 select count(*) into cross_pending from asari_arm.cross_opportunities(p_project) c where c.decision='pending' and not (c.gate->>'excluded')::boolean;
 return jsonb_build_object('report',a,'covered',true,'sources_pending',pending_sources,'evidence_pending',pending_evidence,'scores_pending',pending_scores,'technology_unknown',tech_unknown,'drafts_missing',missing_drafts,'drafts_review',pending_reviews,'followups_missing',missing_followups,'quotes_review',pending_quotes,'cross_pending',cross_pending);
end $$;
revoke all on function asari_arm.executive_signals(text) from public,anon,authenticated;
create function asari_arm.executive_dispatch(p_project text,p_agent text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare s jsonb; n bigint:=0; reason text; go boolean:=false;
begin
 if p_agent in ('regulus','argos') then return jsonb_build_object('run',true,'reason','Dirección y supervisión periódica');end if;
 s:=asari_arm.executive_signals(p_project);
 if not coalesce((s->>'covered')::boolean,false) then return jsonb_build_object('run',false,'reason','Sin cobertura local verificada');end if;
 case p_agent
 when 'atlas' then n:=(s->>'sources_pending')::bigint;reason:='Fuentes registradas pendientes de procesar; búsqueda externa no habilitada';
 when 'orion' then n:=(s->>'scores_pending')::bigint;reason:='Evaluaciones con evidencia nueva o actualizada';
 when 'hermes' then n:=(s->>'drafts_missing')::bigint;reason:='Oportunidades compatibles sin borrador';
 when 'iris' then n:=(s->>'followups_missing')::bigint+coalesce((s->'report'->'arm'->>'overdue')::bigint,0);reason:='Seguimientos nuevos o vencidos';
 when 'midas' then n:=(s->>'quotes_review')::bigint;reason:='Respuestas registradas sin presupuesto; revisión económica';
 else return jsonb_build_object('run',false,'reason','Agente no permitido');
 end case;
 return jsonb_build_object('run',n>0,'count',n,'reason',reason);
end $$;
revoke all on function asari_arm.executive_dispatch(text,text) from public,anon,authenticated;
create function asari_arm.executive_report(p_project text,p_period text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare s jsonb; a jsonb; start_at timestamptz; day_ar date:=(now() at time zone 'America/Argentina/Buenos_Aires')::date; v_jobs jsonb; v_history jsonb; v_inbox jsonb:='[]'::jsonb; v_targets jsonb;
begin
 if p_period is null or p_period not in ('day','week','month') then raise exception 'Período inválido' using errcode='22023';end if;
 start_at:=(case p_period when 'day' then day_ar when 'week' then day_ar-6 else date_trunc('month',day_ar::timestamp)::date end)::timestamp at time zone 'America/Argentina/Buenos_Aires';
 s:=asari_arm.executive_signals(p_project);a:=s->'report';
 select jsonb_build_object('completed',count(*) filter(where status='completed' and finished_at>=start_at),'failed',count(*) filter(where status='failed' and finished_at>=start_at),'created',count(*) filter(where created_at>=start_at),'pending',count(*) filter(where status='pending'),'running',count(*) filter(where status='running')) into v_jobs from asari_arm.jobs where project_key=p_project;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.finished_at desc),'[]'::jsonb) into v_history from (select finished_at,result->'arm' as arm,result->'crm' as crm,result->'jobs' as jobs from asari_arm.jobs where project_key=p_project and agent_key='argos' and status='completed' and finished_at>=start_at order by finished_at desc limit 31) x;
 if coalesce((s->>'covered')::boolean,false) then
 v_inbox:=jsonb_build_array(
 jsonb_build_object('module','proyectos','label','Definir objetivo mensual','count',case when (a->>'lead_target')::int=0 then 1 else 0 end),
 jsonb_build_object('module','orion','label','Evidencia institucional pendiente','count',s->'evidence_pending'),
 jsonb_build_object('module','orion','label','Tecnología todavía no confirmada','count',s->'technology_unknown'),
 jsonb_build_object('module','hermes','label','Borradores pendientes de revisión','count',s->'drafts_review'),
 jsonb_build_object('module','iris','label','Seguimientos sin fecha','count',a->'arm'->'unscheduled'),
 jsonb_build_object('module','iris','label','Seguimientos vencidos','count',a->'arm'->'overdue'),
 jsonb_build_object('module','midas','label','Respuestas sin presupuesto','count',s->'quotes_review'),
 jsonb_build_object('module','cross','label','Recomendaciones de venta cruzada','count',s->'cross_pending'));
 end if;
 v_inbox:=v_inbox||jsonb_build_array(jsonb_build_object('module','operaciones','label','Tareas fallidas en el período','count',v_jobs->'failed'));
 select coalesce(jsonb_agg(x),'[]'::jsonb) into v_inbox from jsonb_array_elements(v_inbox) x where (x->>'count')::bigint>0;
 return jsonb_build_object('as_of',now(),'period',p_period,'period_start',start_at,'project',p_project,'report',a,'period_jobs',v_jobs,'history',v_history,'inbox',v_inbox,'dispatch',(select jsonb_agg(jsonb_build_object('agent',x.key,'decision',asari_arm.executive_dispatch(p_project,x.key)) order by x.key) from asari_arm.agents x),'scope_note','Historial de ARGOS registrado durante el período; embudo y cohorte actuales, no reconstruidos retrospectivamente');
end $$;
revoke all on function asari_arm.executive_report(text,text) from public,anon,authenticated;
create function asari_arm.executive_operator(p_project text,p_period text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 return asari_arm.executive_report(p_project,p_period);
end $$;
revoke all on function asari_arm.executive_operator(text,text) from public,anon;
grant execute on function asari_arm.executive_operator(text,text) to authenticated;
create function public.asari_arm_executive(p_project text,p_period text default 'day') returns jsonb language sql security invoker set search_path='' as $$select asari_arm.executive_operator(p_project,p_period);$$;
revoke all on function public.asari_arm_executive(text,text) from public,anon;
grant execute on function public.asari_arm_executive(text,text) to authenticated;
do $$ declare src text; begin
 select pg_get_functiondef('asari_arm.pilot_tick()'::regprocedure) into src;
 if strpos(src,'k:=md5(''asari-arm:remaep:''')=0 or strpos(src,'z->>''state''<>''completed''')=0 then raise exception 'Unexpected pilot';end if;
 src:=replace(src,'k:=md5(''asari-arm:remaep:''','if a.agent not in (''regulus'',''argos'') and (not exists(select 1 from asari_arm.agents ag join asari_arm.project_agents pa on pa.agent_key=ag.key where ag.key=''regulus'' and ag.enabled and ag.handler_ready and pa.project_key=''remaep'' and pa.enabled) or asari_arm.executive_dispatch(''remaep'',a.agent)->>''run'' is distinct from ''true'') then v_rows:=v_rows||jsonb_build_array(jsonb_build_object(''agent'',a.agent,''state'',''skipped'',''reason'',asari_arm.executive_dispatch(''remaep'',a.agent)->>''reason''));continue;end if; k:=md5(''asari-arm:remaep:''');
 src:=replace(src,'z->>''state''<>''completed''','z->>''state'' not in (''completed'',''skipped'')');execute src;
end $$;
do $$ declare src text;begin
 select pg_get_functiondef('asari_arm.coordinate_plan(text)'::regprocedure) into src;
 if strpos(src,'''recommendations'',recommendations,''execution'',''advisory_only''')=0 then raise exception 'Unexpected coordinator';end if;
 src:=replace(src,'''recommendations'',recommendations,''execution'',''advisory_only''','''recommendations'',recommendations,''dispatch'',(select jsonb_agg(jsonb_build_object(''agent'',x.key,''decision'',asari_arm.executive_dispatch(p_project,x.key)) order by x.key) from asari_arm.agents x),''execution'',''supervised_pilot''');
 execute src;
end $$;
