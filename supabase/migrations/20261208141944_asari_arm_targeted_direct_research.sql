create table asari_arm.atlas_market_profiles (
 project_key text not null, candidate_id uuid not null,
 segment text not null check(segment in ('independent_instructor','small_institute','training_group','digital_academy','large_institution','unknown')),
 need_state text not null default 'unknown' check(need_state in ('unknown','confirmed','digital_present')),
 evidence_url text not null check(evidence_url ~ '^https://[A-Za-z0-9.-]+(/|$)' and char_length(evidence_url)<=600),
 evidence_note text not null check(char_length(evidence_note) between 5 and 350),
 observed_at timestamptz not null default now(),
 primary key(project_key,candidate_id),
 foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id)
);
alter table asari_arm.atlas_market_profiles enable row level security;
revoke all on asari_arm.atlas_market_profiles from public,anon,authenticated;
create function asari_arm.atlas_ingest_direct(p_name text,p_url text,p_note text,p_segment text,p_cert text,p_technology text default 'unknown') returns jsonb
language plpgsql security invoker set search_path='' as $$
declare dom text; sid uuid; cid uuid;
begin
 perform pg_advisory_xact_lock(hashtextextended('asari-arm-policy',0));
 if not asari_arm.research_allowed() then return jsonb_build_object('state','paused');end if;
 dom:=regexp_replace(lower(coalesce(substring(p_url from '^https://([A-Za-z0-9.-]+)(/|$)'),'')),'^www[.]','');
 if dom !~ '^[a-z0-9][a-z0-9.-]{2,150}[a-z0-9]$' or dom like '%..%' or p_url ~ '[[:space:]@?#]' or char_length(p_url)>600 or dom ~ '(^|[.])(facebook|instagram|linkedin|tiktok|youtube|google|whatsapp)[.]' or p_segment not in ('independent_instructor','small_institute','training_group','digital_academy','unknown') or p_cert not in ('confirmed','unknown') or p_technology not in ('unknown','digital_confirmed') then raise exception 'Invalid direct evidence';end if;
 perform pg_advisory_xact_lock(hashtextextended('arm-cross:'||dom,0));
 perform pg_advisory_xact_lock(hashtextextended('atlas-source:remaep',0));
 if exists(select 1 from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where s.domain=dom and i.status='do_not_contact') then return jsonb_build_object('state','excluded');end if;
 insert into asari_arm.atlas_sources(project_key,domain,institution,source_url,evidence) values('remaep',dom,p_name,p_url,p_note) on conflict(project_key,domain) do nothing returning id into sid;
 if sid is null then return jsonb_build_object('state','duplicate');end if;
 insert into asari_arm.atlas_candidates(project_key,source_id) values('remaep',sid) returning id into cid;
 insert into asari_arm.orion_evidence(project_key,candidate_id,sector_fit,issues_certificates,certificate_technology,source_url,evidence_note,technology_url) values('remaep',cid,'confirmed',p_cert,p_technology,p_url,p_note,case when p_technology='digital_confirmed' then p_url else null end);
 insert into asari_arm.atlas_market_profiles(project_key,candidate_id,segment,need_state,evidence_url,evidence_note) values('remaep',cid,p_segment,case when p_technology='digital_confirmed' then 'digital_present' else 'unknown' end,p_url,p_note);
 insert into asari_arm.audit(project_key,agent_key,event,details) values('remaep','atlas','policy_changed',jsonb_build_object('action','direct_public_source_ingest','source_id',sid,'segment',p_segment));
 perform asari_arm.orion_evaluate('remaep');
 return jsonb_build_object('state','inserted','candidate_id',cid);
end $$;
revoke all on function asari_arm.atlas_ingest_direct(text,text,text,text,text,text) from public,anon,authenticated,service_role;

