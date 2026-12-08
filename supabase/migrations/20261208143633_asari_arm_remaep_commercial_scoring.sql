alter table asari_arm.atlas_market_profiles
 add column active_training_url text check(active_training_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and char_length(active_training_url)<=600),
 add column training_observed_on date,
 add column recurring_certificates_url text check(recurring_certificates_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and char_length(recurring_certificates_url)<=600),
 add column commercial_channel_url text check(commercial_channel_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and char_length(commercial_channel_url)<=600);
create function asari_arm.remaep_market_score(p_fit text,p_cert text,p_technology text,p_segment text,p_need text,p_training_url text,p_training_date date,p_recurrence_url text,p_channel_url text) returns integer
language sql stable security invoker set search_path='' as $$
select case when p_fit is distinct from 'confirmed' then 0 else
20 + case when p_technology is distinct from 'digital_confirmed' and (p_technology='manual_confirmed' or p_need='confirmed') then 35 else 0 end
+ case when p_training_url is not null and p_training_date between current_date-180 and current_date then 15 else 0 end
+ case when p_segment in ('independent_instructor','small_institute') then 15 else 0 end
+ case when p_cert='confirmed' and p_recurrence_url is not null then 10 else 0 end
+ case when p_channel_url is not null then 5 else 0 end end;
$$;
revoke all on function asari_arm.remaep_market_score(text,text,text,text,text,text,date,text,text) from public,anon,authenticated,service_role;
do $migration$ declare src text; begin
select pg_get_functiondef('asari_arm.orion_evaluate(text)'::regprocedure) into src;
if strpos(src,'case when e.sector_fit=''not_fit'' then 0 else')=0 or strpos(src,'and not exists(select 1 from asari_arm.orion_assessments a')=0 then raise exception 'Unexpected Orion definition'; end if;
src:=replace(src,'case when e.sector_fit=''not_fit'' then 0 else (case when e.sector_fit=''confirmed'' then 50 else 0 end)+(case when e.issues_certificates=''confirmed'' then 20 else 0 end)+(case when e.sector_fit=''confirmed'' and e.issues_certificates=''confirmed'' and e.certificate_technology=''manual_confirmed'' then 30 else 0 end) end,','case when c.project_key=''remaep'' then asari_arm.remaep_market_score(e.sector_fit,e.issues_certificates,e.certificate_technology,m.segment,m.need_state,m.active_training_url,m.training_observed_on,m.recurring_certificates_url,m.commercial_channel_url) when e.sector_fit=''not_fit'' then 0 else (case when e.sector_fit=''confirmed'' then 50 else 0 end)+(case when e.issues_certificates=''confirmed'' then 20 else 0 end)+(case when e.sector_fit=''confirmed'' and e.issues_certificates=''confirmed'' and e.certificate_technology=''manual_confirmed'' then 30 else 0 end) end,');
if strpos(src,'asari_arm.remaep_market_score')=0 then raise exception 'Score patch mismatch';end if;
src:=replace(src,'where c.project_key=p_project and c.state<>''dismissed''','left join asari_arm.atlas_market_profiles m on m.project_key=c.project_key and m.candidate_id=c.id
 where c.project_key=p_project and c.state<>''dismissed''');
-- Only first WHERE belongs to the source SELECT. Restore summary query (different alias).
src:=replace(src,'and a.evidence_version is not distinct from e.reviewed_at)','and a.evidence_version is not distinct from e.reviewed_at and (c.project_key<>''remaep'' or a.score=asari_arm.remaep_market_score(e.sector_fit,e.issues_certificates,e.certificate_technology,m.segment,m.need_state,m.active_training_url,m.training_observed_on,m.recurring_certificates_url,m.commercial_channel_url)))');
execute src;
end $migration$;
create function asari_arm.remaep_segment_draft(p_institution text,p_segment text,p_technology text,p_template text) returns text language sql immutable security invoker set search_path='' as $$
select case when p_technology='digital_confirmed' then asari_arm.hermes_personalized('remaep',p_institution,'complementary_review',p_technology,p_template)
when p_segment='independent_instructor' then 'Hola, equipo de '||p_institution||'. Desde REMAEP queremos conocer cómo gestionan los certificados de sus capacitaciones. Ofrecemos herramientas para emitir y verificar certificados mediante QR, conservar registros de egresados y mantener la identidad de cada capacitador. ¿Les interesaría conocer la propuesta y evaluar si se adapta a su actividad? Saludos, equipo REMAEP.'
when p_segment='small_institute' then 'Hola, equipo de '||p_institution||'. REMAEP ofrece herramientas de gestión de certificados y egresados con identidad institucional y verificación QR, sin desarrollar un sistema propio. Nos gustaría conocer su proceso actual y evaluar juntos si podemos simplificarlo. ¿Les interesaría recibir información? Saludos, equipo REMAEP.'
when p_segment in ('training_group','digital_academy') then 'Hola, equipo de '||p_institution||'. Desde REMAEP queremos conocer cómo gestionan las certificaciones de sus capacitaciones y sus registros de egresados. Podemos mostrarles herramientas de emisión, identidad propia y verificación pública para evaluar si complementan su trabajo. ¿Les interesaría conocer la propuesta? Saludos, equipo REMAEP.'
else asari_arm.hermes_personalized('remaep',p_institution,'verify_need',p_technology,p_template) end;
$$;
revoke all on function asari_arm.remaep_segment_draft(text,text,text,text) from public,anon,authenticated,service_role;
do $migration$ declare src text; begin
select pg_get_functiondef('asari_arm.hermes_generate(text)'::regprocedure) into src;
if strpos(src,'asari_arm.hermes_personalized(c.project_key,s.institution,a.recommendation,e.certificate_technology,t.body)')=0 then raise exception 'Unexpected Hermes definition';end if;
src:=replace(src,'asari_arm.hermes_personalized(c.project_key,s.institution,a.recommendation,e.certificate_technology,t.body)','case when c.project_key=''remaep'' then asari_arm.remaep_segment_draft(s.institution,m.segment,e.certificate_technology,t.body) else asari_arm.hermes_personalized(c.project_key,s.institution,a.recommendation,e.certificate_technology,t.body) end');
src:=replace(src,'join asari_arm.hermes_templates t on t.project_key=c.project_key','join asari_arm.hermes_templates t on t.project_key=c.project_key left join asari_arm.atlas_market_profiles m on m.project_key=c.project_key and m.candidate_id=c.id');
execute src;
select pg_get_functiondef('asari_arm.iris_review(text)'::regprocedure) into src;
if strpos(src,'where c.project_key=p_project and c.state<>''dismissed''')=0 then raise exception 'Unexpected Iris definition';end if;
src:=replace(src,'where c.project_key=p_project and c.state<>''dismissed''','where c.project_key=p_project and c.state<>''dismissed'' and (asari_arm.cross_gate(c.project_key,c.id)->>''allowed'')::boolean');
execute src;
end $migration$;
