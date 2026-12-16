create function public.arm_acsa_iris_proof(p_ref text) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce((select jsonb_build_object('created',t.created_at,'expires',t.expires_at)
 from asari_arm.iris_web_threads t where t.project_key='acsa' and t.expires_at>now()
 and t.consent_version='acsa-web-adult-v1' and asari_arm.iris_web_available('acsa')
 and exists(select 1 from jsonb_array_elements(t.messages) m where m->>'sender'='visitor')
 and encode(sha256(convert_to('acsa-v1:'||t.token_hash,'UTF8')),'hex')=p_ref limit 1),'{}'::jsonb)
$$;
revoke all on function public.arm_acsa_iris_proof(text) from public,anon,authenticated;
grant execute on function public.arm_acsa_iris_proof(text) to service_role;