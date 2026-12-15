-- Creative Coaching Classes: Supabase starter schema
-- Run in Supabase SQL Editor. Review policies before production use.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  phone text,
  class_level integer check (class_level in (10,11,12)),
  role text not null default 'student' check (role in ('student','admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.fee_records (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  fee_month text not null,
  status text not null default 'pending' check (status in ('pending','paid','rejected')),
  receipt_number text unique,
  verified_by uuid references public.profiles(id),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

-- SECURITY DEFINER helper avoids recursive RLS checks on profiles.
create or replace function public.is_ccc_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

revoke all on function public.is_ccc_admin() from public;
grant execute on function public.is_ccc_admin() to authenticated;

alter table public.profiles enable row level security;
alter table public.fee_records enable row level security;

create policy "profile_select_self_or_admin" on public.profiles
for select to authenticated
using (id = auth.uid() or public.is_ccc_admin());

create policy "profile_insert_self_student" on public.profiles
for insert to authenticated
with check (id = auth.uid() and role = 'student');

create policy "profile_update_self_non_admin" on public.profiles
for update to authenticated
using (id = auth.uid() and role = 'student')
with check (id = auth.uid() and role = 'student');

create policy "fees_select_self_or_admin" on public.fee_records
for select to authenticated
using (student_id = auth.uid() or public.is_ccc_admin());

create policy "fees_insert_self_pending" on public.fee_records
for insert to authenticated
with check (student_id = auth.uid() and status = 'pending' and verified_by is null and verified_at is null);

create policy "fees_update_admin" on public.fee_records
for update to authenticated
using (public.is_ccc_admin())
with check (public.is_ccc_admin());

-- After creating the owner's account through the app, promote that exact profile:
-- update public.profiles set role = 'admin' where id = '<OWNER_AUTH_USER_UUID>';
-- Do this only from the Supabase SQL editor as project owner.
