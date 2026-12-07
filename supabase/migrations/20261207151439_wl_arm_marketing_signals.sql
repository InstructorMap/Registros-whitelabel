create function asari_arm.marketing_signals(p_project text) returns jsonb language plpgsql stable set search_path='' as $$
declare t uuid; since_at timestamptz:=now()-interval '7 days'; s jsonb; n int; av int; bv int; ac int; bc int; b2b int; demos int; whatsapp int; lead_sessions int; b2c int; completed int; rec jsonb:='[]'::jsonb; engagement jsonb;
begin
 if p_project is distinct from 'remaep' then return jsonb_build_object('state','blocked');end if;
 select p.tenant_id into t from asari_arm.projects p join public.saas_tenants st on st.id=p.tenant_id where p.key=p_project and p.connector_state='verified' and st.activo and st.slug='remaep';
 if t is null then return jsonb_build_object('state','blocked');end if;
 select count(*) into n from public.wl_marketing_sessions where tenant_id=t and created_at>=since_at;
 select coalesce(jsonb_object_agg(stage,cnt),'{}'::jsonb) into s from (select e.stage,count(*) cnt from public.wl_marketing_stages e join public.wl_marketing_sessions m using(tenant_id,session_id) where m.tenant_id=t and m.created_at>=since_at group by e.stage) x;
 b2b:=coalesce((s->>'b2b-view')::int,0);demos:=coalesce((s->>'b2b-demo')::int,0);whatsapp:=coalesce((s->>'b2b-whatsapp')::int,0);lead_sessions:=coalesce((s->>'b2b-lead-accepted')::int,0);b2c:=coalesce((s->>'b2c-start')::int,0);completed:=coalesce((s->>'b2c-complete')::int,0);
 select count(*) filter(where e.stage='ab-exposure' and e.variant='A'),count(*) filter(where e.stage='ab-exposure' and e.variant='B'),count(*) filter(where e.stage='ab-click' and e.variant='A'),count(*) filter(where e.stage='ab-click' and e.variant='B') into av,bv,ac,bc from public.wl_marketing_stages e join public.wl_marketing_sessions m using(tenant_id,session_id) where m.tenant_id=t and m.created_at>=since_at;
 select jsonb_build_object('events',count(*),'sessions',count(distinct session_id),'clicks',count(*) filter(where kind='click'),'active_seconds',coalesce(sum(amount) filter(where kind='dwell'),0)) into engagement from public.wl_analytics_engagement where tenant_id=t and occurred_at>=since_at;
 if n<30 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','argos','priority','normal','action','validar_captura_marketing','message','Menos de 30 sesiones V4 en 7 días. Verificar captura consentida y ampliar muestra; no concluir caída ni éxito comercial.'));end if;
 if b2b>=30 and demos*4<b2b then rec:=rec||jsonb_build_array(jsonb_build_object('agent','regulus','priority','normal','action','revisar_experiencia_b2b','message','Pocas personalizaciones en relación con vistas institucionales. Revisar visibilidad, carga del logo y usabilidad en celular; la relación no prueba causalidad.'));end if;
 if demos>=20 and whatsapp+lead_sessions<5 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','hermes','priority','normal','action','revisar_propuesta_institucional','message','Revisar borradores de propuesta institucional y claridad del cierre comercial. Los clics no equivalen a conversaciones ni adhesiones.'));end if;
 if b2c>=20 and completed*2<b2c then rec:=rec||jsonb_build_array(jsonb_build_object('agent','regulus','priority','normal','action','revisar_alta_v4','message','Revisar recorrido de matriculación con pruebas aisladas; etapas de alcance, no abandono confirmado ni causalidad.'));end if;
 if av<100 or bv<100 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','hermes','priority','normal','action','mantener_experimento','message','Mantener ambas variantes de CTA sin declarar ganadora. Se requieren al menos 100 exposiciones por variante para revisión exploratoria; no es umbral de significación.'));else rec:=rec||jsonb_build_array(jsonb_build_object('agent','hermes','priority','normal','action','revisar_experimento','message','Comparar tasas de clic de ambas variantes, incertidumbre, dispositivo y canal antes de proponer cambios. No seleccionar automáticamente ni inferir ventas.'));end if;
 return jsonb_build_object('state','ready','since',since_at,'sessions',n,'stages',s,'engagement',engagement,'experiment',jsonb_build_object('A_exposures',av,'B_exposures',bv,'A_clicks',ac,'B_clicks',bc),'recommendations',rec,'scope','Datos agregados consentidos. Umbrales exploratorios, sin automatizar cambios, envíos, selección de ganadores ni atribuir ventas.');
end $$;
revoke all on function asari_arm.marketing_signals(text) from public,anon,authenticated;
grant execute on function asari_arm.marketing_signals(text) to service_role;

