do $$ begin if exists(select 1 from public.renmcycf_solicitudes where wl_mp_checkout_token_input is not null) then raise exception 'Unexpected checkout token retained';end if;end $$;
alter table public.renmcycf_solicitudes enable trigger wl_mp_checkout_guard;
alter table public.renmcycf_solicitudes enable trigger wl_mp_checkout_link;
