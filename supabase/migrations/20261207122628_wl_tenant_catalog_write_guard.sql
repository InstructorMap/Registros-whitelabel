-- Remove the legacy permissive override; existing public SELECT and master DML policies remain.
alter policy acceso_operativo_saas_tenants on public.saas_tenants using (false) with check (false);
revoke insert,update,delete,truncate,references,trigger on public.saas_tenants from anon;
revoke truncate,trigger on public.saas_tenants from authenticated;

