-- CCC Kuwari: reliable student profile creation on Supabase Auth signup
-- Run this in Supabase SQL Editor after schema.sql.
-- Safe to re-run: replaces only this trigger/function.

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
    coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'), ''), split_part(new.email, '@', 1)),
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

grant select, insert, update on public.profiles to authenticated;
