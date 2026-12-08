drop policy if exists company_profiles_owner_insert on public.company_profiles;
create policy company_profiles_owner_insert
on public.company_profiles for insert
to authenticated
with check (
  id = (select auth.uid())
  and (
    exists (select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='business')
    or exists (select 1 from public.business_applications ba where ba.user_id=(select auth.uid()) and ba.status='approved')
  )
);

drop policy if exists company_profiles_owner_update on public.company_profiles;
create policy company_profiles_owner_update
on public.company_profiles for update
to authenticated
using (
  id = (select auth.uid())
  and (
    exists (select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='business')
    or exists (select 1 from public.business_applications ba where ba.user_id=(select auth.uid()) and ba.status='approved')
  )
)
with check (
  id = (select auth.uid())
  and (
    exists (select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='business')
    or exists (select 1 from public.business_applications ba where ba.user_id=(select auth.uid()) and ba.status='approved')
  )
);

insert into public.company_profiles (id,company_name,website_url)
select distinct on (ba.user_id) ba.user_id,ba.company_name,ba.website_url
from public.business_applications ba
where ba.status='approved'
order by ba.user_id,coalesce(ba.reviewed_at,ba.created_at) desc,ba.created_at desc
on conflict (id) do nothing;