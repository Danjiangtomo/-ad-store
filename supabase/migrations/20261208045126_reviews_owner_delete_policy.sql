drop policy if exists reviews_delete_own on public.reviews;

create policy reviews_delete_own
on public.reviews
for delete
to authenticated
using ((select auth.uid()) = user_id);
