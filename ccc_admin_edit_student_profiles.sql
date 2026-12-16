-- Allow authenticated CCC admins to edit student profile details.
drop policy if exists "profiles_admin_update_students" on public.profiles;
create policy "profiles_admin_update_students"
on public.profiles
for update
to authenticated
using (public.is_ccc_admin())
with check (public.is_ccc_admin());
