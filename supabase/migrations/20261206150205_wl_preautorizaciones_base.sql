create table public.wl_preautorizaciones (
 id uuid primary key default gen_random_uuid(),
 tenant_id uuid not null references public.saas_tenants(id),
 dni text not null check (dni ~ '^[0-9]{6,9}$'),
 codigo_hash text not null check (codigo_hash ~ '^[a-f0-9]{64}$'),
 vence_acceso timestamptz not null,
 revocada boolean not null default false,
 created_at timestamptz not null default now(),
 unique(tenant_id,dni), unique(id,tenant_id,dni)
);
create table public.wl_preautorizaciones_cursos (
 id uuid primary key default gen_random_uuid(),
 autorizacion_id uuid not null,
 tenant_id uuid not null,
 dni text not null,
 curso text not null check (length(btrim(curso)) between 1 and 300),
 categoria text not null check (categoria in ('A1','A2','A3','A4')),
 vigencia_meses integer not null default 12 check (vigencia_meses in (12,24)),
 solicitud_id uuid unique references public.renmcycf_solicitudes(id),
 created_at timestamptz not null default now(),
 foreign key (autorizacion_id,tenant_id,dni) references public.wl_preautorizaciones(id,tenant_id,dni)
);
create unique index wl_preautorizaciones_curso_unico on public.wl_preautorizaciones_cursos(tenant_id,dni,lower(regexp_replace(btrim(curso),'[[:space:]]+',' ','g')));
alter table public.wl_preautorizaciones enable row level security;
alter table public.wl_preautorizaciones_cursos enable row level security;
revoke all on public.wl_preautorizaciones,public.wl_preautorizaciones_cursos from public,anon,authenticated;
grant select,insert,update on public.wl_preautorizaciones,public.wl_preautorizaciones_cursos to service_role;