CREATE OR REPLACE FUNCTION asari_arm.conversion_advice(p_project text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare f jsonb; v jsonb; started int; inactive int; errors int; rec jsonb:='[]'::jsonb; n int; approved_count int; drafts_count int;
begin
 if p_project is distinct from 'remaep' then return jsonb_build_object('state','blocked');end if;
 f:=asari_arm.funnel_report(p_project,7);
 if f->>'state' is distinct from 'ready' then return jsonb_build_object('state','blocked');end if;
 v:=f->'funnel';started:=(v->>'started')::int;inactive:=(v->>'inactive_incomplete')::int;errors:=(v->>'error_sessions')::int;
 if started<10 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','atlas','priority','normal','action','ampliar_muestra','message','Promover el enlace oficial de inscripción en canales autorizados. Menos de diez inicios observados: no concluir que existe una caída de conversión.'));end if;
 if errors>0 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','argos','priority','alta','action','revisar_errores','message','Revisar errores de envío con pruebas aisladas. La señal no identifica la causa ni a la persona.'));end if;
 if started>=10 and inactive>=3 then
 if (v->>'inactive_step3')::int>=greatest((v->>'inactive_step1')::int,(v->>'inactive_step2')::int) then
 rec:=rec||jsonb_build_array(jsonb_build_object('agent','regulus','priority','alta','action','revisar_documentacion','message','Revisar claridad de requisitos y carga de archivos del paso 3; validar antes de cambiar el formulario.'));
 elsif (v->>'inactive_step2')::int>=(v->>'inactive_step1')::int then
 rec:=rec||jsonb_build_array(jsonb_build_object('agent','regulus','priority','alta','action','revisar_categorias','message','Revisar explicación de categorías y formación en el paso 2.'));
 else rec:=rec||jsonb_build_array(jsonb_build_object('agent','regulus','priority','alta','action','revisar_inicio','message','Revisar claridad y facilidad de uso del primer paso, sin eliminar requisitos obligatorios.'));end if;
 end if;
 select count(*) into n from asari_arm.individual_interest where status in ('new','reviewed') and expires_at>now() and next_review_at<=now();
 if n>0 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','iris','priority','alta','action','revisar_orientacion','message','Revisar solicitudes voluntarias de orientación vencidas; solo responder consultas autorizadas y verificar titularidad.'));end if;
 select count(*) filter(where status='approved'),count(*) filter(where status='draft') into approved_count,drafts_count from asari_arm.individual_campaigns;
 if drafts_count>0 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','hermes','priority','normal','action','revisar_campanas','message','Revisar y aprobar campañas por categoría antes de difundirlas.'));end if;
 if approved_count>0 then rec:=rec||jsonb_build_array(jsonb_build_object('agent','hermes','priority','normal','action','difusion_autorizada','message','Usar los enlaces directos de matriculación de campañas aprobadas únicamente en canales propios o con permiso. No enviar mensajes automáticamente.'));end if;
 rec:=rec||coalesce(asari_arm.marketing_signals(p_project)->'recommendations','[]'::jsonb);
 return jsonb_build_object('marketing_v4',asari_arm.marketing_signals(p_project),'state','ready','days',7,'since',f->'since','sample',started,'inactive',inactive,'errors',errors,'campaigns_approved',approved_count,'campaigns_draft',drafts_count,'recommendations',rec,'scope','Recomendaciones internas por reglas, no cambios automáticos, identificación de visitantes, contacto ni atribución de ingresos. Umbral exploratorio: 10 inicios y 3 inactivos; no constituye evidencia estadística.');
end $function$
;
CREATE OR REPLACE FUNCTION asari_arm.hermes_generate(p_project text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare n int; total int;
begin
 if not exists(select 1 from asari_arm.projects p join asari_arm.hermes_templates t on t.project_key=p.key where p.key=p_project and p.connector_state='verified' and p.connector_kind='local_tenant') then raise exception 'Proyecto no disponible' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('hermes:'||p_project,0));
 with inserted as (
 insert into asari_arm.hermes_drafts(project_key,candidate_id,body,template_version)
 select c.project_key,c.id,asari_arm.hermes_personalized(c.project_key,s.institution,a.recommendation,e.certificate_technology,t.body),t.version from asari_arm.atlas_candidates c
 join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id
 join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id
 join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at
 join asari_arm.hermes_templates t on t.project_key=c.project_key
 where c.project_key=p_project and c.state<>'dismissed' and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean and a.recommendation in ('verify_need','priority_review','complementary_review')
 and not exists(select 1 from asari_arm.iris_followups f where f.project_key=c.project_key and f.candidate_id=c.id and f.status in ('closed','do_not_contact')) and not exists(select 1 from asari_arm.hermes_drafts d where d.project_key=c.project_key and d.candidate_id=c.id)
 order by a.score desc,c.id limit 20 on conflict do nothing returning id,body)
 insert into asari_arm.hermes_history(draft_id,action,actor_id,body) select id,'created',auth.uid(),body from inserted;
 get diagnostics n=row_count;
 select count(*) into total from asari_arm.hermes_drafts where project_key=p_project;
 return jsonb_build_object('state','completed','mode','draft_only','new_drafts',n,'total_drafts',total,'messages_sent',0,'marketing_review',asari_arm.marketing_signals(p_project));
end $function$
;
