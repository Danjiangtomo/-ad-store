-- Prevent multiple visible reviews by the same user for the same ad.
-- Older duplicate visible reviews are retained but marked hidden before the index is created.
with ranked as (
  select id,
         row_number() over (
           partition by user_id, ad_id
           order by created_at desc, id desc
         ) as row_number
  from public.reviews
  where status = 'visible'
)
update public.reviews as r
set status = 'hidden'
from ranked
where ranked.id = r.id
  and ranked.row_number > 1;

create unique index if not exists reviews_one_visible_per_user_ad
  on public.reviews (user_id, ad_id)
  where status = 'visible';
