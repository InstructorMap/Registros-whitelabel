create function asari_arm.acsa_watch_v1(p_today boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 local_now timestamp:=now() at time zone 'America/Argentina/Buenos_Aires';
 d date:=local_now::date;
 due date:=case when not p_today and local_now::time<time '09:05' then d-1 else d end;
 ut date:=(now() at time zone 'UTC')::date;
 errors text[]:='{}'; r record; missing text[]; duplicates int; failed int; done int;
 providers jsonb:='{}'; volume jsonb; funnel jsonb; last_obs timestamptz; waiting int; evidence date; msgs int;
begin
 if not exists(select from asari_arm.policy where singleton and not paused and not outbound_messages and not paid_services and monthly_budget_microusd=0 and not external_ai) then errors:=array_append(errors,'Revisar pausa o política de gasto');end if;
 if not exists(select from cron.job where jobname='arm-acsa-academic-daily' and active and schedule='0 12 * * *') then errors:=array_append(errors,'Revisar programación de las 9');end if;
 if not asari_arm.iris_web_available('acsa') then errors:=array_append(errors,'Canal web de IRIS inactivo');end if;
 with agents as (select unnest(array['regulus','atlas','orion','hermes','iris','midas','argos']) ag),
 counts as (select ag,count(j.id) n,count(j.id) filter(where j.status='completed') c,count(j.id) filter(where j.status='failed') f
 from agents left join asari_arm.jobs j on j.project_key='acsa' and j.agent_key=ag and j.result->>'mode'='academic_rules' and (j.created_at at time zone 'America/Argentina/Buenos_Aires')::date=due group by ag)
 select count(*) filter(where c>0),coalesce(sum(greatest(n-1,0)),0),sum(f),array_agg(ag order by ag) filter(where c=0) into done,duplicates,failed,missing from counts;
 if done<7 then errors:=array_append(errors,'Ciclo incompleto · '||array_to_string(missing,', '));end if;
 if duplicates>0 or failed>0 then errors:=array_append(errors,'Revisar duplicados o fallos');end if;
 for r in select 'Brave' service,enabled,confirmed_until,40 dl,1000 ml,(select count(*) from asari_arm.brave_usage where day_utc=ut) daily,(select count(*) from asari_arm.brave_usage where day_utc between date_trunc('month',ut::timestamp)::date and ut) monthly from asari_arm.brave_control where singleton
 union all select 'Gemini',enabled,confirmed_until,3,30,(select count(*) from asari_arm.gemini_usage where day_utc=ut),(select count(*) from asari_arm.gemini_usage where day_utc between date_trunc('month',ut::timestamp)::date and ut) from asari_arm.gemini_control where singleton
 loop
 providers:=providers||jsonb_build_object(r.service,jsonb_build_object('enabled',r.enabled and coalesce(r.confirmed_until>now(),false),'until',r.confirmed_until,'daily',r.daily,'monthly',r.monthly,'daily_limit',r.dl,'monthly_limit',r.ml));
 if not r.enabled or r.confirmed_until is null or r.confirmed_until<=now() then errors:=array_append(errors,r.service||' sin autorización vigente');
 elsif r.confirmed_until<=now()+interval '7 days' then errors:=array_append(errors,r.service||' vence el '||to_char(r.confirmed_until at time zone 'America/Argentina/Buenos_Aires','DD/MM/YYYY HH24:MI')||' ART');end if;
 if r.daily>=r.dl or r.monthly>=r.ml then errors:=array_append(errors,r.service||' sin cupo disponible');end if;
 end loop;
 if not (providers ?& array['Brave','Gemini']) then errors:=array_append(errors,'Falta configuración de proveedores');end if;
 select max(observed_on) into evidence from asari_arm.academic_market_evidence where project_key='acsa' and observed_on<=d;
 if evidence is null or evidence<due-1 then errors:=array_append(errors,'ATLAS sin evidencia reciente');end if;
 select count(*),count(*) filter(where topic='individual') into waiting,msgs from asari_arm.iris_web_threads where project_key='acsa' and expires_at>now() and status='waiting' and jsonb_array_length(messages)>0;
 for r in select * from (values ('operational',12),('collection',12),('partners',14)) s(kind,expected) loop
 if (select count(*) from asari_arm.external_metric_snapshots where project_key='acsa' and source_ref='yuna:acsa:'||r.kind||'-snapshot:'||due::text)<>r.expected then errors:=array_append(errors,'MIDAS · falta corte completo '||r.kind||' '||due::text);end if;
 end loop;
 select jsonb_object_agg(metric_key,metric_value) into volume from asari_arm.external_metric_snapshots where project_key='acsa' and source_ref in ('yuna:acsa:operational-snapshot:'||due::text,'yuna:acsa:collection-snapshot:'||due::text);
 select observed, (select jsonb_build_object('requests',sum((x->>'requests')::int),'first_paid',sum((x->>'first_paid')::int),'linked',sum((x->>'linked')::int),'applied',sum((x->>'applied')::int),'contracts',sum((x->>'contracts')::int),'paid',sum((x->>'paid')::int)) from jsonb_array_elements(courses) x) into last_obs,funnel from asari_arm.acsa_iris_daily order by observed desc limit 1;
 if last_obs is null or (last_obs at time zone 'America/Argentina/Buenos_Aires')::date<due then errors:=array_append(errors,'Falta informe de conversiones de MIDAS');end if;
 return jsonb_build_object('cycle_day',due,'agents_done',done,'duplicates',duplicates,'failed',failed,'alerts',errors,'providers',providers,'waiting',waiting,'enrollment_questions',msgs,'atlas_date',evidence,'metrics',volume,'funnel',funnel,'observed',last_obs);
end $$;
revoke all on function asari_arm.acsa_watch_v1(boolean) from public,anon,authenticated;
create function public.arm_acsa_watch() returns jsonb language plpgsql security definer set search_path='' as $$
begin
if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Sin acceso';end if;
return asari_arm.acsa_watch_v1();
end $$;
revoke all on function public.arm_acsa_watch() from public,anon;
grant execute on function public.arm_acsa_watch() to authenticated;
do $patch$
declare f text:=pg_get_functiondef('asari_arm.academic_cycle(text)'::regprocedure);
begin
if strpos(f,$old$outcome:=case ag
 when 'regulus' then jsonb_build_object('active_campaign',active,'next_campaign',nxt,'priority','Preparar programa antes de cobrar; revisar resultados de campaña','drafts',draft_count)
 when 'atlas' then jsonb_build_object('evidence',evidence,'evidence_count',jsonb_array_length(evidence),'next_action','Verificar precios y cambios en fuentes oficiales; no hay búsqueda web automática en este ciclo SQL')
 when 'orion' then jsonb_build_object('segments',jsonb_build_array('aspirantes sin formación previa','personal sanitario','primeros respondientes','instituciones'),'interest_sessions',m->'program_sessions','recommendation',case when (m->>'sessions')::int<20 then 'Muestra insuficiente: medir interés antes de optimizar' else 'Comparar sesiones interesadas y zonas de interacción' end)
 when 'midas' then jsonb_build_object('commercial_enabled',false,'recommendation','Descuento inicial solo como simulación; requiere arancel, costos y aprobación','draft_discount_percent',50,'revenue',null)
 when 'hermes' then jsonb_build_object('draft',case when active->>'theme'='christmas' then 'Esta Navidad, regalate un futuro profesional. Conocé nuestra propuesta formativa.' else 'Conocé nuestra propuesta de formación en salud y emergencias.' end,'publication','draft_only','active',active)
 when 'iris' then jsonb_build_object('questions',m->'iris_questions','contact_sessions',m->'contact_sessions','next_action','Orientar con información del plan preliminar; no prometer inscripción, título ni atención clínica','outbound_sent',0)
 else jsonb_build_object('approved_financial_violations',bad_count,'policy_ok',bad_count=0,'campaign',active,'metrics',m,'decision',case when bad_count=0 then 'Campaña informativa compatible con la política' else 'Revisión requerida' end) end;$old$)=0 or strpos(f,'declare m jsonb;')=0 then raise exception 'cycle changed';end if;
f:=replace(f,'declare m jsonb;','declare report jsonb; m jsonb;');
f:=replace(f,$old$outcome:=case ag
 when 'regulus' then jsonb_build_object('active_campaign',active,'next_campaign',nxt,'priority','Preparar programa antes de cobrar; revisar resultados de campaña','drafts',draft_count)
 when 'atlas' then jsonb_build_object('evidence',evidence,'evidence_count',jsonb_array_length(evidence),'next_action','Verificar precios y cambios en fuentes oficiales; no hay búsqueda web automática en este ciclo SQL')
 when 'orion' then jsonb_build_object('segments',jsonb_build_array('aspirantes sin formación previa','personal sanitario','primeros respondientes','instituciones'),'interest_sessions',m->'program_sessions','recommendation',case when (m->>'sessions')::int<20 then 'Muestra insuficiente: medir interés antes de optimizar' else 'Comparar sesiones interesadas y zonas de interacción' end)
 when 'midas' then jsonb_build_object('commercial_enabled',false,'recommendation','Descuento inicial solo como simulación; requiere arancel, costos y aprobación','draft_discount_percent',50,'revenue',null)
 when 'hermes' then jsonb_build_object('draft',case when active->>'theme'='christmas' then 'Esta Navidad, regalate un futuro profesional. Conocé nuestra propuesta formativa.' else 'Conocé nuestra propuesta de formación en salud y emergencias.' end,'publication','draft_only','active',active)
 when 'iris' then jsonb_build_object('questions',m->'iris_questions','contact_sessions',m->'contact_sessions','next_action','Orientar con información del plan preliminar; no prometer inscripción, título ni atención clínica','outbound_sent',0)
 else jsonb_build_object('approved_financial_violations',bad_count,'policy_ok',bad_count=0,'campaign',active,'metrics',m,'decision',case when bad_count=0 then 'Campaña informativa compatible con la política' else 'Revisión requerida' end) end;$old$,$new$if report is null then
 report:=asari_arm.acsa_watch_v1(true);
 report:=jsonb_set(report,'{alerts}',coalesce((select jsonb_agg(x) from jsonb_array_elements_text(report->'alerts') x where x not like 'Ciclo incompleto%'),'[]'::jsonb));
end if;
outcome:=case ag
 when 'regulus' then jsonb_build_object('active_campaign',active,'next_campaign',nxt,'drafts',draft_count,'priority',case when (report#>>'{metrics,collection_open_checkout_orders}')::int>0 then 'Conciliar órdenes abiertas antes de proponer otro pago' when (report->>'waiting')::int>0 then 'Revisar consultas pendientes en IRIS' when report->>'funnel' is null then 'Verificar disponibilidad del informe de MIDAS' when (report#>>'{funnel,linked}')::int=0 then 'Medir cobertura voluntaria sin atribuir ventas anteriores' else 'Revisar etapas pendientes del embudo' end,'funnel',report->'funnel')
 when 'atlas' then jsonb_build_object('evidence',evidence,'evidence_count',jsonb_array_length(evidence),'last_observation',report->'atlas_date','next_action','Contrastar modalidades y precios con fuentes oficiales verificadas por ATLAS')
 when 'orion' then jsonb_build_object('interest_sessions',m->'program_sessions','funnel',report->'funnel','recommendation',case when coalesce((report#>>'{funnel,linked}')::int,0)<10 then 'Muestra limitada para comparar conversiones' else 'Comparar solicitudes sin contrato y contratos sin pago inicial' end)
 when 'midas' then jsonb_build_object('observed',report->'observed','operational',report->'metrics','funnel',report->'funnel','currency','ARS','basis','Cobros verificados en centavos, sin inferir saldo bancario')
 when 'hermes' then jsonb_build_object('draft',case when (report#>>'{metrics,collection_open_checkout_orders}')::int>0 then 'Antes de repetir un pago, revisá Mis obligaciones en el campus. ¿En qué paso necesitás ayuda?' else '¿Qué curso te interesa? Podemos orientarte sobre el programa, la inscripción y las cuotas.' end,'publication','draft_only','active',active)
 when 'iris' then jsonb_build_object('questions',m->'iris_questions','waiting',report->'waiting','enrollment_questions',report->'enrollment_questions','next_action','Responder en el chat autorizado con revisión humana','outbound_sent',0)
 else jsonb_build_object('approved_financial_violations',bad_count,'policy_ok',bad_count=0,'campaign',active,'metrics',m,'providers',report->'providers','alerts',report->'alerts','decision',case when bad_count=0 and jsonb_array_length(report->'alerts')=0 then 'Controles previos superados' else 'Revisar alertas' end) end;$new$);
execute f;
end $patch$;
select asari_arm.acsa_watch_v1();