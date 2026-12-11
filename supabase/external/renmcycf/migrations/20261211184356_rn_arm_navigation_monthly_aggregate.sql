CREATE OR REPLACE FUNCTION public.asari_arm_monthly_aggregate()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare p timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires';
begin
 if current_user<>'service_role' then raise exception 'Server only' using errcode='42501';end if;
 return jsonb_build_object('period_start',p,'renmcycf',(select count(*) from public.renmcycf_solicitudes where deleted_at is null and created_at>=p),'relam',(select count(*) from public.renmcycf_acreditaciones_relam where deleted_at is null and created_at>=p),'renmcycf_navigation',jsonb_build_object('sessions_month',(select count(distinct session_id) from public.rn_navigation_events where occurred_at>=p),'events_month',(select count(*) from public.rn_navigation_events where occurred_at>=p),'clicks_month',(select count(*) from public.rn_navigation_events where occurred_at>=p and kind='click'),'heat_clicks_month',(select count(*) from public.rn_navigation_events where occurred_at>=p and kind='click' and cell_x is not null),'registry_entries_month',(select count(*) from public.renmcycf_padron where deleted_at is null and relam_acreditacion_id is null and fecha_alta>=p)));
end $function$;
revoke all on function public.asari_arm_monthly_aggregate() from public,anon,authenticated;
grant execute on function public.asari_arm_monthly_aggregate() to service_role;