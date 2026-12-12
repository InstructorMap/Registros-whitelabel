alter table public.wl_mp_checkout add column last_provider_check_at timestamptz;
create function public.wl_mp_claim_status_poll(p_order uuid,p_hash text) returns boolean language plpgsql security invoker set search_path='' as $$
declare n int;
begin
 update public.wl_mp_checkout set last_provider_check_at=now()
 where order_id=p_order and status_token_hash=p_hash and (last_provider_check_at is null or last_provider_check_at<now()-interval '12 seconds');
 get diagnostics n=row_count;return n=1;
end $$;
revoke all on function public.wl_mp_claim_status_poll(uuid,text) from public,anon,authenticated;
grant execute on function public.wl_mp_claim_status_poll(uuid,text) to service_role;
