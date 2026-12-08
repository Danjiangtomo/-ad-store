
CREATE OR REPLACE FUNCTION public.guard_community_content_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  caller_is_admin boolean := false;
BEGIN
  IF current_user <> 'authenticated' THEN
    RETURN NEW;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.role = 'admin'
  ) INTO caller_is_admin;

  IF caller_is_admin THEN
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'community_posts' THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
       OR NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION '投稿ID・投稿者・投稿日時・公開状態は変更できません';
    END IF;
    IF NEW.ad_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.ads a
      WHERE a.id = NEW.ad_id AND a.status = 'approved'
    ) THEN
      RAISE EXCEPTION '公開中の広告だけを投稿に添付できます';
    END IF;
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'community_comments' THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.post_id IS DISTINCT FROM OLD.post_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
       OR NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'コメントID・投稿者・対象投稿・投稿日時・公開状態は変更できません';
    END IF;
    IF OLD.status <> 'visible' THEN
      RAISE EXCEPTION '非表示のコメントは編集できません';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.community_posts p
      WHERE p.id = NEW.post_id AND p.status = 'visible'
    ) THEN
      RAISE EXCEPTION '公開中の投稿にだけコメントできます';
    END IF;
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_community_content_update ON public.community_posts;
CREATE TRIGGER guard_community_content_update
BEFORE UPDATE ON public.community_posts
FOR EACH ROW EXECUTE FUNCTION public.guard_community_content_update();

DROP TRIGGER IF EXISTS guard_community_comment_update ON public.community_comments;
CREATE TRIGGER guard_community_comment_update
BEFORE UPDATE ON public.community_comments
FOR EACH ROW EXECUTE FUNCTION public.guard_community_content_update();

DROP POLICY IF EXISTS community_comments_own_insert ON public.community_comments;
CREATE POLICY community_comments_own_insert
ON public.community_comments
FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND NOT COALESCE((
    SELECT p.community_suspended FROM public.profiles p
    WHERE p.id = (SELECT auth.uid())
  ), false)
  AND EXISTS (
    SELECT 1 FROM public.community_posts p
    WHERE p.id = community_comments.post_id AND p.status = 'visible'
  )
);

DROP POLICY IF EXISTS community_comments_read_visible_owner_admin ON public.community_comments;
CREATE POLICY community_comments_read_visible_owner_admin
ON public.community_comments
FOR SELECT TO anon, authenticated
USING (
  (
    status = 'visible'
    AND EXISTS (
      SELECT 1 FROM public.community_posts p
      WHERE p.id = community_comments.post_id AND p.status = 'visible'
    )
  )
  OR user_id = (SELECT auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
);

DROP POLICY IF EXISTS community_comments_update_owner_admin ON public.community_comments;
CREATE POLICY community_comments_update_owner_admin
ON public.community_comments
FOR UPDATE TO authenticated
USING (
  (
    user_id = (SELECT auth.uid())
    AND status = 'visible'
    AND NOT COALESCE((
      SELECT p.community_suspended FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
    ), false)
    AND EXISTS (
      SELECT 1 FROM public.community_posts p
      WHERE p.id = community_comments.post_id AND p.status = 'visible'
    )
  )
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
)
WITH CHECK (
  (
    user_id = (SELECT auth.uid())
    AND status = 'visible'
    AND NOT COALESCE((
      SELECT p.community_suspended FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
    ), false)
    AND EXISTS (
      SELECT 1 FROM public.community_posts p
      WHERE p.id = community_comments.post_id AND p.status = 'visible'
    )
  )
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
);

DROP POLICY IF EXISTS community_likes_own_insert ON public.community_post_likes;
CREATE POLICY community_likes_own_insert
ON public.community_post_likes
FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND NOT COALESCE((
    SELECT p.community_suspended FROM public.profiles p
    WHERE p.id = (SELECT auth.uid())
  ), false)
  AND EXISTS (
    SELECT 1 FROM public.community_posts p
    WHERE p.id = community_post_likes.post_id AND p.status = 'visible'
  )
);

DROP POLICY IF EXISTS community_likes_public_read ON public.community_post_likes;
CREATE POLICY community_likes_public_read
ON public.community_post_likes
FOR SELECT TO anon, authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.community_posts p
    WHERE p.id = community_post_likes.post_id AND p.status = 'visible'
  )
);

DROP POLICY IF EXISTS community_posts_own_insert ON public.community_posts;
CREATE POLICY community_posts_own_insert
ON public.community_posts
FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND NOT COALESCE((
    SELECT p.community_suspended FROM public.profiles p
    WHERE p.id = (SELECT auth.uid())
  ), false)
  AND (
    ad_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.ads a
      WHERE a.id = community_posts.ad_id AND a.status = 'approved'
    )
  )
);

DROP POLICY IF EXISTS community_posts_update_owner_admin ON public.community_posts;
CREATE POLICY community_posts_update_owner_admin
ON public.community_posts
FOR UPDATE TO authenticated
USING (
  (
    user_id = (SELECT auth.uid())
    AND status = 'visible'
    AND NOT COALESCE((
      SELECT p.community_suspended FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
    ), false)
  )
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
)
WITH CHECK (
  (
    user_id = (SELECT auth.uid())
    AND status = 'visible'
    AND NOT COALESCE((
      SELECT p.community_suspended FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
    ), false)
    AND (
      ad_id IS NULL
      OR EXISTS (
        SELECT 1 FROM public.ads a
        WHERE a.id = community_posts.ad_id AND a.status = 'approved'
      )
    )
  )
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
);

DROP POLICY IF EXISTS company_follows_insert_own ON public.user_company_follows;
CREATE POLICY company_follows_insert_own
ON public.user_company_follows
FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND company_user_id <> (SELECT auth.uid())
  AND EXISTS (
    SELECT 1 FROM public.company_profiles cp
    WHERE cp.id = user_company_follows.company_user_id
  )
);
