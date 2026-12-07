do $$ declare src text; begin
select pg_get_functiondef('asari_arm.hermes_generate(text)'::regprocedure) into src;
if strpos(src,'and not exists(select 1 from asari_arm.hermes_drafts d')=0 then raise exception 'Unexpected generator';end if;
execute replace(src,'and not exists(select 1 from asari_arm.hermes_drafts d','and not exists(select 1 from asari_arm.iris_followups f where f.project_key=c.project_key and f.candidate_id=c.id and f.status=''do_not_contact'') and not exists(select 1 from asari_arm.hermes_drafts d');
select pg_get_functiondef('asari_arm.hermes_operator(text,text,jsonb)'::regprocedure) into src;
if strpos(src,'(c.state<>''dismissed'' and a.recommendation')=0 or strpos(src,'v_status:=''approved'';v_action:=''approved'';')=0 then raise exception 'Unexpected operator';end if;
src:=replace(src,'(c.state<>''dismissed'' and a.recommendation','(c.state<>''dismissed'' and not exists(select 1 from asari_arm.iris_followups f where f.project_key=c.project_key and f.candidate_id=c.id and f.status=''do_not_contact'') and a.recommendation');
src:=replace(src,'v_status:=''approved'';v_action:=''approved'';','if exists(select 1 from asari_arm.iris_followups f where f.project_key=p_project and f.candidate_id=d.candidate_id and f.status=''do_not_contact'') then raise exception ''Exclusión de contacto activa'' using errcode=''22023'';end if; v_status:=''approved'';v_action:=''approved'';');
execute src;
end $$;
