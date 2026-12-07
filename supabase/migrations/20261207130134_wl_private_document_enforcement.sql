
-- 5.1: deny direct reading of private rows. Public credential verification uses scoped RPCs.
create policy wl_private_padron_read on public.renmcycf_padron as restrictive for select to anon,authenticated using (
 wl_preautorizaciones_private.staff(tenant_id,'mod-padron') or wl_preautorizaciones_private.staff(tenant_id,'mod-auditoria') or wl_preautorizaciones_private.staff(tenant_id,'mod-solicitudes'));
create policy wl_private_solicitudes_read on public.renmcycf_solicitudes as restrictive for select to anon,authenticated using (
 wl_preautorizaciones_private.staff(tenant_id,'mod-solicitudes') or wl_preautorizaciones_private.staff(tenant_id,'mod-auditoria') or wl_preautorizaciones_private.staff(tenant_id,'mod-padron'));
-- Legacy documents stay at their original paths, with signed access only. No object deletion or copying.
create function wl_preautorizaciones_private.legacy_doc_staff(p_name text) returns boolean
language sql stable security definer set search_path='' as $$
 with u as (select 'https://udvpgthitdxtkicenits.supabase.co/storage/v1/object/public/renmcycf-documentos/'||p_name as url)
 select auth.uid() is not null and (
 exists(select 1 from public.renmcycf_solicitudes s cross join u
 where s.deleted_at is null and (wl_preautorizaciones_private.staff(s.tenant_id,'mod-solicitudes') or wl_preautorizaciones_private.staff(s.tenant_id,'mod-auditoria') or wl_preautorizaciones_private.staff(s.tenant_id,'mod-padron'))
 and (u.url=any(array[s.dni_frente_url,s.dni_dorso_url,s.diploma_url,s.comprobante_url,s.correccion_url]) or (case when jsonb_typeof(s.diplomas_urls)='array' then s.diplomas_urls ? u.url else false end)))
 or exists(select 1 from public.renmcycf_padron p cross join u
 where p.deleted_at is null and (wl_preautorizaciones_private.staff(p.tenant_id,'mod-padron') or wl_preautorizaciones_private.staff(p.tenant_id,'mod-auditoria'))
 and (u.url=any(array[p.dni_frente_url,p.dni_dorso_url,p.diploma_url]) or (case when jsonb_typeof(p.diplomas_urls)='array' then p.diplomas_urls ? u.url else false end)))
 )
$$;
revoke all on function wl_preautorizaciones_private.legacy_doc_staff(text) from public,anon,authenticated;
grant execute on function wl_preautorizaciones_private.legacy_doc_staff(text) to anon,authenticated;
create policy wl_private_legacy_docs_select on storage.objects as restrictive for select to anon,authenticated using (bucket_id<>'renmcycf-documentos' or wl_preautorizaciones_private.legacy_doc_staff(name));
create policy wl_private_legacy_docs_update on storage.objects as restrictive for update to authenticated using (bucket_id<>'renmcycf-documentos' or wl_preautorizaciones_private.legacy_doc_staff(name)) with check (bucket_id<>'renmcycf-documentos' or wl_preautorizaciones_private.legacy_doc_staff(name));
create policy wl_private_legacy_docs_delete on storage.objects as restrictive for delete to authenticated using (bucket_id<>'renmcycf-documentos' or wl_preautorizaciones_private.legacy_doc_staff(name));
update storage.buckets set public=false where id='renmcycf-documentos';
