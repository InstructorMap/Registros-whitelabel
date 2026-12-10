create or replace function asari_arm.iris_overdue_actions(p_project text) returns integer language plpgsql security invoker set search_path='' as $$
declare n integer;
begin
 perform asari_arm.iris_summary(p_project);
 with decisions as (
 select i.candidate_id,case
 when not coalesce((asari_arm.cross_gate(i.project_key,i.candidate_id)->>'allowed')::boolean,false) or not coalesce(c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review') and a.evidence_version=e.reviewed_at,false) then 'Vencido: revisar evidencia y coordinación. No iniciar contacto.'
 when i.status='replied' then 'Vencido: evaluar respuesta registrada y necesidad comercial; derivar a MIDAS si corresponde.'
 when i.status='awaiting_reply' then 'Vencido: verificar si existe respuesta real. No reenviar automáticamente.'
 when h.status='approved' then 'Vencido: texto aprobado; verificar canal, permiso y coordinación. No enviar automáticamente.'
 when h.status='draft' then 'Vencido: revisar borrador HERMES y decidir su aprobación individual. No enviar automáticamente.'
 else 'Vencido: revisar calificación ORION y preparación de HERMES. No iniciar contacto.'
 end as action
 from asari_arm.iris_followups i
 join asari_arm.atlas_candidates c on c.project_key=i.project_key and c.id=i.candidate_id
 left join asari_arm.orion_assessments a on a.project_key=i.project_key and a.candidate_id=i.candidate_id
 left join asari_arm.orion_evidence e on e.project_key=i.project_key and e.candidate_id=i.candidate_id
 left join asari_arm.hermes_drafts h on h.project_key=i.project_key and h.candidate_id=i.candidate_id
 where i.project_key=p_project and i.agenda_mode='auto' and i.status in ('review','awaiting_reply','replied') and i.next_review_at<now()
 )
 update asari_arm.iris_followups i set next_action=d.action,updated_at=clock_timestamp()
 from decisions d where i.project_key=p_project and i.candidate_id=d.candidate_id and i.agenda_mode='auto' and i.status in ('review','awaiting_reply','replied') and i.next_review_at<now() and i.next_action is distinct from d.action;
 get diagnostics n=row_count;return n;
end $$;
revoke all on function asari_arm.iris_overdue_actions(text) from public,anon,authenticated;
do $$ declare src text; begin
select pg_get_functiondef('asari_arm.iris_review(text)'::regprocedure) into src;
if strpos(src,'scheduled int;')=0 or strpos(src,'scheduled:=asari_arm.iris_auto_agenda(p_project);return')=0 then raise exception 'Unexpected IRIS review definition'; end if;
src:=replace(src,'scheduled int;','scheduled int; overdue_actions int;');
src:=replace(src,'scheduled:=asari_arm.iris_auto_agenda(p_project);return','scheduled:=asari_arm.iris_auto_agenda(p_project);overdue_actions:=asari_arm.iris_overdue_actions(p_project);return');
src:=replace(src,'''scheduled'',scheduled,','''scheduled'',scheduled,''overdue_actions'',overdue_actions,');
execute src;
end $$;
