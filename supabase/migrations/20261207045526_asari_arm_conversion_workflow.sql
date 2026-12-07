create function asari_arm.hermes_personalized(p_project text,p_institution text,p_recommendation text,p_technology text,p_template text) returns text language sql immutable security invoker set search_path='' as $$
select case when p_project<>'remaep' then replace(p_template,'{{institution}}',p_institution)
 when p_technology='digital_confirmed' then 'Hola, equipo de '||p_institution||'. Desde REMAEP vimos que publican actividades de formación y opciones de certificación digital. Nos gustaría conocer cómo gestionan actualmente la verificación de certificados y los egresados, para evaluar si existe una alternativa complementaria a sus herramientas. ¿Les interesaría conversar sobre esa posibilidad? Saludos, equipo REMAEP.'
 when p_technology='manual_confirmed' then 'Hola, equipo de '||p_institution||'. Desde REMAEP queremos conocer su proceso actual de emisión de certificados y evaluar si la certificación verificable y la gestión digital de egresados podrían simplificarlo. ¿Les interesaría revisar una propuesta adaptada a su modalidad de formación? Saludos, equipo REMAEP.'
 else 'Hola, equipo de '||p_institution||'. Desde REMAEP vimos que ofrecen formación con certificación. Quisiéramos conocer cómo gestionan hoy la emisión, validación y registro de egresados para identificar si nuestras herramientas podrían complementar su trabajo. ¿Les interesaría recibir información? Saludos, equipo REMAEP.' end;
$$;
revoke all on function asari_arm.hermes_personalized(text,text,text,text,text) from public,anon,authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.hermes_generate(text)'::regprocedure) into src;
if strpos(src,'replace(t.body,''{{institution}}'',s.institution)')=0 then raise exception 'Unexpected generator';end if;
src:=replace(src,'replace(t.body,''{{institution}}'',s.institution)','asari_arm.hermes_personalized(c.project_key,s.institution,a.recommendation,e.certificate_technology,t.body)');
src:=replace(src,'f.status=''do_not_contact''','f.status in (''closed'',''do_not_contact'')');
execute src;
end $$;
-- Replace untouched legacy draft text only; do not overwrite human edits or approvals.
with changed as (
 update asari_arm.hermes_drafts h set body=asari_arm.hermes_personalized(c.project_key,s.institution,a.recommendation,e.certificate_technology,t.body),updated_at=clock_timestamp()
 from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at join asari_arm.hermes_templates t on t.project_key=c.project_key
 where h.project_key='remaep' and h.project_key=c.project_key and h.candidate_id=c.id and h.status='draft' and h.body=replace(t.body,'{{institution}}',s.institution) and not exists(select 1 from asari_arm.hermes_history z where z.draft_id=h.id and z.action<>'created') and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean and c.state<>'dismissed' and not exists(select 1 from asari_arm.iris_followups i where i.project_key=c.project_key and i.candidate_id=c.id and i.status in ('closed','do_not_contact')) returning h.id,h.body)
 insert into asari_arm.hermes_history(draft_id,action,actor_id,body) select id,'edited',null,body from changed;
alter table asari_arm.iris_followups add column agenda_mode text not null default 'auto' check(agenda_mode in ('auto','manual'));
update asari_arm.iris_followups set agenda_mode='manual' where next_review_at is not null or exists(select 1 from asari_arm.iris_history h where h.project_key=iris_followups.project_key and h.candidate_id=iris_followups.candidate_id and h.action='schedule');
create function asari_arm.iris_auto_agenda(p_project text) returns integer language plpgsql security invoker set search_path='' as $$
declare n integer;
begin
 with changed as (
 update asari_arm.iris_followups i set next_review_at=case i.status when 'awaiting_reply' then greatest(now(),i.last_contact_at+interval '3 days') when 'replied' then now()+interval '1 day' else now()+interval '2 days' end,
 next_action=case i.status when 'awaiting_reply' then 'Verificar respuesta registrada; no enviar automáticamente' when 'replied' then 'Revisar respuesta y definir propuesta' else 'Revisar evidencia y borrador; no iniciar contacto automáticamente' end,updated_at=clock_timestamp()
 where i.project_key=p_project and i.agenda_mode='auto' and i.status in ('review','awaiting_reply','replied') and i.next_review_at is null and (asari_arm.cross_gate(i.project_key,i.candidate_id)->>'allowed')::boolean
 returning i.project_key,i.candidate_id)
 insert into asari_arm.iris_history(project_key,candidate_id,action,actor_id) select project_key,candidate_id,'schedule',null from changed;
 get diagnostics n=row_count;return n;
