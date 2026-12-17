-- CCC Kuwari: secure online test delivery, private question files and server-side grading
-- Additive migration. Run after ccc_platform_migration.sql and fee_dashboard_migration.sql.
-- Uses the existing test_attempts.created_at column; does not delete existing records.

begin;

alter table public.test_questions
  add column if not exists file_path text,
  add column if not exists file_type text;

alter table public.test_attempts
  add column if not exists test_id uuid references public.tests(id) on delete restrict,
  add column if not exists answers jsonb not null default '{}'::jsonb,
  add column if not exists correct_count integer not null default 0,
  add column if not exists wrong_count integer not null default 0,
  add column if not exists unanswered_count integer not null default 0;

create index if not exists test_questions_test_sort_idx
  on public.test_questions (test_id, sort_order);
create index if not exists test_attempts_student_created_idx
  on public.test_attempts (student_id, created_at desc);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'ccc-test-questions',
  'ccc-test-questions',
  false,
  15728640,
  array['application/pdf','image/jpeg','image/png']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.ccc_student_has_paid_test_fee(p_test_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.tests t
    join public.fee_records f
      on f.student_id = auth.uid()
     and f.fee_type = 'test'
     and f.status = 'paid'
     and f.class_level = t.class_level
     and coalesce(f.stream, '') = coalesce(t.stream, '')
    join public.profiles p on p.id = auth.uid() and p.role = 'student'
    where t.id = p_test_id
      and auth.uid() is not null
  );
$$;
revoke all on function public.ccc_student_has_paid_test_fee(uuid) from public;
grant execute on function public.ccc_student_has_paid_test_fee(uuid) to authenticated;

drop policy if exists "ccc_admin_upload_test_question_files" on storage.objects;
create policy "ccc_admin_upload_test_question_files" on storage.objects
for insert to authenticated
with check (bucket_id = 'ccc-test-questions' and public.is_ccc_admin());

drop policy if exists "ccc_admin_manage_test_question_files" on storage.objects;
create policy "ccc_admin_manage_test_question_files" on storage.objects
for update to authenticated
using (bucket_id = 'ccc-test-questions' and public.is_ccc_admin())
with check (bucket_id = 'ccc-test-questions' and public.is_ccc_admin());

drop policy if exists "ccc_admin_delete_test_question_files" on storage.objects;
create policy "ccc_admin_delete_test_question_files" on storage.objects
for delete to authenticated
using (bucket_id = 'ccc-test-questions' and public.is_ccc_admin());

drop policy if exists "ccc_paid_students_read_test_question_files" on storage.objects;
create policy "ccc_paid_students_read_test_question_files" on storage.objects
for select to authenticated
using (
  bucket_id = 'ccc-test-questions'
  and (
    public.is_ccc_admin()
    or (
      (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      and public.ccc_student_has_paid_test_fee(((storage.foldername(name))[1])::uuid)
    )
  )
);

-- Student RPC returns no answer key or explanation.
create or replace function public.ccc_get_test_questions(p_test_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_test public.tests%rowtype;
  v_questions jsonb;
begin
  if auth.uid() is null then
    raise exception 'Please log in.';
  end if;

  select * into v_test
  from public.tests
  where id = p_test_id and is_active = true;

  if not found then
    raise exception 'This test is not available.';
  end if;

  if not public.ccc_student_has_paid_test_fee(p_test_id) then
    raise exception 'Test fee must be verified by admin before starting.';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', q.id,
      'question_text', q.question_text,
      'options', q.options,
      'marks', q.marks,
      'sort_order', q.sort_order,
      'file_path', q.file_path,
      'file_type', q.file_type
    ) order by q.sort_order, q.id
  ), '[]'::jsonb)
  into v_questions
  from public.test_questions q
  where q.test_id = p_test_id;

  if jsonb_array_length(v_questions) = 0 then
    raise exception 'No questions have been added to this test yet.';
  end if;

  return jsonb_build_object(
    'id', v_test.id,
    'title', v_test.title,
    'class_level', v_test.class_level,
    'stream', v_test.stream,
    'subject', v_test.subject,
    'total_marks', v_test.total_marks,
    'questions', v_questions
  );
end;
$$;

-- Server-side grading; no negative marking. Duplicate attempts are saved separately.
create or replace function public.ccc_submit_test(p_test_id uuid, p_answers jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_test public.tests%rowtype;
  v_correct integer := 0;
  v_wrong integer := 0;
  v_unanswered integer := 0;
  v_score numeric(8,2) := 0;
  v_attempt_id uuid;
  q record;
  v_answer text;
begin
  if auth.uid() is null then
    raise exception 'Please log in.';
  end if;
  if jsonb_typeof(p_answers) is distinct from 'object' then
    raise exception 'Answers are not in the correct format.';
  end if;

  select * into v_test
  from public.tests
  where id = p_test_id and is_active = true;
  if not found then
    raise exception 'This test is not available.';
  end if;
  if not public.ccc_student_has_paid_test_fee(p_test_id) then
    raise exception 'Test fee has not been verified.';
  end if;

  if not exists (select 1 from public.test_questions where test_id = p_test_id) then
    raise exception 'No questions are available for this test.';
  end if;

  for q in
    select id, correct_option, marks
    from public.test_questions
    where test_id = p_test_id
  loop
    v_answer := nullif(trim(p_answers ->> q.id::text), '');
    if v_answer is null then
      v_unanswered := v_unanswered + 1;
    elsif v_answer = q.correct_option then
      v_correct := v_correct + 1;
      v_score := v_score + q.marks;
    else
      v_wrong := v_wrong + 1;
    end if;
  end loop;

  insert into public.test_attempts (
    test_id, student_id, answers, score, total_marks,
    correct_count, wrong_count, unanswered_count
  ) values (
    p_test_id, auth.uid(), p_answers, v_score, v_test.total_marks,
    v_correct, v_wrong, v_unanswered
  )
  returning id into v_attempt_id;

  return jsonb_build_object(
    'attempt_id', v_attempt_id,
    'score', v_score,
    'total_marks', v_test.total_marks,
    'percentage', round((v_score / v_test.total_marks) * 100, 2),
    'correct_count', v_correct,
    'wrong_count', v_wrong,
    'unanswered_count', v_unanswered
  );
end;
$$;

revoke all on function public.ccc_get_test_questions(uuid) from public;
revoke all on function public.ccc_submit_test(uuid, jsonb) from public;
grant execute on function public.ccc_get_test_questions(uuid) to authenticated;
grant execute on function public.ccc_submit_test(uuid, jsonb) to authenticated;

commit;

-- Admin must verify actual bank/UPI credit and set fee_records.status='paid'.
-- Keep service_role keys out of browser code. Never expose test_questions to students directly.
