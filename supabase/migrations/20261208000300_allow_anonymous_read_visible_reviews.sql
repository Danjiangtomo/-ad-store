-- Allow signed-out visitors to read public reviews without exposing profiles.
drop policy if exists reviews_read_visible_or_admin on public.reviews;

create policy reviews_public_read_visible
on public.reviews
for select
to anon, authenticated
using (status = 'visible');

create policy reviews_owner_read_own
on public.reviews
for select
to authenticated
using (user_id = (select auth.uid()));

create policy reviews_admin_read_all
on public.reviews
for select
to authenticated
using (
  exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.role = 'admin'
  )
);
