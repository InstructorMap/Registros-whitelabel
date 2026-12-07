create or replace function asari_arm.conversion_advice(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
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
 return jsonb_build_object('state','ready','days',7,'since',f->'since','sample',started,'inactive',inactive,'errors',errors,'campaigns_approved',approved_count,'campaigns_draft',drafts_count,'recommendations',rec,'scope','Recomendaciones internas por reglas, no cambios automáticos, identificación de visitantes, contacto ni atribución de ingresos. Umbral exploratorio: 10 inicios y 3 inactivos; no constituye evidencia estadística.');
end $$;
-- Report campaign-origin sessions, not individual campaign attribution or paid enrollments.
create function asari_arm.campaign_traffic(p_project text,p_days integer) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare t uuid; since_at timestamptz; n bigint; v bigint;
begin
 if p_project is distinct from 'remaep' then return jsonb_build_object('state','blocked');end if;
 if p_days is null or p_days not in (7,30) then raise exception 'Periodo inválido' using errcode='22023';end if;
 select s.id into t from public.saas_tenants s where s.slug='remaep' and s.activo;
 if t is null then return jsonb_build_object('state','blocked');end if;
 since_at:=now()-make_interval(days=>p_days);
 select count(*),count(distinct visitor_id) into n,v from public.wl_analytics_sessions where tenant_id=t and started_at>=since_at and source='campaign';
 return jsonb_build_object('state','ready','days',p_days,'sessions',n,'visitors',v,'scope','Tráfico con consentimiento clasificado como campaña por UTM. Incluye cualquier campaña, no identifica una campaña específica ni atribuye matrículas o cobros.');
end $$;
revoke all on function asari_arm.campaign_traffic(text,integer) from public,anon,authenticated;
-- Reuse existing gated operator and scheduled audit/coordination rather than introducing another service.
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.argos_report(text)'::regprocedure) into src;
if strpos(src,'''conversion_advice'',asari_arm.conversion_advice(p_project)')=0 then raise exception 'Unexpected ARGOS';end if;
execute replace(src,'''conversion_advice'',asari_arm.conversion_advice(p_project)','''conversion_advice'',asari_arm.conversion_advice(p_project),''campaign_traffic'',asari_arm.campaign_traffic(p_project,7)');
end $$;
