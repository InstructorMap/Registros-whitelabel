alter table asari_arm.research_runs add column provider text not null default 'overpass-api.de' check(provider in ('overpass-api.de','overpass.private.coffee'));
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.research_request()'::regprocedure) into src;
if strpos(src,'https://overpass-api.de/api/interpreter')=0 or strpos(src,'started_at>now()-interval ''7 days''')=0 then raise exception 'Unexpected research request';end if;
src:=replace(src,'https://overpass-api.de/api/interpreter','https://overpass.private.coffee/api/interpreter');
src:=replace(src,'(status=''pending'' or started_at>now()-interval ''7 days'')','(status=''pending'' or (started_at>now()-interval ''7 days'' and (provider=''overpass.private.coffee'' or coalesce(http_status,0) not in (502,503,504))))');
src:=replace(src,'(project_key,source,request_id) values(''remaep'',''osm_overpass'',v_request)','(project_key,source,request_id,provider) values(''remaep'',''osm_overpass'',v_request,''overpass.private.coffee'')');execute src;
select pg_get_functiondef('asari_arm.research_ingest(uuid,jsonb)'::regprocedure) into src;
execute replace(src,'if origin not in','if origin is null or origin not in');
select pg_get_functiondef('asari_arm.research_operator(text,text,jsonb)'::regprocedure) into src;
execute replace(src,'select id,source,status,started_at','select id,source,provider,status,started_at');
select pg_get_functiondef('asari_arm.executive_signals(text)'::regprocedure) into src;
if strpos(src,'e.candidate_id is not null and a0.evidence_version is distinct from e.reviewed_at')=0 then raise exception 'Unexpected executive signals';end if;
execute replace(src,'e.candidate_id is not null and a0.evidence_version is distinct from e.reviewed_at','a0.candidate_id is null or a0.evidence_version is distinct from e.reviewed_at');
end $$;
-- Manually verified institutional pages; no claim of automated discovery.
do $$ declare x record; sid uuid; cid uuid;begin
for x in select * from (values
('isparamedico.com.ar','Instituto Superior Paramédico','https://isparamedico.com.ar/course/curso-de-rcp-dea-y-primeros-auxilios/','Publica curso de RCP, DEA y primeros auxilios con certificado. La cámara que lo avala ofrece verificación y descarga digital en su ficha institucional.','digital_confirmed','https://autogestion.camaraargentina.com.ar/publica/versocio/1036'),
('feprargentina.com.ar','FE-PR Argentina','https://feprargentina.com.ar/','Publica capacitación y certificación en emergencias médicas, primeros socorros y rescate. No se comprobó la modalidad de emisión.','unknown',null),
('samue.org.ar','Sociedad Argentina de Medicina de Urgencias y Emergencias','https://samue.org.ar/talleres/manejo-del-shock/','Publica formación en emergencias y un taller que anuncia descarga de certificado digital. Evidencia de oferta publicada, no de uso actual en todos los cursos.','digital_confirmed','https://samue.org.ar/talleres/manejo-del-shock/')
) z(domain,institution,url,note,technology,tech_url) loop
sid:=null;cid:=null;
if exists(select 1 from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where s.domain=x.domain and i.status='do_not_contact') then continue;end if;
insert into asari_arm.atlas_sources(project_key,domain,institution,source_url,evidence) values('remaep',x.domain,x.institution,x.url,x.note) on conflict(project_key,domain) do nothing returning id into sid;
if sid is null then continue;end if;
insert into asari_arm.atlas_candidates(project_key,source_id) values('remaep',sid) returning id into cid;
insert into asari_arm.orion_evidence(project_key,candidate_id,sector_fit,issues_certificates,certificate_technology,source_url,evidence_note,technology_url) values('remaep',cid,'confirmed','confirmed',x.technology,x.url,x.note,x.tech_url);
insert into asari_arm.audit(project_key,agent_key,event,details) values('remaep','atlas','policy_changed',jsonb_build_object('action','manual_public_source_research','source_id',sid));
end loop;
perform asari_arm.orion_evaluate('remaep');
end $$;
