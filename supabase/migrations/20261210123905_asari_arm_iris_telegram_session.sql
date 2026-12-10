create table asari_arm.iris_telegram_sessions (
 project_key text not null references asari_arm.projects(key),
 chat_hash text not null check(chat_hash ~ '^[0-9a-f]{64}$'),
 consented boolean not null default false,
 context jsonb not null default '{}'::jsonb check(jsonb_typeof(context)='object' and octet_length(context::text)<=4096),
 last_update bigint not null check(last_update>=0),
 expires_at timestamptz not null default now()+interval '24 hours',
 primary key(project_key,chat_hash)
);
alter table asari_arm.iris_telegram_sessions enable row level security;
revoke all on asari_arm.iris_telegram_sessions from public,anon,authenticated;
grant select,insert,update,delete on asari_arm.iris_telegram_sessions to service_role;
create function public.asari_arm_iris_telegram_session(p_op text,p_project text,p_chat_hash text,p_update bigint,p_context jsonb default '{}'::jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare r asari_arm.iris_telegram_sessions%rowtype;
begin
 if p_project is null or p_chat_hash is null or p_chat_hash !~ '^[0-9a-f]{64}$' or p_update is null or p_update<0 then return jsonb_build_object('state','invalid');end if;
 if p_op='erase' then
  delete from asari_arm.iris_telegram_sessions where project_key=p_project and chat_hash=p_chat_hash and last_update<=p_update;
  return jsonb_build_object('state','erased','reply_allowed',exists(select 1 from asari_arm.policy where not paused and outbound_messages));
 end if;
 if not exists(select 1 from asari_arm.policy where not paused and outbound_messages) then return jsonb_build_object('state','disabled');end if;
 if public.asari_arm_iris_core_knowledge(p_project)->>'state' is distinct from 'ready' then return jsonb_build_object('state','unavailable');end if;
 if p_op='claim' then
  perform pg_advisory_xact_lock(hashtextextended('iris-telegram:'||p_project||':'||p_chat_hash,0));
  select * into r from asari_arm.iris_telegram_sessions where project_key=p_project and chat_hash=p_chat_hash for update;
  if found and r.expires_at>now() and r.last_update>=p_update then return jsonb_build_object('state','duplicate');end if;
  insert into asari_arm.iris_telegram_sessions(project_key,chat_hash,last_update)
  values(p_project,p_chat_hash,p_update)
  on conflict(project_key,chat_hash) do update set last_update=excluded.last_update,consented=case when iris_telegram_sessions.expires_at>now() then iris_telegram_sessions.consented else false end,context=case when iris_telegram_sessions.expires_at>now() then iris_telegram_sessions.context else '{}'::jsonb end,expires_at=now()+interval '24 hours'
  returning * into r;
  return jsonb_build_object('state','ready','consented',r.consented,'context',r.context);
 elsif p_op in ('consent','finish','reset') then
  if p_op='finish' and (jsonb_typeof(p_context) is distinct from 'object' or octet_length(p_context::text)>4096 or p_context->>'project' is distinct from p_project) then return jsonb_build_object('state','invalid');end if;
  update asari_arm.iris_telegram_sessions set consented=case when p_op='consent' then true else consented end,context=case when p_op='finish' then p_context else '{}'::jsonb end
  where project_key=p_project and chat_hash=p_chat_hash and last_update=p_update and expires_at>now() and (p_op<>'finish' or consented);
  return jsonb_build_object('state',case when found then 'ready' else 'stale' end);
 end if;
 return jsonb_build_object('state','invalid');
end $$;
revoke all on function public.asari_arm_iris_telegram_session(text,text,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.asari_arm_iris_telegram_session(text,text,text,bigint,jsonb) to service_role;
select cron.schedule('asari-iris-telegram-expire','25 * * * *',$job$delete from asari_arm.iris_telegram_sessions where expires_at<=now()$job$);
