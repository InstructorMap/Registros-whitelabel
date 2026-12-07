create table asari_arm.gemini_control(singleton boolean primary key default true check(singleton),enabled boolean not null default false,confirmed_until timestamptz,confirmed_by uuid,confirmed_at timestamptz);
insert into asari_arm.gemini_control(singleton) values(true);
create table asari_arm.gemini_usage(id uuid primary key default gen_random_uuid(),day_utc date not null,candidate_id uuid not null,project_key text not null check(project_key='remaep'),reserved_at timestamptz not null default now(),foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id));
create index gemini_usage_day on asari_arm.gemini_usage(day_utc);
alter table asari_arm.gemini_control enable row level security;
alter table asari_arm.gemini_usage enable row level security;
revoke all on asari_arm.gemini_control,asari_arm.gemini_usage from public,anon,authenticated;
create function asari_arm.gemini_allowed() returns boolean language sql stable security invoker set search_path='' as $$
select asari_arm.research_allowed() and exists(select 1 from asari_arm.agents a join asari_arm.project_agents pa on pa.agent_key=a.key where a.key='orion' and a.enabled and a.handler_ready and pa.project_key='remaep' and pa.enabled);
$$;
revoke all on function asari_arm.gemini_allowed() from public,anon,authenticated;
create function asari_arm.gemini_operator(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg asari_arm.gemini_control%rowtype; d date:=(now() at time zone 'UTC')::date; daily int; monthly int; cid uuid; facts jsonb; candidates jsonb;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 perform pg_advisory_xact_lock_shared(hashtextextended('asari-arm-policy',0));
 perform pg_advisory_xact_lock(hashtextextended('asari-arm-gemini',0));
 select * into cfg from asari_arm.gemini_control where singleton;
 select count(*) filter(where day_utc=d),count(*) into daily,monthly from asari_arm.gemini_usage where day_utc>=date_trunc('month',d::timestamp)::date and day_utc<date_trunc('month',d::timestamp)::date+interval '1 month';
 if p_op='status' then
 select coalesce(jsonb_agg(to_jsonb(z) order by z.institution),'[]'::jsonb) into candidates from (select c.id as candidate_id,s.institution from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at where c.project_key='remaep' and c.state<>'dismissed' and e.sector_fit='confirmed' and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean and not exists(select 1 from asari_arm.iris_followups i where i.project_key=c.project_key and i.candidate_id=c.id and i.status in ('closed','do_not_contact')) order by s.institution limit 100) z;
 return jsonb_build_object('state','ready','enabled',cfg.enabled and coalesce(cfg.confirmed_until>now(),false),'allowed',asari_arm.gemini_allowed(),'confirmed_until',cfg.confirmed_until,'daily',daily,'monthly',monthly,'daily_limit',3,'monthly_limit',30,'candidates',candidates,'scope','anonymous_public_evidence_only');
 elsif p_op='enable' then
 if p_payload->>'free_project' is distinct from 'true' or p_payload->>'no_billing' is distinct from 'true' or p_payload->>'public_only' is distinct from 'true' or not asari_arm.gemini_allowed() then raise exception 'Confirmar proyecto gratuito sin facturación y alcance público' using errcode='22023';end if;
 update asari_arm.gemini_control set enabled=true,confirmed_by=auth.uid(),confirmed_at=now(),confirmed_until=least((select expires_at from asari_arm.pilot where singleton),(date_trunc('month',now() at time zone 'UTC')+interval '1 month') at time zone 'UTC') where singleton;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','orion','policy_changed',auth.uid(),jsonb_build_object('action','gemini_anonymous_advisory_enabled','daily_limit',3,'monthly_limit',30));
 return jsonb_build_object('state','enabled');
 elsif p_op='disable' then
 update asari_arm.gemini_control set enabled=false where singleton;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','orion','policy_changed',auth.uid(),jsonb_build_object('action','gemini_anonymous_advisory_disabled'));
 return jsonb_build_object('state','disabled');
 elsif p_op='reserve' then
 if not asari_arm.gemini_allowed() or not cfg.enabled or cfg.confirmed_until is null or cfg.confirmed_until<=now() then return jsonb_build_object('state','disabled');end if;
 if daily>=3 or monthly>=30 then return jsonb_build_object('state','rate_limited');end if;
 cid:=(p_payload->>'candidate_id')::uuid;
 select jsonb_build_object('sector_fit',e.sector_fit,'certificates',e.issues_certificates,'technology',e.certificate_technology)
 into facts from asari_arm.atlas_candidates c join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at
 where c.project_key='remaep' and c.id=cid and c.state<>'dismissed' and e.sector_fit='confirmed' and (asari_arm.cross_gate(c.project_key,c.id)->>'allowed')::boolean and not exists(select 1 from asari_arm.iris_followups i where i.project_key=c.project_key and i.candidate_id=c.id and i.status in ('closed','do_not_contact'));
 if facts is null then raise exception 'Evidencia vigente requerida' using errcode='22023';end if;
 insert into asari_arm.gemini_usage(day_utc,project_key,candidate_id) values(d,'remaep',cid);
 return jsonb_build_object('state','reserved','facts',facts,'daily',daily+1,'monthly',monthly+1);
 end if;
 raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.gemini_operator(text,jsonb) from public,anon;
grant execute on function asari_arm.gemini_operator(text,jsonb) to authenticated;
create function public.asari_arm_gemini(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.gemini_operator(p_op,p_payload);$$;
revoke all on function public.asari_arm_gemini(text,jsonb) from public,anon;
grant execute on function public.asari_arm_gemini(text,jsonb) to authenticated;
