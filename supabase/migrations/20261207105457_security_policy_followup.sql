
BEGIN;
-- PostgreSQL 17 adds MAINTAIN as a separate privilege. Remove it as well.
REVOKE MAINTAIN ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  REVOKE MAINTAIN ON TABLES FROM PUBLIC, anon, authenticated;

-- Authors may edit visible content, but cannot reverse a moderator's hide action.
DROP POLICY IF EXISTS community_posts_own_update ON public.community_posts;
CREATE POLICY community_posts_own_update
  ON public.community_posts FOR UPDATE TO authenticated
  USING (user_id=(SELECT auth.uid()) AND status='visible')
  WITH CHECK (user_id=(SELECT auth.uid()) AND status='visible');

DROP POLICY IF EXISTS community_comments_own_update ON public.community_comments;
CREATE POLICY community_comments_own_update
  ON public.community_comments FOR UPDATE TO authenticated
  USING (user_id=(SELECT auth.uid()) AND status='visible')
  WITH CHECK (user_id=(SELECT auth.uid()) AND status='visible');

-- Explicit deny policies document the deliberate server-only access to token
-- records and the private rate-limit store.
CREATE POLICY business_application_review_tokens_deny_clients
  ON public.business_application_review_tokens FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);
CREATE POLICY search_trend_rate_limits_deny_clients
  ON private.search_trend_rate_limits FOR ALL TO PUBLIC
  USING (false) WITH CHECK (false);
COMMIT;
