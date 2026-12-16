-- CCC Kuwari: database connection + student profile setup
-- Run in Supabase SQL Editor after schema.sql.
-- Additive and safe to re-run. Does not delete existing student data.

begin;

-- Existing fee dashboard expects this field.
alter table public.profiles
  add column if not exists father_name text;

-- Keep profile reads available to the signed-in student and CCC admins.
alter table public.profiles enable row level security;

-- Create the student profile automatically when Supabase Auth creates a user.
-- SECURITY DEFINER allows this trigger to insert despite client-side RLS.
create or replace function public.ccc_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, phone, class_level, role)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'), ''), split_part(coalesce(new.email, ''), '@', 1)),
    nullif(trim(new.raw_user_meta_data->>'phone'), ''),
    case
      when (new.raw_user_meta_data->>'class_level') ~ '^(10|11|12)$'
      then (new.raw_user_meta_data->>'class_level')::integer
      else null
    end,
    'student'
  )
  on conflict (id) do update
    set full_name = excluded.full_name,
        phone = coalesce(excluded.phone, public.profiles.phone),
        class_level = coalesce(excluded.class_level, public.profiles.class_level);
  return new;
end;
$$;

drop trigger if exists ccc_on_auth_user_created on auth.users;
create trigger ccc_on_auth_user_created
after insert on auth.users
for each row execute function public.ccc_handle_new_user();

-- Minimal connection check: run after signing in as a student in the website.
grant select on public.profiles to authenticated;

commit;

-- Verification query (run separately in SQL Editor):
-- select id, full_name, phone, class_level, role, created_at
-- from public.profiles order by created_at desc limit 10;

-- Important:
-- 1. Never put the service_role key or database password in website code.
-- 2. This SQL must be run in the correct Supabase project.
-- 3. Registration/login can only be confirmed after testing with a real test account.
