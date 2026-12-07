create table asari_arm.midas_rates (
 project_key text primary key references asari_arm.projects(key),version integer not null check(version>0),currency text not null check(currency='ARS'),
 semi bigint not null check(semi>=0),annual bigint not null check(annual>=0),seminar bigint not null check(seminar>=0),course bigint not null check(course>=0),diploma bigint not null check(diploma>=0),technical bigint not null check(technical>=0),source_path text not null,checked_at timestamptz not null default now()
);
insert into asari_arm.midas_rates(project_key,version,currency,semi,annual,seminar,course,diploma,technical,source_path) values('remaep',1,'ARS',1500000,2500000,3000,25000,40000,80000,'alianzas.html');
create table asari_arm.midas_quotes(
 id uuid primary key default gen_random_uuid(),project_key text not null,candidate_id uuid not null,
 status text not null default 'draft' check(status in ('draft','approved','rejected')),
 plan text not null check(plan in ('none','semi','annual')),
 seminars integer not null check(seminars between 0 and 100000),courses integer not null check(courses between 0 and 100000),diplomas integer not null check(diplomas between 0 and 100000),technicals integer not null check(technicals between 0 and 100000),
 amount bigint not null check(amount>0),currency text not null check(currency='ARS'),rate_version integer not null,rate_snapshot jsonb not null,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),reviewed_by uuid,reviewed_at timestamptz,
 unique(project_key,candidate_id),foreign key(project_key,candidate_id) references asari_arm.atlas_candidates(project_key,id),
 check((status='draft' and reviewed_by is null and reviewed_at is null) or (status in ('approved','rejected') and reviewed_by is not null and reviewed_at is not null))
);
create table asari_arm.midas_history(
 id uuid primary key default gen_random_uuid(),quote_id uuid not null references asari_arm.midas_quotes(id),action text not null check(action in ('created','edited','approved','rejected','reopened')),actor_id uuid not null,snapshot jsonb not null,created_at timestamptz not null default now()
);
create index midas_history_lookup on asari_arm.midas_history(quote_id,created_at desc);
alter table asari_arm.midas_rates enable row level security;
alter table asari_arm.midas_quotes enable row level security;
alter table asari_arm.midas_history enable row level security;
revoke all on asari_arm.midas_rates,asari_arm.midas_quotes,asari_arm.midas_history from public,anon,authenticated;
create function asari_arm.midas_review(p_project text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare v_counts jsonb; v_rates asari_arm.midas_rates%rowtype; v_candidates jsonb;
begin
 select r.* into v_rates from asari_arm.midas_rates r join asari_arm.projects p on p.key=r.project_key and p.connector_state='verified' join public.saas_tenants s on s.id=p.tenant_id and s.activo where r.project_key=p_project;
 if not found then return jsonb_build_object('state','completed','mode','rates_unverified','note','Sin aranceles verificados para este proyecto','confirmed_revenue',null);end if;
 select jsonb_build_object('drafts',count(*) filter(where q.status='draft'),'approved',count(*) filter(where q.status='approved'),'rejected',count(*) filter(where q.status='rejected'),'draft_amount',coalesce(sum(q.amount) filter(where q.status='draft'),0),'approved_amount',coalesce(sum(q.amount) filter(where q.status='approved'),0)) into v_counts from asari_arm.midas_quotes q where q.project_key=p_project and not exists(select 1 from asari_arm.iris_followups i where i.project_key=q.project_key and i.candidate_id=q.candidate_id and i.status in ('closed','do_not_contact'));
 select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into v_candidates from (select c.id,s.institution,a.score,i.status as followup_status from asari_arm.atlas_candidates c join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id and a.evidence_version=e.reviewed_at left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where c.project_key=p_project and c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review') and coalesce(i.status,'review') not in ('closed','do_not_contact') and not exists(select 1 from asari_arm.midas_quotes q where q.project_key=c.project_key and q.candidate_id=c.id) order by a.score desc,c.id limit 100) x;
 return jsonb_build_object('state','completed','mode','quote_preview','rates',to_jsonb(v_rates),'summary',v_counts,'candidates',v_candidates,'confirmed_revenue',null,'note','Los volúmenes deben ser aportados por un operador; valores de referencia sujetos a revisión e IPC. No constituyen ventas ni cobros.');
end $$;
revoke all on function asari_arm.midas_review(text) from public,anon,authenticated;
create function asari_arm.midas_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare q asari_arm.midas_quotes%rowtype; r asari_arm.midas_rates%rowtype; v_id uuid; v_cid uuid; v_plan text; v_s int; v_c int; v_d int; v_t int; v_total bigint; v_rows jsonb; v_info jsonb; v_action text; v_status text;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 v_info:=asari_arm.midas_review(p_project);
 if v_info->>'mode'='rates_unverified' then return v_info;end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc,x.id),'[]'::jsonb) into v_rows from (select q0.*,s.institution,coalesce(i.status,'review') not in ('closed','do_not_contact') and c.state<>'dismissed' and coalesce(a.recommendation in ('verify_need','priority_review','complementary_review') and a.evidence_version=e.reviewed_at,false) as eligible from asari_arm.midas_quotes q0 join asari_arm.atlas_candidates c on c.project_key=q0.project_key and c.id=q0.candidate_id join asari_arm.atlas_sources s on s.project_key=c.project_key and s.id=c.source_id left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id left join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id left join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id where q0.project_key=p_project order by q0.updated_at desc,q0.id limit 100) x;
 return v_info||jsonb_build_object('items',v_rows);
 end if;
 v_id:=nullif(p_payload->>'id','')::uuid;
 if p_op='create' then v_cid:=(p_payload->>'candidate_id')::uuid;else
 select * into q from asari_arm.midas_quotes z where z.project_key=p_project and z.id=v_id for update;
 if not found then raise exception 'Presupuesto no disponible' using errcode='22023';end if;
 if p_op='history' then select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v_rows from (select id,action,snapshot,created_at from asari_arm.midas_history where quote_id=q.id order by created_at desc,id limit 100) x;return jsonb_build_object('items',v_rows);end if;
 if (p_payload->>'expected_updated_at')::timestamptz is distinct from q.updated_at then raise exception 'Presupuesto modificado' using errcode='40001';end if;v_cid:=q.candidate_id;
 end if;
 if p_op in ('create','edit','approve','reopen') and not exists(select 1 from asari_arm.atlas_candidates c join asari_arm.orion_assessments a on a.project_key=c.project_key and a.candidate_id=c.id join asari_arm.orion_evidence e on e.project_key=c.project_key and e.candidate_id=c.id and a.evidence_version=e.reviewed_at left join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where c.project_key=p_project and c.id=v_cid and c.state<>'dismissed' and a.recommendation in ('verify_need','priority_review','complementary_review') and coalesce(i.status,'review') not in ('closed','do_not_contact')) then raise exception 'Oportunidad no disponible' using errcode='22023';end if;
 select * into r from asari_arm.midas_rates where project_key=p_project;
 if p_op='create' or (p_op='edit' and q.status='draft') then
 v_plan:=p_payload->>'plan';v_s:=(p_payload->>'seminars')::int;v_c:=(p_payload->>'courses')::int;v_d:=(p_payload->>'diplomas')::int;v_t:=(p_payload->>'technicals')::int;
 if v_plan is null or v_plan not in ('none','semi','annual') or v_s is null or v_c is null or v_d is null or v_t is null or v_s not between 0 and 100000 or v_c not between 0 and 100000 or v_d not between 0 and 100000 or v_t not between 0 and 100000 then raise exception 'Volúmenes inválidos' using errcode='22023';end if;
 v_total:=(case v_plan when 'semi' then r.semi when 'annual' then r.annual else 0 end)+v_s*r.seminar+v_c*r.course+v_d*r.diploma+v_t*r.technical;
 if v_total<=0 then raise exception 'Ingresá una cantidad o plan' using errcode='22023';end if;
 if p_op='create' then
 insert into asari_arm.midas_quotes(project_key,candidate_id,plan,seminars,courses,diplomas,technicals,amount,currency,rate_version,rate_snapshot) values(p_project,v_cid,v_plan,v_s,v_c,v_d,v_t,v_total,r.currency,r.version,to_jsonb(r)) returning * into q;v_action:='created';
 else update asari_arm.midas_quotes set plan=v_plan,seminars=v_s,courses=v_c,diplomas=v_d,technicals=v_t,amount=v_total,rate_version=r.version,rate_snapshot=to_jsonb(r),updated_at=clock_timestamp() where id=q.id returning * into q;v_action:='edited';end if;
 elsif p_op='approve' and q.status='draft' then
 if p_payload->>'reviewed' is distinct from 'true' or q.rate_snapshot is distinct from to_jsonb(r) then raise exception 'Revisión o actualización de aranceles requerida' using errcode='22023';end if;
 v_status:='approved';v_action:='approved';
 elsif p_op='reject' and q.status='draft' then v_status:='rejected';v_action:='rejected';
 elsif p_op='reopen' and q.status in ('approved','rejected') then v_status:='draft';v_action:='reopened';
 else raise exception 'Operación inválida' using errcode='22023';end if;
 if v_status is not null then update asari_arm.midas_quotes set status=v_status,updated_at=clock_timestamp(),reviewed_by=case when v_status='draft' then null else auth.uid() end,reviewed_at=case when v_status='draft' then null else clock_timestamp() end where id=q.id returning * into q;end if;
 insert into asari_arm.midas_history(quote_id,action,actor_id,snapshot) values(q.id,v_action,auth.uid(),to_jsonb(q)-'reviewed_by');
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'midas','policy_changed',auth.uid(),jsonb_build_object('action',v_action,'quote_id',q.id));
 return jsonb_build_object('ok',true,'id',q.id,'status',q.status,'amount',q.amount,'currency',q.currency,'payments_created',0);
end $$;
revoke all on function asari_arm.midas_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.midas_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_midas(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.midas_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_midas(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_midas(text,text,jsonb) to authenticated;
do $$ declare src text;begin
select pg_get_functiondef('asari_arm.run_one()'::regprocedure) into src;
if strpos(src,'(x.agent_key=''iris'' and x.task_kind=''followup_review'')')=0 or strpos(src,'else plan:=asari_arm.coordinate_plan(j.project_key);')=0 then raise exception 'Unexpected worker';end if;
src:=replace(src,'(x.agent_key=''iris'' and x.task_kind=''followup_review'')','(x.agent_key=''iris'' and x.task_kind=''followup_review'') or (x.agent_key=''midas'' and x.task_kind=''quote_preview'')');
src:=replace(src,'else plan:=asari_arm.coordinate_plan(j.project_key);','elsif j.agent_key=''midas'' then plan:=asari_arm.midas_review(j.project_key); else plan:=asari_arm.coordinate_plan(j.project_key);');execute src;
end $$;
update asari_arm.agents set handler_ready=true where key='midas';
