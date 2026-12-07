create index arm_atlas_domain_global on asari_arm.atlas_sources(domain,project_key);
create table asari_arm.cross_reviews(
 origin_project text not null,candidate_id uuid not null,target_project text not null references asari_arm.projects(key),
 decision text not null check(decision in ('review','dismissed')),reviewed_by uuid not null,reviewed_at timestamptz not null default now(),
 primary key(origin_project,candidate_id,target_project),foreign key(origin_project,candidate_id) references asari_arm.atlas_candidates(project_key,id),
 check(origin_project<>target_project)
);
alter table asari_arm.cross_reviews enable row level security;
revoke all on asari_arm.cross_reviews from public,anon,authenticated;
create function asari_arm.cross_domain(p_project text,p_candidate uuid) returns text language sql stable security invoker set search_path='' as $$
 select s.domain from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id where c.project_key=p_project and c.id=p_candidate;
$$;
revoke all on function asari_arm.cross_domain(text,uuid) from public,anon,authenticated;
create function asari_arm.cross_gate(p_project text,p_candidate uuid) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare v_domain text; v_owner text; v_excluded boolean; v_other boolean; v_recent boolean; v_count integer;
begin
 v_domain:=asari_arm.cross_domain(p_project,p_candidate);
 if v_domain is null then return jsonb_build_object('allowed',false,'reason','unknown_domain');end if;
 select c.project_key into v_owner from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id where s.domain=v_domain and c.state<>'dismissed' order by c.created_at,c.id limit 1;
 select count(distinct c.project_key),coalesce(bool_or(i.status='do_not_contact'),false),coalesce(bool_or(c.project_key<>p_project and h.status='approved'),false),coalesce(bool_or(c.project_key<>p_project and i.last_contact_at>=now()-interval '30 days'),false)
 into v_count,v_excluded,v_other,v_recent from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id left join asari_arm.hermes_drafts h on h.project_key=c.project_key and h.candidate_id=c.id where s.domain=v_domain;
 return jsonb_build_object('domain',v_domain,'owner',v_owner,'projects',v_count,'excluded',v_excluded,'other_approved',v_other,'other_recent_contact',v_recent,'allowed',v_owner=p_project and not v_excluded and not v_other and not v_recent,'reason',case when v_excluded then 'excluded' when v_other then 'other_approved' when v_recent then 'other_recent_contact' when v_owner is distinct from p_project then 'other_owner' else 'review_only' end);
end $$;
revoke all on function asari_arm.cross_gate(text,uuid) from public,anon,authenticated;
create function asari_arm.cross_approval_guard() returns trigger language plpgsql security invoker set search_path='' as $$
declare v_domain text; v_gate jsonb;
begin
 if new.status='approved' and (tg_op='INSERT' or old.status is distinct from 'approved') then
 v_domain:=asari_arm.cross_domain(new.project_key,new.candidate_id);
 if v_domain is null then raise exception 'Dominio no disponible' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('arm-cross:'||v_domain,0));
 v_gate:=asari_arm.cross_gate(new.project_key,new.candidate_id);
 if v_gate->>'allowed' is distinct from 'true' then raise exception 'Coordinación multiplataforma: aprobación bloqueada' using errcode='22023';end if;
 end if;
 return new;
end $$;
revoke all on function asari_arm.cross_approval_guard() from public,anon,authenticated;
create trigger arm_cross_hermes_approve before insert or update of status on asari_arm.hermes_drafts for each row execute function asari_arm.cross_approval_guard();
create trigger arm_cross_midas_approve before insert or update of status on asari_arm.midas_quotes for each row execute function asari_arm.cross_approval_guard();
create function asari_arm.cross_iris_lock() returns trigger language plpgsql security invoker set search_path='' as $$
declare v_domain text;
begin
 v_domain:=asari_arm.cross_domain(new.project_key,new.candidate_id);
 if v_domain is not null then perform pg_advisory_xact_lock(hashtextextended('arm-cross:'||v_domain,0));end if;return new;
end $$;
revoke all on function asari_arm.cross_iris_lock() from public,anon,authenticated;
create trigger arm_cross_iris_coordination before insert or update of status,last_contact_at on asari_arm.iris_followups for each row execute function asari_arm.cross_iris_lock();
create function asari_arm.cross_opportunities(p_project text) returns table(origin_project text,candidate_id uuid,target_project text,institution text,domain text,reason text,decision text,gate jsonb) language sql stable security invoker set search_path='' as $$
 select c.project_key,c.id,'white-label'::text,s.institution,s.domain,'Evaluar digitalización y gestión de certificados; necesidad no confirmada'::text,coalesce(r.decision,'pending'),asari_arm.cross_gate(c.project_key,c.id)
 from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id
 join asari_arm.projects p on p.key=c.project_key and p.connector_state='verified' and p.connector_kind='local_tenant'
 join asari_arm.projects target on target.key='white-label' and target.connector_state='verified'
 join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id
 join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at
 left join asari_arm.cross_reviews r on r.origin_project=c.project_key and r.candidate_id=c.id and r.target_project='white-label'
 where (p_project='white-label' or c.project_key=p_project) and c.state<>'dismissed' and e.sector_fit='confirmed' and e.issues_certificates='confirmed' and a.recommendation in ('verify_need','priority_review','complementary_review');
