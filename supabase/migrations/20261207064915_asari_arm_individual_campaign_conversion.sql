create table asari_arm.individual_campaigns(
 key text primary key check(key in ('a1','a2','a3','a4')),category text not null check(category in ('A1','A2','A3','A4')),body text not null check(char_length(body) between 20 and 1500),status text not null default 'draft' check(status in ('draft','approved','suspended')),updated_at timestamptz not null default now(),reviewed_by uuid
);
insert into asari_arm.individual_campaigns(key,category,body) values
('a1','A1','¿Sos profesional o técnico en emergencias? Conocé REMAEP y consultá los requisitos de la categoría A1 para registrar tu formación y acceder a una credencial verificable. Solicitá orientación o iniciá tu trámite. El registro no reemplaza habilitaciones oficiales exigibles.'),
('a2','A2','¿Terminaste una diplomatura o capacitación en emergencias, socorrismo o primeros auxilios? Consultá si tu formación se encuadra en la categoría A2 de REMAEP. Conocé los requisitos y solicitá orientación. La inscripción está sujeta a revisión documental.'),
('a3','A3','¿Estudiás emergencias, socorrismo o una formación afín? Conocé la categoría A3 de REMAEP y consultá cómo registrar tu trayectoria formativa. La credencial no habilita por sí sola el ejercicio profesional.'),
('a4','A4','¿Sos instructor o formador en emergencias y primeros auxilios? Conocé la categoría A4 de REMAEP, sus requisitos y la posibilidad de registrar tu formación como instructor. Solicitá orientación sin compromiso.');
create table asari_arm.individual_interest(
 id uuid primary key default gen_random_uuid(),category text not null check(category in ('A1','A2','A3','A4','undecided')),campaign_key text references asari_arm.individual_campaigns(key),email text,withdraw_hash text unique not null,consent_at timestamptz not null default now(),consent_version text not null default 'orientation-v1',expires_at timestamptz not null default now()+interval '30 days',next_review_at timestamptz default now()+interval '1 day',status text not null default 'new' check(status in ('new','reviewed','contacted','closed','withdrawn','expired')),updated_at timestamptz not null default now(),last_contact_at timestamptz,check((status in ('closed','withdrawn','expired') and email is null) or (status in ('new','reviewed','contacted') and email is not null))
);
create index individual_interest_created on asari_arm.individual_interest(consent_at);
create index individual_interest_email on asari_arm.individual_interest(email) where email is not null;
alter table asari_arm.individual_campaigns enable row level security;
alter table asari_arm.individual_interest enable row level security;
revoke all on asari_arm.individual_campaigns,asari_arm.individual_interest from public,anon,authenticated;
create function asari_arm.individual_intake(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare token text:=p_payload->>'token'; v_hash text; v_email text; cat text; camp text; n int;
begin
 if token is null or token !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then return jsonb_build_object('state','invalid');end if;
 v_hash:=encode(sha256(convert_to(token,'UTF8')),'hex');
 if p_op='withdraw' then
 update asari_arm.individual_interest set email=null,status='withdrawn',next_review_at=null,updated_at=now() where withdraw_hash=v_hash and status in ('new','reviewed','contacted');
 return jsonb_build_object('state','withdrawn');
 elsif p_op<>'submit' then return jsonb_build_object('state','invalid');end if;
 if not exists(select 1 from public.saas_tenants where slug='remaep' and activo) then return jsonb_build_object('state','unavailable');end if;
 if p_payload->>'consent' is distinct from 'true' or p_payload->>'adult' is distinct from 'true' or coalesce(p_payload->>'website','')<>'' then return jsonb_build_object('state','invalid');end if;
 v_email:=lower(trim(coalesce(p_payload->>'email','')));cat:=p_payload->>'category';camp:=nullif(p_payload->>'campaign','');
 if char_length(v_email) not between 5 and 160 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or v_email ~ '[[:cntrl:]]' or cat is null or cat not in ('A1','A2','A3','A4','undecided') then return jsonb_build_object('state','invalid');end if;
 if camp is not null and not exists(select 1 from asari_arm.individual_campaigns c where c.key=camp and c.status='approved') then camp:=null;end if;
 perform pg_advisory_xact_lock(hashtextextended('arm-individual-intake',0));
 if exists(select 1 from asari_arm.individual_interest where withdraw_hash=v_hash) then return jsonb_build_object('state','accepted');end if;
 if (select count(*) from asari_arm.individual_interest where consent_at>now()-interval '1 minute')>=5 or (select count(*) from asari_arm.individual_interest where consent_at>now()-interval '24 hours')>=100 then return jsonb_build_object('state','limited');end if;
 if exists(select 1 from asari_arm.individual_interest where email=v_email and expires_at>now() and status in ('new','reviewed','contacted')) then return jsonb_build_object('state','accepted');end if;
 insert into asari_arm.individual_interest(category,campaign_key,email,withdraw_hash) values(cat,camp,v_email,v_hash);
 return jsonb_build_object('state','accepted');
end $$;
revoke all on function asari_arm.individual_intake(text,jsonb) from public,anon,authenticated;
grant execute on function asari_arm.individual_intake(text,jsonb) to service_role;
create function public.asari_arm_individual_intake(p_op text,p_payload jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.individual_intake(p_op,p_payload);$$;
revoke all on function public.asari_arm_individual_intake(text,jsonb) from public,anon,authenticated;
grant execute on function public.asari_arm_individual_intake(text,jsonb) to service_role;
create function asari_arm.individual_expire() returns integer language plpgsql security invoker set search_path='' as $$
declare n int;begin update asari_arm.individual_interest set email=null,status='expired',next_review_at=null,updated_at=now() where expires_at<=now() and status in ('new','reviewed','contacted');get diagnostics n=row_count;return n;end $$;
revoke all on function asari_arm.individual_expire() from public,anon,authenticated,service_role;
select cron.schedule('asari-arm-individual-retention','43 3 * * *','select asari_arm.individual_expire();');
create function asari_arm.individual_conversion_metrics() returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare t uuid; p timestamptz:=date_trunc('month',now() at time zone 'America/Argentina/Buenos_Aires') at time zone 'America/Argentina/Buenos_Aires'; i jsonb; a jsonb; c jsonb;
begin
 select st.id into t from public.saas_tenants st where st.slug='remaep' and st.activo;
 if t is null then return jsonb_build_object('state','blocked');end if;
 select jsonb_build_object('requests',count(*),'active',count(*) filter(where status in ('new','reviewed','contacted') and expires_at>now()),'contacted',count(*) filter(where last_contact_at is not null),'withdrawn',count(*) filter(where status='withdrawn')) into i from asari_arm.individual_interest where consent_at>=p;
 select jsonb_build_object('padron_entries',count(*),'linked_applications',count(distinct solicitud_id),'unlinked_entries',count(*) filter(where solicitud_id is null)) into a from public.renmcycf_padron where tenant_id=t and deleted_at is null and fecha_alta>=p;
 select jsonb_agg(to_jsonb(x) order by x.key) into c from (select z.key,z.category,z.status,count(l.id) as requests from asari_arm.individual_campaigns z left join asari_arm.individual_interest l on l.campaign_key=z.key and l.consent_at>=p group by z.key,z.category,z.status) x;
 return jsonb_build_object('state','ready','period_start',p,'interest',i,'registry',a,'campaigns',c,'paid_count',null,'arm_attributed_enrollments',null,'note','Altas del padrón por fecha de alta; pueden incluir múltiples credenciales o trámites previos. No son ventas atribuidas a ARM. Las solicitudes de orientación son autodeclaradas; no verifican titularidad del correo.');
end $$;
revoke all on function asari_arm.individual_conversion_metrics() from public,anon,authenticated;
create function asari_arm.individual_campaign_operator(p_op text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_campaign asari_arm.individual_campaigns%rowtype; l asari_arm.individual_interest%rowtype; cid uuid; k text; rows jsonb; items jsonb; body_text text; v_status text;
begin
 if asari_arm.console('access','{}'::jsonb)->>'status' is distinct from 'active' then raise exception 'Acceso ARM no autorizado' using errcode='42501';end if;
 if p_op='list' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.key),'[]') into rows from (select key,category,body,status,updated_at from asari_arm.individual_campaigns) x;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.next_review_at nulls last),'[]') into items from (select id,category,campaign_key,status,consent_at,expires_at,next_review_at,last_contact_at,updated_at from asari_arm.individual_interest where status in ('new','reviewed','contacted') and expires_at>now() order by next_review_at nulls last limit 100) x;
 return jsonb_build_object('state','ready','campaigns',rows,'interests',items,'metrics',asari_arm.individual_conversion_metrics());
 elsif p_op in ('edit_campaign','approve_campaign','suspend_campaign') then
 k:=p_payload->>'key';select * into v_campaign from asari_arm.individual_campaigns where key=k for update;
 if not found or (p_payload->>'expected_updated_at')::timestamptz is distinct from v_campaign.updated_at then raise exception 'Campaña modificada' using errcode='40001';end if;
 if p_op='edit_campaign' then body_text:=trim(coalesce(p_payload->>'body',''));if char_length(body_text) not between 20 and 1500 then raise exception 'Texto inválido' using errcode='22023';end if;v_status:='draft';
 elsif p_op='approve_campaign' then if p_payload->>'reviewed' is distinct from 'true' or v_campaign.status<>'draft' then raise exception 'Revisión requerida' using errcode='22023';end if;body_text:=v_campaign.body;v_status:='approved';
 else body_text:=v_campaign.body;v_status:='suspended';end if;
 update asari_arm.individual_campaigns set body=body_text,status=v_status,updated_at=clock_timestamp(),reviewed_by=auth.uid() where key=k;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','hermes','policy_changed',auth.uid(),jsonb_build_object('action',p_op,'campaign',k,'messages_sent',0));
 return jsonb_build_object('ok',true);
 elsif p_op in ('review_interest','contact_interest','close_interest') then
 cid:=(p_payload->>'id')::uuid;select * into l from asari_arm.individual_interest where id=cid for update;
 if not found or l.status not in ('new','reviewed','contacted') or l.expires_at<=now() or (p_payload->>'expected_updated_at')::timestamptz is distinct from l.updated_at then raise exception 'Interés no disponible' using errcode='40001';end if;
 if p_op='review_interest' then
 if p_payload->>'reviewed' is distinct from 'true' then raise exception 'Confirmación requerida' using errcode='22023';end if;
 update asari_arm.individual_interest set status=case when status='new' then 'reviewed' else status end,updated_at=clock_timestamp() where id=cid;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','iris','policy_changed',auth.uid(),jsonb_build_object('action','orientation_contact_reviewed','interest_id',cid));
 return jsonb_build_object('ok',true,'email',l.email,'notice','Correo autodeclarado no verificado. Solo atender solicitud de orientación; no incorporar a campañas masivas.');
 elsif p_op='contact_interest' then
 if l.status not in ('reviewed','contacted') or p_payload->>'confirmed' is distinct from 'true' or p_payload->>'verified' is distinct from 'true' then raise exception 'Contacto real y titularidad verificada requeridos' using errcode='22023';end if;
 update asari_arm.individual_interest set status='contacted',last_contact_at=now(),next_review_at=least(expires_at,now()+interval '3 days'),updated_at=clock_timestamp() where id=cid;
 else update asari_arm.individual_interest set status='closed',email=null,next_review_at=null,updated_at=clock_timestamp() where id=cid;end if;
 insert into asari_arm.audit(project_key,agent_key,event,actor_id,details) values('remaep','iris','policy_changed',auth.uid(),jsonb_build_object('action',p_op,'interest_id',cid));
 return jsonb_build_object('ok',true);
 end if;raise exception 'Operación inválida' using errcode='22023';
end $$;
revoke all on function asari_arm.individual_campaign_operator(text,jsonb) from public,anon;
grant execute on function asari_arm.individual_campaign_operator(text,jsonb) to authenticated;
create function public.asari_arm_individual_campaign(p_op text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select asari_arm.individual_campaign_operator(p_op,p_payload);$$;
revoke all on function public.asari_arm_individual_campaign(text,jsonb) from public,anon;
grant execute on function public.asari_arm_individual_campaign(text,jsonb) to authenticated;
-- Prepare eligible new institutional prospects while preserving prior approvals and manual dates.
select asari_arm.hermes_generate('remaep');
select asari_arm.iris_review('remaep');
