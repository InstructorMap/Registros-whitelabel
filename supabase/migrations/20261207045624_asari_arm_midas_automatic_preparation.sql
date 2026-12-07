create function asari_arm.midas_ready(p_project text) returns bigint language sql stable security invoker set search_path='' as $$
select count(*) from asari_arm.commercial_requirements r join asari_arm.iris_followups i on i.project_key=r.project_key and i.candidate_id=r.candidate_id and i.status='replied' join asari_arm.midas_rates t on t.project_key=r.project_key join asari_arm.atlas_candidates c on c.project_key=r.project_key and c.id=r.candidate_id and c.state<>'dismissed' join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at and a.recommendation in ('verify_need','priority_review','complementary_review') where r.project_key=p_project and r.permission_confirmed and r.need<>'undetermined' and (r.plan<>'none' or r.seminars+r.courses+r.diplomas+r.technicals>0) and (asari_arm.cross_gate(r.project_key,r.candidate_id)->>'allowed')::boolean and not exists(select 1 from asari_arm.midas_quotes q where q.project_key=r.project_key and q.candidate_id=r.candidate_id);
$$;
revoke all on function asari_arm.midas_ready(text) from public,anon,authenticated;
create function asari_arm.midas_prepare(p_project text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare n int;
begin
 perform pg_advisory_xact_lock(hashtextextended('midas:'||p_project,0));
 with inserted as (
 insert into asari_arm.midas_quotes(project_key,candidate_id,plan,seminars,courses,diplomas,technicals,amount,currency,rate_version,rate_snapshot)
 select r.project_key,r.candidate_id,r.plan,r.seminars,r.courses,r.diplomas,r.technicals,(case r.plan when 'semi' then t.semi when 'annual' then t.annual else 0 end)+r.seminars*t.seminar+r.courses*t.course+r.diplomas*t.diploma+r.technicals*t.technical,t.currency,t.version,to_jsonb(t)
 from asari_arm.commercial_requirements r join asari_arm.iris_followups i on i.project_key=r.project_key and i.candidate_id=r.candidate_id and i.status='replied' join asari_arm.midas_rates t on t.project_key=r.project_key join asari_arm.atlas_candidates c on c.project_key=r.project_key and c.id=r.candidate_id and c.state<>'dismissed' join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id and a.evidence_version=e.reviewed_at and a.recommendation in ('verify_need','priority_review','complementary_review')
 where r.project_key=p_project and r.permission_confirmed and r.need<>'undetermined' and (r.plan<>'none' or r.seminars+r.courses+r.diplomas+r.technicals>0) and (asari_arm.cross_gate(r.project_key,r.candidate_id)->>'allowed')::boolean and not exists(select 1 from asari_arm.midas_quotes q where q.project_key=r.project_key and q.candidate_id=r.candidate_id)
 order by r.recorded_at limit 20 on conflict do nothing returning *)
 insert into asari_arm.midas_history(quote_id,action,actor_id,snapshot) select id,'created',recorded_by,to_jsonb(inserted)-'reviewed_by' from inserted join asari_arm.commercial_requirements r on r.project_key=inserted.project_key and r.candidate_id=inserted.candidate_id;
 get diagnostics n=row_count;
 return asari_arm.midas_review(p_project)||jsonb_build_object('prepared',n,'payments_created',0,'messages_sent',0);
end $$;
revoke all on function asari_arm.midas_prepare(text) from public,anon,authenticated;
do $$ declare src text;begin
 select pg_get_functiondef('asari_arm.executive_dispatch(text,text)'::regprocedure) into src;
 if strpos(src,'n:=(s->>''quotes_review'')::bigint;')=0 then raise exception 'Unexpected dispatch';end if;
 execute replace(src,'n:=(s->>''quotes_review'')::bigint;','n:=asari_arm.midas_ready(p_project);');
 select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
 if strpos(src,'asari_arm.midas_review(j.project_key)')=0 then raise exception 'Unexpected worker';end if;
 execute replace(src,'asari_arm.midas_review(j.project_key)','asari_arm.midas_prepare(j.project_key)');
end $$;
