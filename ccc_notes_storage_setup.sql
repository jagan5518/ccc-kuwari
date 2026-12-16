-- CCC Kuwari private PDF notes storage
-- Run after ccc_platform_migration.sql. Creates a private bucket.
begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ccc-notes', 'ccc-notes', false, 15728640, array['application/pdf'])
on conflict (id) do update
set public = false,
    file_size_limit = 15728640,
    allowed_mime_types = array['application/pdf'];

drop policy if exists "ccc_admin_upload_notes" on storage.objects;
create policy "ccc_admin_upload_notes"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'ccc-notes'
  and public.is_ccc_admin()
);

drop policy if exists "ccc_admin_update_notes" on storage.objects;
create policy "ccc_admin_update_notes"
on storage.objects for update to authenticated
using (
  bucket_id = 'ccc-notes'
  and public.is_ccc_admin()
)
with check (
  bucket_id = 'ccc-notes'
  and public.is_ccc_admin()
);

drop policy if exists "ccc_admin_delete_notes" on storage.objects;
create policy "ccc_admin_delete_notes"
on storage.objects for delete to authenticated
using (
  bucket_id = 'ccc-notes'
  and public.is_ccc_admin()
);

drop policy if exists "ccc_read_active_notes_files" on storage.objects;
create policy "ccc_read_active_notes_files"
on storage.objects for select to authenticated
using (
  bucket_id = 'ccc-notes'
  and (
    public.is_ccc_admin()
    or exists (
      select 1
      from public.study_notes n
      where n.file_path = storage.objects.name
        and n.is_active = true
    )
  )
);

commit;
