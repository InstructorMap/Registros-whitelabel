
-- Remarketing is internal; the view must not bypass the caller's RLS or expose other tenants' contacts.
create or replace view public.v_convenios_para_remarketing with (security_invoker=true) as
 select id,institucion,director_nombre,director_telefono,director_email,plan_elegido,monto_plan,expira_en,extract(day from now()-expira_en)::integer as dias_vencido
 from public.renmcycf_convenios
 where estado='VENCIDO' and expira_en>(now()-interval '90 days') and director_telefono is not null and director_telefono<>''
 and (current_user in ('postgres','service_role') or wl_preautorizaciones_private.staff(tenant_id,'mod-convenios'))
 order by expira_en desc;
revoke all on public.v_convenios_para_remarketing from public,anon;
grant select on public.v_convenios_para_remarketing to authenticated,service_role;
-- Preserve the existing maintenance logic while fixing its resolution path.
do $$ declare f text; sig regprocedure; begin
 foreach sig in array array['public.marcar_convenios_vencidos()'::regprocedure,'public.limpiar_logos_convenios_vencidos()'::regprocedure] loop
 select pg_get_functiondef(sig) into f;
 if strpos(f,'UPDATE renmcycf_convenios')=0 then raise exception 'Unexpected function definition';end if;
 execute replace(f,'UPDATE renmcycf_convenios','UPDATE public.renmcycf_convenios');
 execute format('alter function %s set search_path = pg_catalog',sig);
 execute format('revoke execute on function %s from public,anon,authenticated',sig);
 execute format('grant execute on function %s to service_role',sig);
 end loop;
end $$;
