create extension if not exists pg_net with schema extensions;
create table asari_arm.research_runs(
 id uuid primary key default gen_random_uuid(),project_key text not null references asari_arm.projects(key),source text not null check(source='osm_overpass'),request_id bigint unique,started_at timestamptz not null default now(),finished_at timestamptz,
 status text not null default 'pending' check(status in ('pending','completed','failed','discarded')),http_status int,found int not null default 0,inserted int not null default 0,reason text
);
create index research_runs_project_time on asari_arm.research_runs(project_key,started_at desc);
create table asari_arm.research_findings(
 id uuid primary key default gen_random_uuid(),project_key text not null references asari_arm.projects(key),domain text not null, institution text not null,website text not null,source_url text not null,run_id uuid not null references asari_arm.research_runs(id),
 created_at timestamptz not null default now(),state text not null default 'pending_review' check(state in ('pending_review','accepted','dismissed')),
 unique(project_key,domain),check(char_length(institution) between 2 and 150)
);
alter table asari_arm.research_runs enable row level security;
alter table asari_arm.research_findings enable row level security;
revoke all on asari_arm.research_runs,asari_arm.research_findings from public,anon,authenticated;
-- No browser access to the new networking extension. No secrets are sent in requests.
revoke usage on schema net from public,anon,authenticated;
revoke all on all functions in schema net from public,anon,authenticated;
revoke all on all tables in schema net from public,anon,authenticated;
revoke all on all sequences in schema net from public,anon,authenticated;
create function asari_arm.research_allowed() returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0 and not paid_services and not outbound_messages and not external_ai)
 and exists(select 1 from asari_arm.pilot where singleton and expires_at>now())
 and exists(select 1 from asari_arm.projects p join asari_arm.project_agents pa on pa.project_key=p.key and pa.agent_key='atlas' and pa.enabled join asari_arm.agents a on a.key='atlas' and a.enabled and a.handler_ready join public.saas_tenants t on t.id=p.tenant_id and t.activo where p.key='remaep' and p.enabled and p.connector_state='verified');
$$;
revoke all on function asari_arm.research_allowed() from public,anon,authenticated;
create function asari_arm.research_request() returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_request bigint; v_id uuid;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 if not asari_arm.research_allowed() then return jsonb_build_object('state','paused');end if;
 if exists(select 1 from asari_arm.research_runs where project_key='remaep' and (status='pending' or started_at>now()-interval '7 days')) then return jsonb_build_object('state','rate_limited');end if;
 -- Fixed public endpoint, bounded Buenos Aires/AMBA search, no arbitrary URLs or redirects supplied by users.
 v_request:=net.http_get(url:='https://overpass-api.de/api/interpreter',params:=jsonb_build_object('data','[out:json][timeout:15][maxsize:16777216];nwr["amenity"~"^(school|college|university|training)$"]["name"~"(param.dic|socorrismo|primeros auxilios|emergencias m.dicas|formaci.n en salud)",i]["website"](-36.9,-60.5,-33.8,-56.7);convert prospect ::id=id(),name=t["name"],website=t["website"],origin=type();out 40;'),headers:='{"User-Agent":"ASARI ARM institutional research pilot/1.0","Accept":"application/json"}'::jsonb,timeout_milliseconds:=20000);
 insert into asari_arm.research_runs(project_key,source,request_id) values('remaep','osm_overpass',v_request) returning id into v_id;
 return jsonb_build_object('state','queued','run_id',v_id);
