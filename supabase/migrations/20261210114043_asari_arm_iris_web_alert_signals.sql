create function asari_arm.iris_web_alerts(p_project text) returns jsonb language plpgsql security definer set search_path='' as $$
declare items jsonb;
begin
 if auth.uid() is null or asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if not asari_arm.iris_web_available(p_project) then return jsonb_build_object('state','disabled','items','[]'::jsonb);end if;
 select coalesce(jsonb_agg(jsonb_build_object('thread',t.id,'message',m.value->>'id')),'[]'::jsonb) into items
 from asari_arm.iris_web_threads t
 cross join lateral (select value from jsonb_array_elements(t.messages) with ordinality as x(value,n) where value->>'sender'='visitor' order by n desc limit 1) m
 where t.project_key=p_project and t.status='waiting' and t.expires_at>now();
 return jsonb_build_object('state','ready','items',items);
end $$;
revoke all on function asari_arm.iris_web_alerts(text) from public,anon,authenticated;
grant execute on function asari_arm.iris_web_alerts(text) to authenticated;
create function public.asari_arm_iris_web_alerts(p_project text) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.iris_web_alerts(p_project);$$;
revoke all on function public.asari_arm_iris_web_alerts(text) from public,anon,authenticated;
grant execute on function public.asari_arm_iris_web_alerts(text) to authenticated;
