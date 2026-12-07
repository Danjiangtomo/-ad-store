
BEGIN;
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS community_suspended boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS community_suspension_reason text,
  ADD COLUMN IF NOT EXISTS community_suspended_at timestamptz;

CREATE OR REPLACE FUNCTION public.admin_set_community_suspension(
  p_user_id uuid,
  p_suspended boolean,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE result public.profiles%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles admin_profile
    WHERE admin_profile.id=auth.uid() AND admin_profile.role='admin'
  ) THEN
    RAISE EXCEPTION '運営者権限が必要です';
  END IF;

  UPDATE public.profiles
  SET community_suspended=p_suspended,
      community_suspension_reason=CASE WHEN p_suspended THEN left(nullif(btrim(coalesce(p_reason,'')),''),500) ELSE NULL END,
      community_suspended_at=CASE WHEN p_suspended THEN now() ELSE NULL END
  WHERE id=p_user_id
  RETURNING * INTO result;

  IF NOT FOUND THEN RAISE EXCEPTION '対象の利用者が見つかりません'; END IF;

  RETURN jsonb_build_object(
    'user_id',result.id,
    'community_suspended',result.community_suspended,
    'community_suspension_reason',result.community_suspension_reason,
    'community_suspended_at',result.community_suspended_at
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_community_suspension(uuid,boolean,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_community_suspension(uuid,boolean,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_community_suspensions(p_user_ids uuid[])
RETURNS TABLE(id uuid,community_suspended boolean,community_suspension_reason text,community_suspended_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles admin_profile
    WHERE admin_profile.id=auth.uid() AND admin_profile.role='admin'
  ) THEN
    RAISE EXCEPTION '運営者権限が必要です';
  END IF;
  IF coalesce(cardinality(p_user_ids),0)>300 THEN
    RAISE EXCEPTION '一度に確認できる利用者は300人までです';
  END IF;
  RETURN QUERY
  SELECT p.id,p.community_suspended,p.community_suspension_reason,p.community_suspended_at
  FROM public.profiles p
  WHERE p.id=ANY(coalesce(p_user_ids,ARRAY[]::uuid[]));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_list_community_suspensions(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_community_suspensions(uuid[]) TO authenticated;

-- Community posting, commenting, liking and editing are blocked while a
-- moderator has placed a community-only restriction on the account.
DROP POLICY IF EXISTS community_posts_own_insert ON public.community_posts;
CREATE POLICY community_posts_own_insert
  ON public.community_posts FOR INSERT TO authenticated
  WITH CHECK (
    user_id=(SELECT auth.uid())
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  );
DROP POLICY IF EXISTS community_posts_own_update ON public.community_posts;
CREATE POLICY community_posts_own_update
  ON public.community_posts FOR UPDATE TO authenticated
  USING (
    user_id=(SELECT auth.uid()) AND status='visible'
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  )
  WITH CHECK (
    user_id=(SELECT auth.uid()) AND status='visible'
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  );

DROP POLICY IF EXISTS community_comments_own_insert ON public.community_comments;
CREATE POLICY community_comments_own_insert
  ON public.community_comments FOR INSERT TO authenticated
  WITH CHECK (
    user_id=(SELECT auth.uid())
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  );
DROP POLICY IF EXISTS community_comments_own_update ON public.community_comments;
CREATE POLICY community_comments_own_update
  ON public.community_comments FOR UPDATE TO authenticated
  USING (
    user_id=(SELECT auth.uid()) AND status='visible'
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  )
  WITH CHECK (
    user_id=(SELECT auth.uid()) AND status='visible'
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  );

DROP POLICY IF EXISTS community_likes_own_insert ON public.community_post_likes;
CREATE POLICY community_likes_own_insert
  ON public.community_post_likes FOR INSERT TO authenticated
  WITH CHECK (
    user_id=(SELECT auth.uid())
    AND NOT coalesce((SELECT p.community_suspended FROM public.profiles p WHERE p.id=(SELECT auth.uid())),false)
  );

CREATE INDEX IF NOT EXISTS profiles_community_suspended_idx
  ON public.profiles(id) WHERE community_suspended=true;
COMMIT;
