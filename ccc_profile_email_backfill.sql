-- CCC Kuwari: backfill profile email and repair existing student profiles.
begin;

alter table public.profiles
  add column if not exists email text;

-- Backfill existing profiles and create missing profile rows for existing Auth users.
insert into public.profiles (id, full_name, email, phone, class_level, role)
select
  u.id,
  coalesce(nullif(u.raw_user_meta_data->>'full_name',''), split_part(u.email,'@',1), 'Student'),
  u.email,
  nullif(u.raw_user_meta_data->>'phone',''),
  case
    when coalesce(u.raw_user_meta_data->>'class_level','') ~ '^(10|11|12)$'
    then (u.raw_user_meta_data->>'class_level')::integer
    else null
  end,
  'student'
from auth.users u
on conflict (id) do update
set email = excluded.email,
    full_name = case
      when public.profiles.full_name is null or public.profiles.full_name = ''
      then excluded.full_name else public.profiles.full_name end,
    phone = coalesce(nullif(public.profiles.phone,''), excluded.phone),
    class_level = coalesce(public.profiles.class_level, excluded.class_level);

-- New signups: keep profile creation inside the trusted database trigger.
create or replace function public.ccc_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, email, phone, class_level, role)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'full_name',''), split_part(new.email,'@',1), 'Student'),
    new.email,
    nullif(new.raw_user_meta_data->>'phone',''),
    case
      when coalesce(new.raw_user_meta_data->>'class_level','') ~ '^(10|11|12)$'
      then (new.raw_user_meta_data->>'class_level')::integer
      else null
    end,
    'student'
  )
  on conflict (id) do update
  set email = excluded.email,
      full_name = case
        when public.profiles.full_name is null or public.profiles.full_name = ''
        then excluded.full_name else public.profiles.full_name end,
      phone = coalesce(nullif(public.profiles.phone,''), excluded.phone),
      class_level = coalesce(public.profiles.class_level, excluded.class_level);

  return new;
end;
$$;

commit;
