create function asari_arm.conversion_handoff(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare c record; h asari_arm.hermes_drafts%rowtype; i asari_arm.iris_followups%rowtype; cid uuid; question text; body text; v_next_action text; channel text; apply_agenda boolean;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if p_op not in ('preview','apply','manual_packet') then raise exception 'Operación inválida' using errcode='22023';end if;
 cid:=(p_payload->>'candidate_id')::uuid;
 perform pg_advisory_xact_lock_shared(hashtextextended('asari-arm-policy',0));
 if not asari_arm.gemini_allowed() then raise exception 'Piloto no disponible' using errcode='22023';end if;
 select s.institution,e.reviewed_at,e.certificate_technology into c from asari_arm.atlas_candidates a join asari_arm.atlas_sources s on s.project_key=a.project_key and s.id=a.source_id join asari_arm.orion_evidence e on e.project_key=a.project_key and e.candidate_id=a.id join asari_arm.orion_assessments o on o.project_key=a.project_key and o.candidate_id=a.id and o.evidence_version=e.reviewed_at where a.project_key='remaep' and a.id=cid and a.state<>'dismissed' and o.recommendation in ('verify_need','priority_review','complementary_review');
 if not found then raise exception 'Evidencia vigente requerida' using errcode='22023';end if;
 select * into h from asari_arm.hermes_drafts where project_key='remaep' and candidate_id=cid for update;
 if not found then raise exception 'Borrador no disponible' using errcode='22023';end if;
 select * into i from asari_arm.iris_followups where project_key='remaep' and candidate_id=cid for update;
 if not found or i.status in ('closed','do_not_contact') then raise exception 'Seguimiento no disponible' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('arm-cross:'||asari_arm.cross_domain('remaep',cid),0));
 if asari_arm.cross_gate('remaep',cid)->>'allowed' is distinct from 'true' then raise exception 'Exclusión o coordinación activa' using errcode='22023';end if;
 if p_op='manual_packet' then
 if h.status<>'approved' or i.status<>'review' or i.last_contact_at is not null or (p_payload->>'expected_updated_at')::timestamptz is distinct from h.updated_at or p_payload->>'permitted' is distinct from 'true' then raise exception 'Texto aprobado y permiso verificado requeridos' using errcode='22023';end if;
 channel:=p_payload->>'channel';if channel is null or channel not in ('email','whatsapp') then raise exception 'Canal inválido' using errcode='22023';end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','hermes','policy_changed',auth.uid(),jsonb_build_object('action','manual_packet_prepared','candidate_id',cid,'channel',channel,'messages_sent',0));
 return jsonb_build_object('body',h.body,'channel',channel,'messages_sent',0);
 end if;
 if h.status<>'draft' or i.status<>'review' or i.last_contact_at is not null then raise exception 'Solo borradores pendientes sin contacto previo' using errcode='22023';end if;
 question:=trim(coalesce(p_payload->>'question',''));
 if char_length(question) not between 12 and 220 or question ~ '[[:cntrl:]@0-9<>]' or question ~* '(https?[:/]|www[.])' or right(question,1)<>'?' then raise exception 'Pregunta de diagnóstico inválida' using errcode='22023';end if;
 body:='Hola, equipo de '||c.institution||'. Desde REMAEP ofrecemos herramientas de emisión y verificación digital de certificados y gestión de egresados. '||case c.certificate_technology when 'digital_confirmed' then 'Nos gustaría evaluar si nuestras herramientas pueden complementar su sistema actual. ' when 'manual_confirmed' then 'Nos gustaría evaluar una transición digital adaptada a su modalidad de trabajo. ' else 'Nos gustaría conocer su modalidad actual, sin asumir que necesitan cambiarla. ' end||question||' Saludos, equipo REMAEP.';
 v_next_action:='Revisar borrador HERMES y validar permiso antes de cualquier contacto';
 apply_agenda:=i.agenda_mode='auto';
 if p_op='preview' then return jsonb_build_object('candidate_id',cid,'institution',c.institution,'current_body',h.body,'proposed_body',body,'draft_version',h.updated_at,'iris_version',i.updated_at,'evidence_version',c.reviewed_at,'agenda_changes',apply_agenda,'next_action',case when apply_agenda then v_next_action else i.next_action end,'next_review_at',i.next_review_at);end if;
 if p_payload->>'reviewed' is distinct from 'true' or p_payload->>'proposed_body' is distinct from body or (p_payload->>'draft_version')::timestamptz is distinct from h.updated_at or (p_payload->>'iris_version')::timestamptz is distinct from i.updated_at or (p_payload->>'evidence_version')::timestamptz is distinct from c.reviewed_at then raise exception 'Revisión vencida o modificada' using errcode='40001';end if;
 perform asari_arm.hermes_operator('edit','remaep',jsonb_build_object('id',h.id,'expected_updated_at',h.updated_at,'body',body));
 if apply_agenda then
 update asari_arm.iris_followups set next_action=v_next_action,next_review_at=coalesce(i.next_review_at,now()+interval '2 days'),updated_at=clock_timestamp() where project_key='remaep' and candidate_id=cid;
 insert into asari_arm.iris_history(project_key,candidate_id,actor_id,action) values('remaep',cid,auth.uid(),'schedule');
 end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','orion','policy_changed',auth.uid(),jsonb_build_object('action','reviewed_advisory_handoff','candidate_id',cid,'agenda_updated',apply_agenda,'messages_sent',0));
 return jsonb_build_object('ok',true,'agenda_updated',apply_agenda,'messages_sent',0);
end $$;
revoke all on function asari_arm.conversion_handoff(text,jsonb) from public,anon;
grant execute on function asari_arm.conversion_handoff(text,jsonb) to authenticated;
create function public.asari_arm_conversion_handoff(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.conversion_handoff(p_op,p_payload);$$;
revoke all on function public.asari_arm_conversion_handoff(text,jsonb) from public,anon;
grant execute on function public.asari_arm_conversion_handoff(text,jsonb) to authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.hermes_operator(text,text,jsonb)'::regprocedure) into src;
if strpos(src,'select d0.id,d0.body')=0 then raise exception 'Unexpected HERMES';end if;
execute replace(src,'select d0.id,d0.body','select d0.id,d0.candidate_id,d0.body');
end $$;
