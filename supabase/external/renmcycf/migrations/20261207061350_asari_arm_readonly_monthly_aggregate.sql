create function public.asari_arm_monthly_aggregate() returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare p timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
begin
 if current_user<>'service_role' then raise exception 'Server only' using errcode='42501';end if;
 return jsonb_build_object('period_start',p,'renmcycf',(select count(*) from public.renmcycf_solicitudes where deleted_at is null and created_at>=p),'relam',(select count(*) from public.renmcycf_acreditaciones_relam where deleted_at is null and created_at>=p));
end $$;
revoke all on function public.asari_arm_monthly_aggregate() from public,anon,authenticated;
grant execute on function public.asari_arm_monthly_aggregate() to service_role;
