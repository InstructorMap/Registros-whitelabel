insert into public.wl_iris_settings(tenant_id,enabled,proactive,voice_available,greeting)
select tenant_id,true,false,false,'Soy IRIS, asistente de orientación de RENMCYCF.' from asari_arm.projects where key='renmcycf' and enabled and connector_state='verified' and tenant_id is not null on conflict(tenant_id) do nothing;
insert into asari_arm.iris_web_channels(project_key,enabled) values('renmcycf',false) on conflict(project_key) do nothing;
create or replace function asari_arm.rn_iris_operator(p_op text,p_payload jsonb,p_actor uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare r asari_arm.iris_web_threads%rowtype; m text:=trim(coalesce(p_payload->>'message','')); mid text:=p_payload->>'message_id'; rows jsonb;
begin
 if p_actor is null then raise exception 'Operator required' using errcode='42501';end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc),'[]'::jsonb) into rows from (select id,topic,status,messages,updated_at,expires_at from asari_arm.iris_web_threads where project_key='renmcycf' and expires_at>now() and jsonb_array_length(messages)>0 order by updated_at desc limit 100)x;
 return jsonb_build_object('state','ready','enabled',asari_arm.iris_web_available('renmcycf'),'items',rows);
 end if;
 if not asari_arm.iris_web_available('renmcycf') or not exists(select 1 from asari_arm.policy where singleton and not paused and monthly_budget_microusd=0) then raise exception 'Channel unavailable';end if;
 if p_op not in ('reply','close') or p_payload->>'confirmed' is distinct from 'true' then raise exception 'Invalid operation';end if;
 select * into r from asari_arm.iris_web_threads where project_key='renmcycf' and id=(p_payload->>'id')::uuid and expires_at>now() for update;
 if not found or r.status='closed' then raise exception 'Conversation unavailable';end if;
 if p_op='reply' and exists(select 1 from jsonb_array_elements(r.messages)x where x->>'sender'='team' and x->>'id'=mid) then return jsonb_build_object('ok',true);end if;
 if (p_payload->>'expected_updated_at')::timestamptz is distinct from r.updated_at then raise exception 'Conversation changed' using errcode='40001';end if;
 if p_op='close' then update asari_arm.iris_web_threads set status='closed',updated_at=clock_timestamp() where id=r.id;
 else
 if mid is null or mid !~ '^[0-9a-f-]{36}$' or char_length(m) not between 2 and 500 or m ~ '[[:cntrl:]]|[0-9]{7,}|[0-9]{1,2}[.][0-9]{3}[.][0-9]{3}|@' or jsonb_array_length(r.messages)>=40 or not exists(select 1 from jsonb_array_elements(r.messages)x where x->>'sender'='visitor') then raise exception 'Invalid reply';end if;
 update asari_arm.iris_web_threads set messages=messages||jsonb_build_array(jsonb_build_object('id',mid,'sender','team','text',m,'at',clock_timestamp())),status='answered',updated_at=clock_timestamp() where id=r.id;
 end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('renmcycf','iris','rn_web_'||p_op,p_actor,jsonb_build_object('thread_id',r.id,'auth_source','renmcycf'));
 return jsonb_build_object('ok',true);
end $$;
revoke all on function asari_arm.rn_iris_operator(text,jsonb,uuid) from public,anon,authenticated;
grant execute on function asari_arm.rn_iris_operator(text,jsonb,uuid) to service_role;
create or replace function public.asari_arm_rn_iris_operator(p_op text,p_payload jsonb,p_actor uuid) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.rn_iris_operator(p_op,p_payload,p_actor)$$;
revoke all on function public.asari_arm_rn_iris_operator(text,jsonb,uuid) from public,anon,authenticated;
grant execute on function public.asari_arm_rn_iris_operator(text,jsonb,uuid) to service_role;