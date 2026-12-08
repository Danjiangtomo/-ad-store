-- Allow signed-out visitors to browse approved ads.
-- Keep owner/admin visibility separate so anon does not need access to profiles.
drop policy if exists ads_read_published_or_owned on public.ads;

create policy ads_public_read_approved
on public.ads
for select
to anon, authenticated
using (status = 'approved');

create policy ads_owner_read_own
on public.ads
for select
to authenticated
using (owner_id = (select auth.uid()));

create policy ads_admin_read_all
on public.ads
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
