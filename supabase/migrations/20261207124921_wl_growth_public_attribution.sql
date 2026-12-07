
-- Public attribution is voluntary, unverified intake; never a payment or reward.
alter table public.renmcycf_solicitudes add column wl_growth_referral_input text, add column wl_growth_campaign_input text;
create table asari_arm.growth_intake (
 application_id uuid primary key references public.renmcycf_solicitudes(id) on delete cascade deferrable initially deferred,
 tenant_id uuid not null references public.saas_tenants(id),
 campaign_key text, referral_code uuid, created_at timestamptz not null default now(),
 check(campaign_key is not null or referral_code is not null),
 foreign key(tenant_id,referral_code) references asari_arm.growth_referrers(tenant_id,code)
);
alter table asari_arm.growth_intake enable row level security;
revoke all on asari_arm.growth_intake from public,anon,authenticated;
create function asari_arm.capture_growth_intake() returns trigger language plpgsql security definer set search_path='' as $$
declare v_code uuid; v_campaign text;
begin
 if new.wl_growth_referral_input is not null and new.wl_growth_referral_input ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
 select r.code into v_code from asari_arm.growth_referrers r join public.renmcycf_padron p on p.id=r.member_id and p.tenant_id=r.tenant_id
 where r.tenant_id=new.tenant_id and r.code=new.wl_growth_referral_input::uuid and p.deleted_at is null and p.estado_legal='ACTIVO' and p.fecha_vencimiento>=now()
 and nullif(regexp_replace(coalesce(new.dni,''),'[^0-9]','','g'),'') is not null and nullif(regexp_replace(coalesce(p.dni,''),'[^0-9]','','g'),'') is not null
 and regexp_replace(new.dni,'[^0-9]','','g')<>regexp_replace(p.dni,'[^0-9]','','g');
 end if;
 if new.wl_growth_campaign_input ~ '^remaep-a[1-4]$' and exists(select 1 from asari_arm.projects p where p.key='remaep' and p.tenant_id=new.tenant_id and p.enabled and p.connector_state='verified') then
 select c.key into v_campaign from asari_arm.individual_campaigns c where c.key=substring(new.wl_growth_campaign_input from 8) and c.status='approved';
 end if;
 if v_code is not null or v_campaign is not null then
 insert into asari_arm.growth_intake(application_id,tenant_id,campaign_key,referral_code) values(new.id,new.tenant_id,v_campaign,v_code);
 end if;
 -- The legacy public application row never retains the referral code or campaign input.
 new.wl_growth_referral_input:=null;new.wl_growth_campaign_input:=null;
 return new;
end $$;
revoke all on function asari_arm.capture_growth_intake() from public,anon,authenticated;
create trigger wl_capture_growth_intake before insert on public.renmcycf_solicitudes for each row execute function asari_arm.capture_growth_intake();
create function asari_arm.clear_growth_inputs() returns trigger language plpgsql set search_path='' as $$ begin new.wl_growth_referral_input:=null;new.wl_growth_campaign_input:=null;return new;end $$;
revoke all on function asari_arm.clear_growth_inputs() from public,anon,authenticated;
create trigger wl_clear_growth_inputs before update of wl_growth_referral_input,wl_growth_campaign_input on public.renmcycf_solicitudes for each row execute function asari_arm.clear_growth_inputs();
-- Extend the existing session-gated operator report, without adding public access.
do $$ declare src text; anchor text:='''scope'',''Importes presupuestados'; begin
 select pg_get_functiondef('asari_arm.growth_operator(text,text,jsonb)'::regprocedure) into src;
 if strpos(src,anchor)=0 then raise exception 'Unexpected growth operator';end if;
 execute replace(src,anchor,
 '''campaign_sources'',coalesce((select jsonb_agg(to_jsonb(x)) from (select i.campaign_key,count(*) as applications,count(*) filter(where exists(select 1 from public.renmcycf_padron p where p.tenant_id=i.tenant_id and p.solicitud_id=i.application_id and p.deleted_at is null and p.estado_legal=''ACTIVO'')) as credential_applications from asari_arm.growth_intake i join public.renmcycf_solicitudes s on s.id=i.application_id and s.tenant_id=i.tenant_id and s.deleted_at is null where i.tenant_id=t and i.campaign_key is not null group by i.campaign_key) x),''[]''::jsonb),
 ''referral_candidates'',coalesce((select jsonb_agg(to_jsonb(x)) from (select i.application_id,i.referral_code,i.created_at from asari_arm.growth_intake i join public.renmcycf_solicitudes s on s.id=i.application_id and s.tenant_id=i.tenant_id and s.deleted_at is null where i.tenant_id=t and i.referral_code is not null and not exists(select 1 from asari_arm.growth_referrals r where r.tenant_id=i.tenant_id and r.application_id=i.application_id) order by i.created_at desc limit 100) x),''[]''::jsonb),
 '||anchor);
end $$;
