-- Public-read policies on ads, community posts/comments, and reviews include
-- admin checks against profiles. The anon role needs table-level SELECT so
-- those policy subqueries can run. RLS remains enabled and there is no anon
-- SELECT policy on profiles, so anonymous clients still receive zero profile rows.
GRANT SELECT ON TABLE public.profiles TO anon;
