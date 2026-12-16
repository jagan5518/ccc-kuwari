-- CCC Kuwari: restrict PDF notes to students whose admission is approved.
-- Run this updated file in Supabase SQL Editor.
begin;

-- SECURITY DEFINER lets the helper check the student's own approval even when
-- admission_applications has no student SELECT policy.
create or replace function public.ccc_student_has_approved_admission()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.admission_applications a
    where a.student_id = auth.uid()
      and a.status = 'approved'
  );
$$;

revoke all on function public.ccc_student_has_approved_admission() from public;
grant execute on function public.ccc_student_has_approved_admission() to authenticated;

drop policy if exists "student_read_active_notes" on public.study_notes;
create policy "student_read_active_notes"
on public.study_notes for select to authenticated
using (
  public.is_ccc_admin()
  or (
    is_active = true
    and public.ccc_student_has_approved_admission()
  )
);

drop policy if exists "ccc_read_active_notes_files" on storage.objects;
create policy "ccc_read_active_notes_files"
on storage.objects for select to authenticated
using (
  bucket_id = 'ccc-notes'
  and (
    public.is_ccc_admin()
    or (
      public.ccc_student_has_approved_admission()
      and exists (
        select 1
        from public.study_notes n
        where n.file_path = storage.objects.name
          and n.is_active = true
      )
    )
  )
);

commit;