end $$;
revoke all on function asari_arm.iris_auto_agenda(text) from public,anon,authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.iris_review(text)'::regprocedure) into src;
if strpos(src,'declare n int; v_summary jsonb;')=0 then raise exception 'Unexpected IRIS';end if;
src:=replace(src,'declare n int; v_summary jsonb;','declare n int; v_summary jsonb; scheduled int;');
src:=replace(src,'return jsonb_build_object(''state'',''completed'',''mode'',''internal_review'',''new_followups'',n','scheduled:=asari_arm.iris_auto_agenda(p_project);return jsonb_build_object(''state'',''completed'',''mode'',''internal_review'',''scheduled'',scheduled,''new_followups'',n');execute src;
select pg_get_functiondef('asari_arm.iris_operator(text,text,jsonb)'::regprocedure) into src;
src:=replace(src,'f0.next_action,f0.updated_at','f0.next_action,f0.agenda_mode,f0.updated_at');
src:=replace(src,'v_status:=''awaiting_reply'';v_contact:=clock_timestamp();v_due:=null;','v_status:=''awaiting_reply'';v_contact:=clock_timestamp();v_due:=v_contact+interval ''3 days'';');
src:=replace(src,'v_status:=''replied'';v_due:=null;','v_status:=''replied'';v_due:=now()+interval ''1 day'';');
src:=replace(src,'set status=v_status,next_review_at=v_due','set agenda_mode=case when p_op=''schedule'' then ''manual'' when p_op in (''contact'',''reply'') then ''auto'' else agenda_mode end,status=v_status,next_review_at=v_due');execute src;
select pg_get_functiondef('asari_arm.executive_dispatch(text,text)'::regprocedure) into src;
src:=replace(src,'coalesce((s->''report''->''arm''->>''overdue'')::bigint,0)','(select count(*) from asari_arm.iris_followups i where i.project_key=p_project and i.agenda_mode=''auto'' and i.next_review_at is null and i.status in (''review'',''awaiting_reply'',''replied'') and (asari_arm.cross_gate(i.project_key,i.candidate_id)->>''allowed'')::boolean)');
src:=replace(src,'Seguimientos nuevos o vencidos','Seguimientos nuevos o sin agenda automática; los vencidos requieren decisión humana');execute src;
end $$;
create table asari_arm.commercial_requirements(
 project_key text not null,candidate_id uuid not null,need text not null check(need in ('certification','visibility','both','undetermined')),plan text not null check(plan in ('none','semi','annual')),
 seminars integer not null check(seminars between 0 and 100000),courses integer not null check(courses between 0 and 100000),diplomas integer not null check(diplomas between 0 and 100000),technicals integer not null check(technicals between 0 and 100000),
 channel text not null check(channel in ('email','whatsapp','meeting','phone','other')),permission_confirmed boolean not null check(permission_confirmed),notes text not null check(char_length(notes) between 5 and 500),
 recorded_by uuid not null,recorded_at timestamptz not null default now(),primary key(project_key,candidate_id),foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id)
);
alter table asari_arm.commercial_requirements enable row level security;
revoke all on asari_arm.commercial_requirements from public,anon,authenticated;
create function asari_arm.commercial_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_id uuid; i asari_arm.iris_followups%rowtype; v_rows jsonb; v_need text; v_plan text; v_s int; v_c int; v_d int; v_t int; v_channel text; v_note text; v_quote jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if not exists(select 1 from asari_arm.projects p where p.key=p_project and p.connector_state='verified' and p.connector_kind='local_tenant') then return jsonb_build_object('state','blocked');end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.institution),'[]'::jsonb) into v_rows from (select i0.candidate_id,s.institution,i0.status,i0.updated_at,r.need,r.plan,r.seminars,r.courses,r.diplomas,r.technicals,r.channel,r.notes,r.recorded_at,q.id as quote_id,q.status as quote_status,(asari_arm.cross_gate(i0.project_key,i0.candidate_id)->>'allowed')::boolean as eligible
 from asari_arm.iris_followups i0 join asari_arm.atlas_candidates c on c.project_key=i0.project_key and c.id=i0.candidate_id join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id left join asari_arm.commercial_requirements r on r.project_key=i0.project_key and r.candidate_id=i0.candidate_id left join asari_arm.midas_quotes q on q.project_key=i0.project_key and q.candidate_id=i0.candidate_id where i0.project_key=p_project and i0.status='replied' order by s.institution limit 100) x;
 return jsonb_build_object('state','ready','items',v_rows,'rates_available',exists(select 1 from asari_arm.midas_rates where project_key=p_project));
 end if;
 v_id:=(p_payload->>'candidate_id')::uuid;
 select * into i from asari_arm.iris_followups f where f.project_key=p_project and f.candidate_id=v_id for update;
 if not found or i.status<>'replied' or asari_arm.cross_gate(p_project,v_id)->>'allowed' is distinct from 'true' then raise exception 'Respuesta comercial no disponible' using errcode='22023';end if;
 if (p_payload->>'expected_updated_at')::timestamptz is distinct from i.updated_at then raise exception 'Seguimiento modificado' using errcode='40001';end if;
 if p_op='record' then
 v_need:=p_payload->>'need';v_plan:=p_payload->>'plan';v_channel:=p_payload->>'channel';v_note:=trim(coalesce(p_payload->>'notes',''));v_s:=(p_payload->>'seminars')::int;v_c:=(p_payload->>'courses')::int;v_d:=(p_payload->>'diplomas')::int;v_t:=(p_payload->>'technicals')::int;
 if p_payload->>'confirmed' is distinct from 'true' or p_payload->>'permitted' is distinct from 'true' then raise exception 'Confirmar respuesta y permiso de contacto' using errcode='22023';end if;
 if v_need is null or v_plan is null or v_s is null or v_c is null or v_d is null or v_t is null or v_channel is null or char_length(v_note) not between 5 and 500 or v_note ~ '@' or (v_need in ('certification','undetermined') and v_plan<>'none') or (v_need in ('visibility','undetermined') and v_s+v_c+v_d+v_t<>0) then raise exception 'Necesidad o cantidades inconsistentes' using errcode='22023';end if;
 insert into asari_arm.commercial_requirements(project_key,candidate_id,need,plan,seminars,courses,diplomas,technicals,channel,permission_confirmed,notes,recorded_by) values(p_project,v_id,v_need,v_plan,v_s,v_c,v_d,v_t,v_channel,true,v_note,auth.uid()) on conflict(project_key,candidate_id) do update set need=excluded.need,plan=excluded.plan,seminars=excluded.seminars,courses=excluded.courses,diplomas=excluded.diplomas,technicals=excluded.technicals,channel=excluded.channel,notes=excluded.notes,recorded_by=excluded.recorded_by,recorded_at=clock_timestamp();
 update asari_arm.iris_followups set next_action='Revisar necesidad declarada y propuesta económica',updated_at=clock_timestamp() where project_key=p_project and candidate_id=v_id;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'midas','policy_changed',auth.uid(),jsonb_build_object('action','requirements_recorded','candidate_id',v_id,'need',v_need));
 return jsonb_build_object('ok',true,'messages_sent',0);
 elsif p_op='quote' then
 select r.need,r.plan,r.seminars,r.courses,r.diplomas,r.technicals into v_need,v_plan,v_s,v_c,v_d,v_t from asari_arm.commercial_requirements r where r.project_key=p_project and r.candidate_id=v_id and r.permission_confirmed;
 if not found or v_need='undetermined' or (v_plan='none' and v_s+v_c+v_d+v_t=0) or not exists(select 1 from asari_arm.midas_rates where project_key=p_project) then raise exception 'Faltan cantidades o aranceles verificados' using errcode='22023';end if;
 v_quote:=asari_arm.midas_operator('create',p_project,jsonb_build_object('candidate_id',v_id,'plan',v_plan,'seminars',v_s,'courses',v_c,'diplomas',v_d,'technicals',v_t));
 return v_quote;
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.commercial_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.commercial_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_commercial(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.commercial_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_commercial(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_commercial(text,text,jsonb) to authenticated;
-- Initialize real internal drafts and schedules only; no external contact.
select asari_arm.hermes_generate('remaep');
select asari_arm.iris_review('remaep');
