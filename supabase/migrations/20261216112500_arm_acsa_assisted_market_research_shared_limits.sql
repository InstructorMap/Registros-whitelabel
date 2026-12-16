alter table asari_arm.brave_usage add column project_key text not null default 'remaep' check(project_key in ('remaep','acsa'));
alter table asari_arm.gemini_usage drop constraint gemini_usage_project_key_check, alter column candidate_id drop not null, add constraint gemini_usage_project_scope check ((project_key='remaep' and candidate_id is not null) or (project_key='acsa' and candidate_id is null));

create function public.asari_arm_acsa_research(p_op text) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 d date:=(now() at time zone 'UTC')::date;
 b asari_arm.brave_control%rowtype; g asari_arm.gemini_control%rowtype;
 bd int; bm int; gd int; gm int; facts jsonb; result jsonb; ba boolean; ga boolean;
begin
 if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'ARM access required' using errcode='42501'; end if;
 perform pg_advisory_xact_lock_shared(hashtextextended('asari-arm-policy',0));
 if not exists(select from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai)
 or not exists(select from asari_arm.pilot where singleton and expires_at>now())
 or not exists(select from asari_arm.projects where key='acsa' and enabled)
 then return jsonb_build_object('state','disabled'); end if;
 if p_op in ('brave','gemini') then perform pg_advisory_xact_lock(hashtextextended('asari-arm-'||p_op,0));
 elsif p_op is distinct from 'status' then raise exception 'Invalid operation';end if;
 select * into strict b from asari_arm.brave_control where singleton;
 select * into strict g from asari_arm.gemini_control where singleton;
 select count(*) filter(where day_utc=d),count(*) into bd,bm from asari_arm.brave_usage where day_utc between date_trunc('month',d::timestamp)::date and d;
 select count(*) filter(where day_utc=d),count(*) into gd,gm from asari_arm.gemini_usage where day_utc between date_trunc('month',d::timestamp)::date and d;
 select jsonb_build_object('observaciones',count(*),'instituciones',count(distinct institution),
 'menciones_virtualidad',count(*) filter(where finding ~* 'virtual|online|asincr|distancia'),
 'menciones_practicas',count(*) filter(where finding ~* 'práctic|practic|presencial'),
 'menciones_cuotas',count(*) filter(where finding ~* 'cuota|mensual'))
 into facts from asari_arm.academic_market_evidence where project_key='acsa' and observed_on between d-29 and d;
 select coalesce(b.enabled and b.confirmed_until>now() and bool_or(a.key='atlas'),false),
 coalesce(g.enabled and g.confirmed_until>now() and bool_or(a.key='orion'),false) into ba,ga
 from asari_arm.project_agents pa join asari_arm.agents a on a.key=pa.agent_key where pa.project_key='acsa' and pa.enabled and a.enabled and a.handler_ready;
 result:=jsonb_build_object('state','ready','brave',ba,'gemini',ga,'bd',bd,'bm',bm,'gd',gd,'gm',gm,'facts',facts);
 if p_op='status' then return result; end if;
 if (p_op='brave' and not ba) or (p_op='gemini' and not ga) then return jsonb_build_object('state','disabled'); end if;
 if p_op='brave' then
 if bd>=40 or bm>=1000 then return jsonb_build_object('state','rate_limited'); end if;
 insert into asari_arm.brave_usage(day_utc,topic,project_key) values(d,'multiple','acsa');
 else
 if gd>=3 or gm>=30 then return jsonb_build_object('state','rate_limited'); end if;
 if (facts->>'observaciones')::int=0 then return jsonb_build_object('state','no_evidence');end if;
 insert into asari_arm.gemini_usage(day_utc,project_key) values(d,'acsa');
 end if;
 return jsonb_build_object('state','reserved','facts',facts,'month_reserved',bm+1,'daily',gd+1,'monthly',gm+1);
end $$;
revoke all on function public.asari_arm_acsa_research(text) from public,anon;
grant execute on function public.asari_arm_acsa_research(text) to authenticated;