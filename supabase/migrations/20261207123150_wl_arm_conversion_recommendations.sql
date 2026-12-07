create function asari_arm.conversion_advice(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare f jsonb; v jsonb; started int; inactive int; errors int; rec jsonb:='[]'::jsonb; n int;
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
 if exists(select 1 from asari_arm.individual_campaigns where status='draft') then rec:=rec||jsonb_build_array(jsonb_build_object('agent','hermes','priority','normal','action','revisar_campanas','message','Revisar campañas por categoría y priorizar matriculación directa antes de difundirlas.'));end if;
 return jsonb_build_object('state','ready','days',7,'since',f->'since','sample',started,'inactive',inactive,'errors',errors,'recommendations',rec,'scope','Recomendaciones internas por reglas, no cambios automáticos, identificación de visitantes, contacto ni atribución de ingresos. Umbral exploratorio: 10 inicios y 3 inactivos; no constituye evidencia estadística.');
end $$;
revoke all on function asari_arm.conversion_advice(text) from public,anon,authenticated;
-- Private function executes within existing server-side ARM runtime and authorized operator reports.
do $$ declare s text;begin
select pg_get_functiondef('asari_arm.coordinate_plan(text)'::regprocedure) into s;
if strpos(s,'''conversion_note'',')=0 then raise exception 'Unexpected plan';end if;
execute replace(s,'''conversion_note'',','''conversion_advice'',asari_arm.conversion_advice(p_project),''conversion_note'',');
select pg_get_functiondef('asari_arm.argos_report(text)'::regprocedure) into s;
if strpos(s,'''alerts'',v_alerts)')=0 then raise exception 'Unexpected report';end if;
execute replace(s,'''alerts'',v_alerts)','''alerts'',v_alerts,''conversion_advice'',asari_arm.conversion_advice(p_project))');
end $$;
grant execute on function asari_arm.conversion_advice(text) to service_role;
grant execute on function asari_arm.funnel_report(text,integer) to service_role;
grant select on public.wl_analytics_funnel_config to service_role;
grant select on asari_arm.individual_interest,asari_arm.individual_campaigns to service_role;
