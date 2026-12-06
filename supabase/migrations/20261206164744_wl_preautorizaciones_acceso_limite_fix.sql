CREATE OR REPLACE FUNCTION wl_preautorizaciones_private.gate(t uuid, d text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.wl_preautorizaciones%rowtype; n integer; count_network integer; count_total integer;
 token text; v_ventana timestamptz:=date_trunc('minute',now()); h jsonb; net text;
begin
 if d is null or d !~ '^[0-9]{6,9}$' or not exists(select 1 from public.saas_tenants x where x.id=t and x.activo) then return jsonb_build_object('estado','invalido'); end if;
 h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 net:=left(coalesce(nullif(h->>'x-real-ip',''),nullif(split_part(h->>'x-forwarded-for',',',1),''),'desconocido'),128);
 insert into wl_preautorizaciones_private.limites_acceso(tenant_id,ventana,clave) values(t,v_ventana,'total')
 on conflict(tenant_id,ventana,clave) do update set intentos=limites_acceso.intentos+1 returning intentos into count_total;
 if count_total>250 then return jsonb_build_object('estado','limite'); end if;
 insert into wl_preautorizaciones_private.limites_acceso(tenant_id,ventana,clave) values(t,v_ventana,encode(sha256(convert_to(net,'UTF8')),'hex'))
 on conflict(tenant_id,ventana,clave) do update set intentos=limites_acceso.intentos+1 returning intentos into count_network;
 if count_network>15 then return jsonb_build_object('estado','limite'); end if;
 if count_total=1 then delete from wl_preautorizaciones_private.limites_acceso where ventana<now()-interval '1 day'; end if;
 select * into a from public.wl_preautorizaciones p where p.tenant_id=t and p.dni=d and not p.revocada and p.vence_acceso>now();
 if not found then return jsonb_build_object('estado','sin_autorizacion'); end if;
 select count(*) into n from public.wl_preautorizaciones_cursos c where c.autorizacion_id=a.id and c.tenant_id=t and c.solicitud_id is null;
 if n=0 then return jsonb_build_object('estado','sin_autorizacion'); end if;
 token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.wl_preautorizaciones_sesiones(tenant_id,autorizacion_id,codigo_hash,generacion_hash,cantidad,vence)
 values(t,a.id,encode(sha256(convert_to(token,'UTF8')),'hex'),a.codigo_hash,n,least(a.vence_acceso,now()+interval '2 hours'));
 return jsonb_build_object('estado','autorizado','sesion',token);
end $function$
;