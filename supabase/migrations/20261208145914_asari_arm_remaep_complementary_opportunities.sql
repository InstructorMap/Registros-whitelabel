alter table asari_arm.atlas_market_profiles add column complementary_need_url text check(complementary_need_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and char_length(complementary_need_url)<=600), add column complementary_need_note text check(char_length(complementary_need_note) between 5 and 350), add constraint atlas_market_complementary_pair check ((complementary_need_url is null)=(complementary_need_note is null));
do $migration$ declare src text;begin
select pg_get_functiondef('asari_arm.remaep_market_score(text,text,text,text,text,text,date,text,text)'::regprocedure) into src;
if strpos(src,'p_technology is distinct from ''digital_confirmed'' and (p_technology=''manual_confirmed'' or p_need=''confirmed'')')=0 then raise exception 'Unexpected score';end if;
execute replace(src,'p_technology is distinct from ''digital_confirmed'' and (p_technology=''manual_confirmed'' or p_need=''confirmed'')','(p_technology=''manual_confirmed'' or p_need=''confirmed'')');
select pg_get_functiondef('asari_arm.orion_evaluate(text)'::regprocedure) into src;
src:=replace(src,'m.segment,m.need_state,m.active_training_url','m.segment,case when m.complementary_need_url is not null then ''confirmed'' when e.certificate_technology=''manual_confirmed'' then ''confirmed'' else ''unknown'' end,m.active_training_url');
src:=replace(src,'when e.certificate_technology=''manual_confirmed'' then ''priority_review''','when e.certificate_technology=''manual_confirmed'' or (c.project_key=''remaep'' and m.complementary_need_url is not null) then ''priority_review''');
execute src;
select pg_get_functiondef('asari_arm.orion_operator(text,text,jsonb)'::regprocedure) into src;
src:=replace(src,'m.commercial_channel_url from asari_arm.atlas_candidates','m.commercial_channel_url,m.complementary_need_url,m.complementary_need_note from asari_arm.atlas_candidates');
src:=replace(src,'recurring_certificates_url,commercial_channel_url)','recurring_certificates_url,commercial_channel_url,complementary_need_url,complementary_need_note)');
src:=replace(src,'nullif(trim(p_payload->''market_profile''->>''commercial_channel_url''),''''))','nullif(trim(p_payload->''market_profile''->>''commercial_channel_url''),''''),nullif(trim(p_payload->''market_profile''->>''complementary_need_url''),''''),nullif(trim(p_payload->''market_profile''->>''complementary_need_note''),''''))');
src:=replace(src,'commercial_channel_url=excluded.commercial_channel_url,observed_at','commercial_channel_url=excluded.commercial_channel_url,complementary_need_url=excluded.complementary_need_url,complementary_need_note=excluded.complementary_need_note,observed_at');
execute src;
select pg_get_functiondef('asari_arm.remaep_segment_draft(text,text,text,text)'::regprocedure) into src;
src:=replace(src,'asari_arm.hermes_personalized(''remaep'',p_institution,''complementary_review'',p_technology,p_template)','''Hola, equipo de ''||p_institution||''. Vimos que ofrecen certificación digital. REMAEP puede complementar su infraestructura con gestión de egresados, credenciales verificables, identidad institucional y convenios de matriculación sujetos a requisitos. Nos gustaría conocer qué funciones ya tienen resueltas y evaluar si existe una oportunidad de colaboración, sin necesidad de sustituir su sistema actual. ¿Les interesaría recibir información? Saludos, equipo REMAEP.''');
execute src;
end $migration$;
