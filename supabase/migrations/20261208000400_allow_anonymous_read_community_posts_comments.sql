-- Separate public community reads from authenticated owner/admin visibility.
-- This avoids anon SELECT policies evaluating private profiles-table lookups.
drop policy if exists community_posts_read_visible_owner_admin on public.community_posts;

create policy community_posts_public_read_visible
on public.community_posts
for select
to anon, authenticated
using (status = 'visible');

create policy community_posts_owner_read_own
on public.community_posts
for select
to authenticated
using (user_id = (select auth.uid()));

create policy community_posts_admin_read_all
on public.community_posts
for select
to authenticated
using (
  exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  )
);

drop policy if exists community_comments_read_visible_owner_admin on public.community_comments;

create policy community_comments_public_read_visible
on public.community_comments
for select
to anon, authenticated
using (
  status = 'visible'
  and exists (
    select 1 from public.community_posts p
    where p.id = community_comments.post_id
      and p.status = 'visible'
  )
);

create policy community_comments_owner_read_own
on public.community_comments
for select
to authenticated
using (user_id = (select auth.uid()));

create policy community_comments_admin_read_all
on public.community_comments
for select
to authenticated
using (
  exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  )
);
