-- CCC Kuwari: restrict PDF notes to students whose admission is approved.
-- Run this in Supabase SQL Editor after reviewing the existing admission records.
begin;

drop policy if exists "student_read_active_notes" on public.study_notes;
create policy "student_read_active_notes"
on public.study_notes for select to authenticated
using (
  public.is_ccc_admin()
  or (
    is_active = true
    and exists (
      select 1
      from public.admission_applications a
      where a.student_id = auth.uid()
        and a.status = 'approved'
    )
  )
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
      join public.admission_applications a
        on a.student_id = auth.uid()
       and a.status = 'approved'
      where n.file_path = storage.objects.name
        and n.is_active = true
    )
  )
);

commit;
