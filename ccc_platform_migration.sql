-- CCC Kuwari: core learning platform tables
-- Additive migration. Run after the existing schema.sql and profile trigger.
begin;

alter table public.fee_records
  add column if not exists fee_type text,
  add column if not exists class_level integer,
  add column if not exists stream text,
  add column if not exists payment_method text,
  add column if not exists transaction_reference text,
  add column if not exists paid_at timestamptz;

create table if not exists public.admission_applications (
  id uuid primary key default gen_random_uuid(),
  student_id uuid references public.profiles(id) on delete set null,
  student_name text not null,
  guardian_name text,
  phone text not null,
  class_level integer not null check (class_level in (10,11,12)),
  stream text check (stream in ('science','arts') or stream is null),
  address text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create table if not exists public.tests (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  class_level integer not null check (class_level in (10,12)),
  stream text check (stream in ('science','arts') or stream is null),
  subject text not null,
  total_marks integer not null check (total_marks > 0),
  is_active boolean not null default false,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.test_questions (
  id uuid primary key default gen_random_uuid(),
  test_id uuid not null references public.tests(id) on delete cascade,
  question_text text not null,
  options jsonb not null,
  correct_option text not null,
  explanation text,
  marks integer not null default 1 check (marks > 0),
  sort_order integer not null default 0
);

create table if not exists public.test_attempts (
  id uuid primary key default gen_random_uuid(),
  test_id uuid not null references public.tests(id) on delete restrict,
  student_id uuid not null references public.profiles(id) on delete cascade,
  answers jsonb not null default '{}'::jsonb,
  score numeric(8,2) not null default 0,
  correct_count integer not null default 0,
  wrong_count integer not null default 0,
  unanswered_count integer not null default 0,
  submitted_at timestamptz not null default now()
);

create table if not exists public.study_notes (
  id uuid primary key default gen_random_uuid(),
  class_level integer not null check (class_level in (10,11,12)),
  stream text check (stream in ('science','arts') or stream is null),
  subject text not null,
  title text not null,
  file_path text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.admission_applications enable row level security;
alter table public.tests enable row level security;
alter table public.test_questions enable row level security;
alter table public.test_attempts enable row level security;
alter table public.study_notes enable row level security;

drop policy if exists "admin_manage_admissions" on public.admission_applications;
create policy "admin_manage_admissions" on public.admission_applications
for all to authenticated using (public.is_ccc_admin()) with check (public.is_ccc_admin());

drop policy if exists "student_submit_admission" on public.admission_applications;
create policy "student_submit_admission" on public.admission_applications
for insert to authenticated with check (student_id = auth.uid());

drop policy if exists "active_tests_visible" on public.tests;
create policy "active_tests_visible" on public.tests
for select to authenticated using (is_active or public.is_ccc_admin());

drop policy if exists "admin_manage_tests" on public.tests;
create policy "admin_manage_tests" on public.tests
for all to authenticated using (public.is_ccc_admin()) with check (public.is_ccc_admin());

drop policy if exists "admin_manage_questions" on public.test_questions;
create policy "admin_manage_questions" on public.test_questions
for all to authenticated using (public.is_ccc_admin()) with check (public.is_ccc_admin());

-- Students cannot read answer keys directly. A secure grading RPC/server endpoint is required
-- before live exams are enabled; only admins may read question rows at this stage.
drop policy if exists "admin_read_questions" on public.test_questions;
create policy "admin_read_questions" on public.test_questions
for select to authenticated using (public.is_ccc_admin());

drop policy if exists "student_read_own_attempts" on public.test_attempts;
create policy "student_read_own_attempts" on public.test_attempts
for select to authenticated using (student_id = auth.uid() or public.is_ccc_admin());

drop policy if exists "admin_manage_attempts" on public.test_attempts;
create policy "admin_manage_attempts" on public.test_attempts
for all to authenticated using (public.is_ccc_admin()) with check (public.is_ccc_admin());

drop policy if exists "student_read_active_notes" on public.study_notes;
create policy "student_read_active_notes" on public.study_notes
for select to authenticated using (is_active or public.is_ccc_admin());

drop policy if exists "admin_manage_notes" on public.study_notes;
create policy "admin_manage_notes" on public.study_notes
for all to authenticated using (public.is_ccc_admin()) with check (public.is_ccc_admin());

grant select, insert on public.admission_applications to authenticated;
grant select on public.tests, public.study_notes, public.test_attempts to authenticated;
grant all on public.tests, public.test_questions, public.study_notes, public.test_attempts to authenticated;

commit;

-- Important:
-- 1. Do not enable live tests until question delivery and grading run server-side;
--    exposing correct_option to student browsers would reveal answers.
-- 2. Upload PDFs to a private Supabase Storage bucket and issue authenticated,
--    short-lived signed URLs. Do not make student records or answer keys public.
-- 3. Keep service_role keys out of browser code.
