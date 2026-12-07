
BEGIN;
DROP POLICY IF EXISTS community_posts_public_read ON public.community_posts;
DROP POLICY IF EXISTS community_posts_owner_or_admin_read ON public.community_posts;
DROP POLICY IF EXISTS community_posts_admin_update ON public.community_posts;
DROP POLICY IF EXISTS community_posts_own_update ON public.community_posts;
CREATE POLICY community_posts_read_visible_owner_admin
  ON public.community_posts FOR SELECT TO anon, authenticated
  USING (
    status='visible'
    OR user_id=(SELECT auth.uid())
    OR EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
  );
CREATE POLICY community_posts_update_owner_admin
  ON public.community_posts FOR UPDATE TO authenticated
  USING (
    (user_id=(SELECT auth.uid()) AND status='visible'
      AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false))
    OR EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
  )
  WITH CHECK (
    (user_id=(SELECT auth.uid()) AND status='visible'
      AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false))
    OR EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
  );

DROP POLICY IF EXISTS community_comments_public_read ON public.community_comments;
DROP POLICY IF EXISTS community_comments_owner_or_admin_read ON public.community_comments;
DROP POLICY IF EXISTS community_comments_admin_update ON public.community_comments;
DROP POLICY IF EXISTS community_comments_own_update ON public.community_comments;
CREATE POLICY community_comments_read_visible_owner_admin
  ON public.community_comments FOR SELECT TO anon, authenticated
  USING (
    status='visible'
    OR user_id=(SELECT auth.uid())
    OR EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
  );
CREATE POLICY community_comments_update_owner_admin
  ON public.community_comments FOR UPDATE TO authenticated
  USING (
    (user_id=(SELECT auth.uid()) AND status='visible'
      AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false))
    OR EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
  )
  WITH CHECK (
    (user_id=(SELECT auth.uid()) AND status='visible'
      AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false))
    OR EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
  );
COMMIT;