end $$;
revoke all on function asari_arm.research_request() from public,anon,authenticated,service_role;
create function asari_arm.research_ingest(p_run uuid,p_data jsonb) returns int language plpgsql security invoker set search_path='' as $$
declare r asari_arm.research_runs%rowtype; x jsonb; nm text; url text; dom text; origin text; ident text; n int:=0; inserted_now int; total int:=0;
begin
 select * into r from asari_arm.research_runs where id=p_run and status='pending' for update;
 if not found or r.project_key<>'remaep' or not asari_arm.research_allowed() then raise exception 'Research inactive' using errcode='42501';end if;
 if jsonb_typeof(p_data->'elements') is distinct from 'array' or p_data ? 'remark' then raise exception 'Invalid directory response' using errcode='22023';end if;
 for x in select value from jsonb_array_elements(p_data->'elements') limit 40 loop
 nm:=trim(coalesce(x->'tags'->>'name',''));url:=trim(coalesce(x->'tags'->>'website',''));origin:=x->'tags'->>'origin';ident:=x->>'id';
 dom:=regexp_replace(lower(coalesce(substring(url from '^https?://([A-Za-z0-9.-]+)(/|$)'),'')),'^www[.]','');
 if origin not in ('node','way','relation') or ident is null or ident !~ '^[0-9]{1,18}$' or char_length(nm) not between 2 and 150 or nm !~* '(param.dic|socorrismo|primeros auxilios|emergencias m.dicas|formaci.n en salud)' or nm ~ '[[:cntrl:]@]' or dom !~ '^[a-z0-9][a-z0-9.-]{2,150}[.]ar$' or dom like '%..%' or url ~ '[[:space:]@]' then continue;end if;
 if dom in ('facebook.com.ar','instagram.com.ar','google.com.ar','linktr.ee','wa.me') then continue;end if;
 total:=total+1;
 if exists(select 1 from asari_arm.atlas_sources s where s.project_key=r.project_key and s.domain=dom) or exists(select 1 from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where s.domain=dom and i.status='do_not_contact') then continue;end if;
 insert into asari_arm.research_findings(project_key,domain,institution,website,source_url,run_id) values(r.project_key,dom,nm,'https://'||dom||'/','https://www.openstreetmap.org/'||origin||'/'||ident,r.id) on conflict(project_key,domain) do nothing;
 get diagnostics inserted_now=row_count;n:=n+inserted_now;
 end loop;
 update asari_arm.research_runs set found=total,inserted=n,status='completed',finished_at=clock_timestamp() where id=r.id;
 return n;
end $$;
revoke all on function asari_arm.research_ingest(uuid,jsonb) from public,anon,authenticated,service_role;
create function asari_arm.research_collect() returns jsonb language plpgsql security invoker set search_path='' as $$
declare r asari_arm.research_runs%rowtype; h record; n int;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('asari-arm-policy',0)) then return jsonb_build_object('state','busy');end if;
 select * into r from asari_arm.research_runs where status='pending' order by started_at limit 1 for update;
 if not found then return jsonb_build_object('state','idle');end if;
 if not asari_arm.research_allowed() then update asari_arm.research_runs set status='discarded',finished_at=now(),reason='Piloto suspendido' where id=r.id;return jsonb_build_object('state','discarded');end if;
 select status_code,content_type,content,timed_out,error_msg into h from net._http_response where id=r.request_id;
 if not found then if r.started_at<now()-interval '10 minutes' then update asari_arm.research_runs set status='failed',finished_at=now(),reason='Respuesta no disponible' where id=r.id;return jsonb_build_object('state','failed');end if;return jsonb_build_object('state','pending');end if;
 if h.status_code is distinct from 200 or coalesce(h.timed_out,false) or h.error_msg is not null or coalesce(h.content_type,'') not ilike '%json%' or coalesce(octet_length(h.content),0) not between 2 and 300000 then
 update asari_arm.research_runs set status='failed',http_status=h.status_code,finished_at=now(),reason='Respuesta HTTP inválida o límite excedido' where id=r.id;return jsonb_build_object('state','failed','http_status',h.status_code);end if;
 begin n:=asari_arm.research_ingest(r.id,h.content::jsonb);update asari_arm.research_runs set http_status=200 where id=r.id;
 exception when others then update asari_arm.research_runs set status='failed',http_status=h.status_code,finished_at=now(),reason='Formato no verificable' where id=r.id;return jsonb_build_object('state','failed');end;
 return jsonb_build_object('state','completed','new_findings',n);
