-- Allow the trusted service role to invoke reconciliation without broad client access.
grant select on asari_arm.operators to service_role;
grant select,insert on asari_arm.growth_payment_links to service_role;
