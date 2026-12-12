alter table public.renmcycf_solicitudes add column wl_mp_order_id uuid references public.payhub_orders(id);
alter table public.renmcycf_solicitudes add column wl_mp_checkout_token_input text;
create unique index wl_solicitud_mp_order_unique on public.renmcycf_solicitudes(wl_mp_order_id) where wl_mp_order_id is not null;
alter table asari_arm.growth_payment_links alter column linked_by drop not null;
alter table asari_arm.growth_payment_links add column link_source text not null default 'manual' check(link_source in ('manual','checkout'));
alter table asari_arm.growth_payment_links add constraint wl_payment_link_actor_check check((link_source='manual' and linked_by is not null) or (link_source='checkout' and linked_by is null));
create function wl_preautorizaciones_private.guard_mp_checkout() returns trigger language plpgsql security definer set search_path='' as $$
declare c public.wl_mp_checkout%rowtype; o public.payhub_orders%rowtype; target uuid;
begin
 select id into target from public.saas_tenants where slug='remaep';
 if tg_op='UPDATE' then
  if new.wl_mp_order_id is distinct from old.wl_mp_order_id then raise exception 'Vínculo de pago inmutable' using errcode='42501'; end if;
  if old.wl_mp_order_id is not null and (new.tenant_id,new.dni,new.categoria,new.carnets_solicitados) is distinct from (old.tenant_id,old.dni,old.categoria,old.carnets_solicitados) then raise exception 'Datos de la orden de pago inmutables' using errcode='42501';end if;
  if new.tenant_id=target and old.tenant_id is distinct from target and new.wl_preaut_curso_id is null then raise exception 'Se requiere una inscripción con pago verificado' using errcode='42501';end if;
  new.wl_mp_checkout_token_input:=null;return new;
 end if;
 if new.tenant_id is distinct from target or new.wl_preaut_curso_id is not null then
  if new.wl_mp_order_id is not null then raise exception 'Orden no compatible' using errcode='42501';end if;
  new.wl_mp_checkout_token_input:=null;return new;
 end if;
 if new.wl_mp_order_id is null or new.wl_mp_checkout_token_input is null or new.wl_mp_checkout_token_input !~ '^[a-f0-9]{64}$' then raise exception 'Se requiere un pago aprobado en Mercado Pago' using errcode='42501';end if;
 select * into c from public.wl_mp_checkout where order_id=new.wl_mp_order_id for update;
 if not found or c.tenant_id is distinct from new.tenant_id or c.dni is distinct from regexp_replace(coalesce(new.dni,''),'[^0-9]','','g') or c.categoria is distinct from upper(trim(new.categoria)) or c.cantidad is distinct from coalesce(new.carnets_solicitados,1) or c.status_token_hash is distinct from encode(extensions.digest(new.wl_mp_checkout_token_input,'sha256'),'hex') or c.review_reason is not null or c.approved_payment_id is null then raise exception 'Pago no válido para este expediente' using errcode='42501';end if;
 select * into o from public.payhub_orders where id=c.order_id for update;
 if not found or o.status<>'approved' or o.currency<>'ARS' or exists(select 1 from asari_arm.growth_payment_links where order_id=c.order_id) then raise exception 'Pago no aprobado o ya utilizado' using errcode='42501';end if;
 if new.estado is distinct from 'PENDIENTE' or new.terminos_aceptados is distinct from true then raise exception 'Estado inicial no válido' using errcode='42501';end if;
 new.wl_mp_checkout_token_input:=null;return new;
end $$;
revoke all on function wl_preautorizaciones_private.guard_mp_checkout() from public,anon,authenticated;
create function wl_preautorizaciones_private.link_mp_checkout() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.wl_mp_order_id is not null then
  insert into asari_arm.growth_payment_links(order_id,tenant_id,application_id,linked_by,link_source) values(new.wl_mp_order_id,new.tenant_id,new.id,null,'checkout');
 end if;
 return new;
end $$;
revoke all on function wl_preautorizaciones_private.link_mp_checkout() from public,anon,authenticated;
create trigger wl_mp_checkout_guard before insert or update on public.renmcycf_solicitudes for each row execute function wl_preautorizaciones_private.guard_mp_checkout();
create trigger wl_mp_checkout_link after insert on public.renmcycf_solicitudes for each row execute function wl_preautorizaciones_private.link_mp_checkout();

alter table public.renmcycf_solicitudes disable trigger wl_mp_checkout_guard;
alter table public.renmcycf_solicitudes disable trigger wl_mp_checkout_link;