end $$;
revoke all on function asari_arm.research_collect() from public,anon,authenticated,service_role;
create function asari_arm.research_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare f asari_arm.research_findings%rowtype; sid uuid; cid uuid; v_id uuid; v_rows jsonb; v_runs jsonb; v_url text; v_note text; v_dom text; v_sector text; v_cert text;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if p_project<>'remaep' then return jsonb_build_object('state','blocked','note','Investigación automática limitada a REMAEP');end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into v_rows from (select id,institution,domain,website,source_url,state,created_at from asari_arm.research_findings where project_key=p_project order by created_at desc limit 100) x;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.started_at desc),'[]'::jsonb) into v_runs from (select id,source,status,started_at,finished_at,http_status,found,inserted,reason from asari_arm.research_runs where project_key=p_project order by started_at desc limit 10) x;
 return jsonb_build_object('state','ready','items',v_rows,'runs',v_runs,'allowed',asari_arm.research_allowed(),'attribution','© OpenStreetMap contributors, ODbL','note','Directorio abierto: coincidencias preliminares, no prueba de actividad actual, certificación ni necesidad tecnológica.');
 elsif p_op='request' then return asari_arm.research_request();
 elsif p_op in ('accept','dismiss') then
 v_id:=(p_payload->>'id')::uuid;select * into f from asari_arm.research_findings where id=v_id and project_key=p_project and state='pending_review' for update;
 if not found then raise exception 'Hallazgo no disponible' using errcode='22023';end if;
 if p_op='dismiss' then update asari_arm.research_findings set state='dismissed' where id=f.id;return jsonb_build_object('ok',true);end if;
 v_url:=trim(coalesce(p_payload->>'source_url',''));v_note:=trim(coalesce(p_payload->>'evidence',''));v_sector:=p_payload->>'sector_fit';v_cert:=p_payload->>'issues_certificates';
 v_dom:=regexp_replace(lower(coalesce(substring(v_url from '^https://([A-Za-z0-9.-]+)(/|$)'),'')),'^www[.]','');
 if p_payload->>'reviewed' is distinct from 'true' or v_dom<>f.domain or char_length(v_url)>600 or v_url ~ '[[:space:]@]' or char_length(v_note) not between 5 and 350 or v_sector is distinct from 'confirmed' or v_cert is null or v_cert not in ('confirmed','unknown','no') then raise exception 'Evidencia institucional requerida' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('arm-cross:'||f.domain,0));perform pg_advisory_xact_lock(hashtextextended('atlas-source:'||p_project,0));
 if exists(select 1 from asari_arm.atlas_sources s join asari_arm.atlas_candidates c on c.project_key=s.project_key and c.source_id=s.id join asari_arm.iris_followups i on i.project_key=c.project_key and i.candidate_id=c.id where s.domain=f.domain and i.status='do_not_contact') then raise exception 'Exclusión activa' using errcode='22023';end if;
 insert into asari_arm.atlas_sources(project_key,domain,institution,source_url,evidence) values(p_project,f.domain,f.institution,v_url,v_note) on conflict(project_key,domain) do nothing returning id into sid;
 if sid is null then select s.id into sid from asari_arm.atlas_sources s where s.project_key=p_project and s.domain=f.domain;end if;
 insert into asari_arm.atlas_candidates(project_key,source_id) values(p_project,sid) on conflict do nothing returning id into cid;
 if cid is not null then insert into asari_arm.orion_evidence(project_key,candidate_id,sector_fit,issues_certificates,certificate_technology,source_url,evidence_note,reviewed_by) values(p_project,cid,v_sector,v_cert,'unknown',v_url,v_note,auth.uid());perform asari_arm.orion_evaluate(p_project);end if;
 update asari_arm.research_findings set state='accepted' where id=f.id;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values(p_project,'atlas','policy_changed',auth.uid(),jsonb_build_object('action','research_source_reviewed','finding_id',f.id,'new_candidate',cid is not null));
 return jsonb_build_object('ok',true,'new_candidate',cid is not null);
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.research_operator(text,text,jsonb) from public,anon;
grant execute on function asari_arm.research_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_research(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.research_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_research(text,text,jsonb) from public,anon;
grant execute on function public.asari_arm_research(text,text,jsonb) to authenticated;
select cron.schedule('asari-arm-research-request','31 9 * * *','select asari_arm.research_request();');
select cron.schedule('asari-arm-research-collect','*/5 * * * *','select asari_arm.research_collect();');
