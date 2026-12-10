create table asari_arm.iris_web_channels (
 project_key text primary key references asari_arm.projects(key), enabled boolean not null default false
);
create table asari_arm.iris_web_threads (
 id uuid primary key default gen_random_uuid(), project_key text not null references asari_arm.iris_web_channels(project_key), token_hash text not null unique,
 topic text not null check(topic in ('individual','institution','other')), status text not null default 'waiting' check(status in ('waiting','answered','closed')),
 messages jsonb not null default '[]'::jsonb check(jsonb_typeof(messages)='array' and jsonb_array_length(messages)<=40),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), expires_at timestamptz not null default now()+interval '7 days'
);
create index iris_web_threads_project on asari_arm.iris_web_threads(project_key,updated_at desc);
alter table asari_arm.iris_web_channels enable row level security;
alter table asari_arm.iris_web_threads enable row level security;
revoke all on asari_arm.iris_web_channels,asari_arm.iris_web_threads from public,anon,authenticated;
insert into asari_arm.iris_web_channels(project_key,enabled) select key,false from asari_arm.projects where key='remaep';
create function asari_arm.iris_web_available(p_project text) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from asari_arm.iris_web_channels c join asari_arm.projects p on p.key=c.project_key join public.saas_tenants t on t.id=p.tenant_id join public.wl_iris_settings s on s.tenant_id=t.id where c.project_key=p_project and c.enabled and p.enabled and p.connector_state='verified' and p.connector_kind='local_tenant' and t.activo and s.enabled)
$$;
revoke all on function asari_arm.iris_web_available(text) from public,anon,authenticated;
create function public.asari_arm_iris_web_visitor(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare h text; token text:=p_payload->>'token'; m text:=trim(coalesce(p_payload->>'message','')); mid text:=p_payload->>'message_id'; r asari_arm.iris_web_threads%rowtype; top text:=p_payload->>'topic';
begin
 if token is null or token !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
 h:=encode(sha256(convert_to(token,'UTF8')),'hex');
 if p_op='withdraw' then delete from asari_arm.iris_web_threads where project_key=p_project and token_hash=h;return jsonb_build_object('state','withdrawn');end if;
 if not asari_arm.iris_web_available(p_project) then return jsonb_build_object('state','unavailable');end if;
 if p_op='start' then
  if p_payload->>'consent' is distinct from 'true' or p_payload->>'adult' is distinct from 'true' or top is null or top not in ('individual','institution','other') or coalesce(p_payload->>'website','')<>'' then return jsonb_build_object('state','invalid');end if;
  perform pg_advisory_xact_lock(hashtextextended('iris-web:'||p_project,0));
  if not exists(select 1 from asari_arm.iris_web_threads where project_key=p_project and token_hash=h) then
   if (select count(*) from asari_arm.iris_web_threads where project_key=p_project and created_at>now()-interval '1 minute')>=5 or (select count(*) from asari_arm.iris_web_threads where project_key=p_project and created_at>now()-interval '24 hours')>=100 then return jsonb_build_object('state','limited');end if;
   insert into asari_arm.iris_web_threads(project_key,token_hash,topic) values(p_project,h,top) on conflict do nothing;
  end if;
 end if;
 select * into r from asari_arm.iris_web_threads where project_key=p_project and token_hash=h and expires_at>now() for update;
 if not found then return jsonb_build_object('state','not_found');end if;
 if p_op='send' then
  if r.status='closed' then return jsonb_build_object('state','closed');end if;
  if mid is null or mid !~ '^[0-9a-f-]{36}$' or char_length(m) not between 2 and 500 or m ~ '[[:cntrl:]]' or m ~ '[0-9]{7,}|[0-9]{1,2}[.][0-9]{3}[.][0-9]{3}|@' then return jsonb_build_object('state','invalid');end if;
  if not exists(select 1 from jsonb_array_elements(r.messages) x where x->>'id'=mid and x->>'sender'='visitor') then
   if jsonb_array_length(r.messages)>=39 or (select count(*) from jsonb_array_elements(r.messages) x where x->>'sender'='visitor' and (x->>'at')::timestamptz>now()-interval '1 minute')>=3 then return jsonb_build_object('state','limited');end if;
   update asari_arm.iris_web_threads set messages=messages||jsonb_build_array(jsonb_build_object('id',mid,'sender','visitor','text',m,'at',clock_timestamp())),status='waiting',updated_at=clock_timestamp() where id=r.id returning * into r;
  end if;
 elsif p_op not in ('start','read') then return jsonb_build_object('state','invalid');end if;
 return jsonb_build_object('state','ready','status',r.status,'topic',r.topic,'messages',r.messages,'expires_at',r.expires_at);
end $$;
revoke all on function public.asari_arm_iris_web_visitor(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.asari_arm_iris_web_visitor(text,text,jsonb) to service_role;
create function asari_arm.iris_web_operator(p_op text,p_project text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare r asari_arm.iris_web_threads%rowtype; m text:=trim(coalesce(p_payload->>'message','')); mid text:=p_payload->>'message_id'; v_rows jsonb;
begin
 if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 perform asari_arm.iris_summary(p_project);
 if p_op='list' then
  select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc),'[]'::jsonb) into v_rows from (select id,topic,status,messages,updated_at,expires_at from asari_arm.iris_web_threads where project_key=p_project and expires_at>now() order by updated_at desc limit 100) x;
  return jsonb_build_object('state','ready','enabled',asari_arm.iris_web_available(p_project),'items',v_rows);
 end if;
 if not asari_arm.iris_web_available(p_project) then raise exception 'Canal no habilitado';end if;
 select * into r from asari_arm.iris_web_threads where project_key=p_project and id=(p_payload->>'id')::uuid and expires_at>now() for update;
 if not found or r.status='closed' then raise exception 'Conversación no disponible';end if;
 if p_op='reply' and exists(select 1 from jsonb_array_elements(r.messages) x where x->>'sender'='team' and x->>'id'=mid) then return jsonb_build_object('ok',true);end if;
 if (p_payload->>'expected_updated_at')::timestamptz is distinct from r.updated_at then raise exception 'Conversación modificada' using errcode='40001';end if;
 if p_op='close' then update asari_arm.iris_web_threads set status='closed',updated_at=clock_timestamp() where id=r.id;
 elsif p_op='reply' then
  if p_payload->>'confirmed' is distinct from 'true' or mid is null or mid !~ '^[0-9a-f-]{36}$' or char_length(m) not between 2 and 500 or m ~ '[[:cntrl:]]' or jsonb_array_length(r.messages)>=40 or not exists(select 1 from jsonb_array_elements(r.messages) x where x->>'sender'='visitor') then raise exception 'Respuesta inválida';end if;
  update asari_arm.iris_web_threads set messages=messages||jsonb_build_array(jsonb_build_object('id',mid,'sender','team','text',m,'at',clock_timestamp())),status='answered',updated_at=clock_timestamp() where id=r.id;
 else raise exception 'Operación inválida';end if;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function asari_arm.iris_web_operator(text,text,jsonb) from public,anon,authenticated;
grant execute on function asari_arm.iris_web_operator(text,text,jsonb) to authenticated;
create function public.asari_arm_iris_web(p_op text,p_project text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.iris_web_operator(p_op,p_project,p_payload);$$;
revoke all on function public.asari_arm_iris_web(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.asari_arm_iris_web(text,text,jsonb) to authenticated;
select cron.schedule('asari-iris-web-expire','15 * * * *',$job$delete from asari_arm.iris_web_threads where expires_at<=now()$job$);