$$;
revoke all on function asari_arm.cross_opportunities(text) from public,anon,authenticated;
create function asari_arm.cross_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_rows jsonb; v_domains jsonb; v_total bigint; v_origin text; v_target text; v_id uuid; v_decision text; v_gate jsonb; v_domain text;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if not exists(select 1 from asari_arm.projects p where p.key=p_project and p.connector_state='verified' and p.connector_kind in ('local_tenant','local_platform')) then return jsonb_build_object('state','blocked','note','Conector no disponible');end if;
 if p_op='list' then
 select count(*) into v_total from asari_arm.cross_opportunities(p_project);
 select coalesce(jsonb_agg(to_jsonb(x) order by x.institution,x.origin_project),'[]'::jsonb) into v_rows from (select * from asari_arm.cross_opportunities(p_project) order by institution,origin_project limit 100) x;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.domain),'[]'::jsonb) into v_domains from (select s.domain,array_agg(distinct c.project_key order by c.project_key) as projects,count(distinct c.project_key) as project_count,coalesce(bool_or(i.status='do_not_contact'),false) as excluded,max(i.last_contact_at) as last_contact_at from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where p_project='white-label' or exists(select 1 from asari_arm.atlas_sources s0 where s0.project_key=p_project and s0.domain=s.domain) group by s.domain having count(distinct c.project_key)>1 order by s.domain limit 100) x;
 return jsonb_build_object('state','ready','items',v_rows,'total',v_total,'shared_domains',v_domains,'note','Recomendaciones internas, no autorización de contacto. Coincidencia por dominio; requiere validación humana. No se transfieren prospectos ni datos personales.');
 elsif p_op='decide' then
 v_origin:=p_payload->>'origin_project';v_target:=p_payload->>'target_project';v_id:=(p_payload->>'candidate_id')::uuid;v_decision:=p_payload->>'decision';
 if v_decision is null or v_decision not in ('review','dismissed') or not exists(select 1 from asari_arm.cross_opportunities(p_project) x where x.origin_project=v_origin and x.candidate_id=v_id and x.target_project=v_target) then raise exception 'Recomendación no disponible' using errcode='22023';end if;
 v_domain:=asari_arm.cross_domain(v_origin,v_id);perform pg_advisory_xact_lock(hashtextextended('arm-cross:'||v_domain,0));v_gate:=asari_arm.cross_gate(v_origin,v_id);
 if v_decision='review' and v_gate->>'excluded'='true' then raise exception 'Exclusión activa' using errcode='22023';end if;
 insert into asari_arm.cross_reviews(origin_project,candidate_id,target_project,decision,reviewed_by) values(v_origin,v_id,v_target,v_decision,auth.uid()) on conflict(origin_project,candidate_id,target_project) do update set decision=excluded.decision,reviewed_by=excluded.reviewed_by,reviewed_at=clock_timestamp();
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(v_origin,'regulus','policy_changed',auth.uid(),jsonb_build_object('action','cross_review','candidate_id',v_id,'target',v_target,'decision',v_decision));
 return jsonb_build_object('ok',true,'decision',v_decision,'messages_sent',0);
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.cross_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.cross_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_cross(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.cross_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_cross(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_cross(text,text,jsonb) to authenticated;
do $$ declare src text;begin
 select pg_get_functiondef('asari_arm.hermes_operator(text,text,jsonb)'::regprocedure) into src;
 if strpos(src,'(c.state<>''dismissed'' and not exists')=0 then raise exception 'Unexpected HERMES list';end if;
 execute replace(src,'(c.state<>''dismissed'' and not exists','(c.state<>''dismissed'' and (asari_arm.cross_gate(c.project_key,c.id)->>''allowed'')::boolean and not exists');
 select pg_get_functiondef('asari_arm.hermes_generate(text)'::regprocedure) into src;
 if strpos(src,'where c.project_key=p_project and c.state<>''dismissed''')=0 then raise exception 'Unexpected HERMES generator';end if;
 execute replace(src,'where c.project_key=p_project and c.state<>''dismissed''','where c.project_key=p_project and c.state<>''dismissed'' and (asari_arm.cross_gate(c.project_key,c.id)->>''allowed'')::boolean');
 select pg_get_functiondef('asari_arm.midas_operator(text,text,jsonb)'::regprocedure) into src;
 if strpos(src,'coalesce(i.status,''review'') not in (''closed'',''do_not_contact'') and c.state<>''dismissed''')=0 then raise exception 'Unexpected MIDAS list';end if;
 execute replace(src,'coalesce(i.status,''review'') not in (''closed'',''do_not_contact'') and c.state<>''dismissed''','coalesce(i.status,''review'') not in (''closed'',''do_not_contact'') and (asari_arm.cross_gate(c.project_key,c.id)->>''allowed'')::boolean and c.state<>''dismissed''');
end $$;
