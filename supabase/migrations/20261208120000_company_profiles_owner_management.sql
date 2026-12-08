create table if not exists public.company_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  company_name text not null check (char_length(company_name) between 1 and 120),
  description text not null default '' check (char_length(description) <= 2000),
  website_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.company_profiles enable row level security;

grant select on public.company_profiles to anon, authenticated;
grant insert, update on public.company_profiles to authenticated;

drop policy if exists company_profiles_public_read on public.company_profiles;
create policy company_profiles_public_read
on public.company_profiles for select
to anon, authenticated
using (true);

drop policy if exists company_profiles_owner_insert on public.company_profiles;
create policy company_profiles_owner_insert
on public.company_profiles for insert
to authenticated
with check (
  id = (select auth.uid())
  and exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'business'
  )
);

drop policy if exists company_profiles_owner_update on public.company_profiles;
create policy company_profiles_owner_update
on public.company_profiles for update
to authenticated
using (
  id = (select auth.uid())
  and exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'business'
  )
)
with check (
  id = (select auth.uid())
  and exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'business'
  )
);

insert into public.company_profiles (id, company_name, website_url)
select distinct on (ba.user_id)
  ba.user_id, ba.company_name, ba.website_url
from public.business_applications ba
join public.profiles p on p.id = ba.user_id and p.role = 'business'
where ba.status = 'approved'
order by ba.user_id, coalesce(ba.reviewed_at, ba.created_at) desc, ba.created_at desc
on conflict (id) do nothing;
