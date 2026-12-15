begin;
-- Test-only audit. Never referenced by the production wallet or orders.
create table public.payhub_acsa_pilot_preferences (
 reference text primary key check(reference ~ '^acsa-test-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'),
 preference_id text not null unique check(length(preference_id) between 1 and 200),
 collector_id text not null check(collector_id ~ '^[0-9]{1,24}$'),
 amount_cents bigint not null check(amount_cents=100000),
 test_only boolean not null default true check(test_only),
 created_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null
);
create table public.payhub_acsa_pilot_observations (
 id uuid primary key default gen_random_uuid(),
 reference text not null references public.payhub_acsa_pilot_preferences(reference),
 payment_id text not null check(payment_id ~ '^[0-9]{1,24}$'),
 source text not null check(source in ('inspection','signed_webhook')),
 status text not null check(status in ('approved','pending','in_process','authorized','rejected','cancelled','refunded','charged_back','in_mediation')),
 refunded_cents bigint not null check(refunded_cents between 0 and 100000),
 observed_at timestamptz not null default clock_timestamp(),
 test_only boolean not null default true check(test_only),
 unique(reference,payment_id,source,status,refunded_cents)
);
alter table public.payhub_acsa_pilot_preferences enable row level security;
alter table public.payhub_acsa_pilot_observations enable row level security;
revoke all on public.payhub_acsa_pilot_preferences,public.payhub_acsa_pilot_observations from public,anon,authenticated,service_role;
grant select,insert on public.payhub_acsa_pilot_preferences,public.payhub_acsa_pilot_observations to service_role;
commit;