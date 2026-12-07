
BEGIN;

-- Least privilege: browser roles must never be able to truncate tables or
-- attach triggers / foreign-key references to application tables.
REVOKE TRUNCATE, REFERENCES, TRIGGER ON ALL TABLES IN SCHEMA public
  FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM PUBLIC, anon, authenticated;

-- The public review RLS policy already permits visible reviews to anon.
-- The SQL table privilege must also permit SELECT.
GRANT SELECT ON TABLE public.reviews TO anon;

-- Consistent Japan calendar date for daily stamp collection.
ALTER TABLE public.daily_stamps
  ALTER COLUMN stamp_date SET DEFAULT ((now() AT TIME ZONE 'Asia/Tokyo')::date);

CREATE OR REPLACE FUNCTION public.claim_daily_stamp()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  stamp_day date := (now() AT TIME ZONE 'Asia/Tokyo')::date;
  added integer := 0;
  total integer := 0;
  coupon_added integer := 0;
  cid uuid;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'ログインが必要です';
  END IF;

  INSERT INTO public.daily_stamps(user_id, stamp_date)
  VALUES (uid, stamp_day)
  ON CONFLICT (user_id, stamp_date) DO NOTHING;
  GET DIAGNOSTICS added = ROW_COUNT;

  SELECT count(*)::integer INTO total
  FROM public.daily_stamps
  WHERE user_id = uid;

  IF added = 1 AND total > 0 AND total % 10 = 0 THEN
    SELECT id INTO cid
    FROM public.coupons
    WHERE code = 'ADSTORE10' AND is_active = true
    LIMIT 1;

    IF cid IS NOT NULL THEN
      INSERT INTO public.user_coupons(user_id, coupon_id, stamp_milestone)
      VALUES (uid, cid, total)
      ON CONFLICT (user_id, stamp_milestone) DO NOTHING;
      GET DIAGNOSTICS coupon_added = ROW_COUNT;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'stamped', added = 1,
    'total_stamps', total,
    'coupon_earned', coupon_added = 1,
    'stamp_date', stamp_day
  );
END;
$function$;

-- Normalize whitespace correctly and limit trend writes to signed-in users.
-- A user can contribute at most once per 15 seconds, preventing simple spam.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;
CREATE TABLE IF NOT EXISTS private.search_trend_rate_limits (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  last_recorded_at timestamptz NOT NULL
);
ALTER TABLE private.search_trend_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.search_trend_rate_limits FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.record_search_term(p_term text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  normalized_term text;
  accepted boolean;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION '検索トレンドの記録にはログインが必要です';
  END IF;

  normalized_term := lower(
    btrim(regexp_replace(coalesce(p_term, ''), '[[:space:]　]+', ' ', 'g'))
  );

  IF char_length(normalized_term) < 2 OR char_length(normalized_term) > 60 THEN
    RETURN;
  END IF;

  INSERT INTO private.search_trend_rate_limits(user_id, last_recorded_at)
  VALUES (uid, clock_timestamp())
  ON CONFLICT (user_id) DO UPDATE
    SET last_recorded_at = EXCLUDED.last_recorded_at
    WHERE private.search_trend_rate_limits.last_recorded_at
      < clock_timestamp() - interval '15 seconds'
  RETURNING true INTO accepted;

  IF accepted IS DISTINCT FROM true THEN
    RETURN;
  END IF;

  INSERT INTO public.search_trends(term, search_count, updated_at)
  VALUES (normalized_term, 1, now())
  ON CONFLICT (term) DO UPDATE
    SET search_count = public.search_trends.search_count + 1,
        updated_at = now();
END;
$function$;
REVOKE ALL ON FUNCTION public.record_search_term(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_search_term(text) TO authenticated;

-- Bound the public profile-card RPC to the number of IDs used by the client
-- for a single page; only intentionally public fields are returned.
CREATE OR REPLACE FUNCTION public.get_public_profile_cards(p_user_ids uuid[])
RETURNS TABLE(id uuid, display_name text, avatar_url text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF coalesce(cardinality(p_user_ids), 0) > 300 THEN
    RAISE EXCEPTION '一度に取得できるプロフィールは300件までです';
  END IF;

  RETURN QUERY
  SELECT p.id, p.display_name, p.avatar_url
  FROM public.profiles p
  WHERE p.id = ANY(coalesce(p_user_ids, ARRAY[]::uuid[]));
END;
$function$;

-- Atomic business approval: status and advertiser role change together.
CREATE OR REPLACE FUNCTION public.admin_decide_business_application(
  p_application_id uuid,
  p_decision text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  app_row public.business_applications%ROWTYPE;
BEGIN
  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION '審査結果が不正です';
  END IF;

  UPDATE public.business_applications
  SET status = p_decision,
      reviewed_at = now()
  WHERE id = p_application_id
    AND status = 'pending'
  RETURNING * INTO app_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION '申請が見つからないか、すでに審査済みです';
  END IF;

  IF p_decision = 'approved' THEN
    UPDATE public.profiles
    SET role = 'business',
        updated_at = now()
    WHERE id = app_row.user_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION '企業アカウント権限を付与できませんでした';
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'id', app_row.id,
    'user_id', app_row.user_id,
    'company_name', app_row.company_name,
    'status', app_row.status
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_decide_business_application(uuid, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_decide_business_application(uuid, text)
  TO service_role;

-- Community moderation and user reports.
ALTER TABLE public.community_posts
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'visible';
ALTER TABLE public.community_comments
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'visible';

DO $block$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'community_posts_status_check'
      AND conrelid = 'public.community_posts'::regclass
  ) THEN
    ALTER TABLE public.community_posts
      ADD CONSTRAINT community_posts_status_check
      CHECK (status IN ('visible', 'hidden'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'community_comments_status_check'
      AND conrelid = 'public.community_comments'::regclass
  ) THEN
    ALTER TABLE public.community_comments
      ADD CONSTRAINT community_comments_status_check
      CHECK (status IN ('visible', 'hidden'));
  END IF;
END;
$block$;

DROP POLICY IF EXISTS community_posts_public_read ON public.community_posts;
CREATE POLICY community_posts_public_read
  ON public.community_posts FOR SELECT TO anon, authenticated
  USING (status = 'visible');
CREATE POLICY community_posts_owner_or_admin_read
  ON public.community_posts FOR SELECT TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  );
CREATE POLICY community_posts_admin_update
  ON public.community_posts FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  );

DROP POLICY IF EXISTS community_comments_public_read ON public.community_comments;
CREATE POLICY community_comments_public_read
  ON public.community_comments FOR SELECT TO anon, authenticated
  USING (status = 'visible');
CREATE POLICY community_comments_owner_or_admin_read
  ON public.community_comments FOR SELECT TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  );
CREATE POLICY community_comments_admin_update
  ON public.community_comments FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  );

CREATE TABLE IF NOT EXISTS public.community_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_type text NOT NULL CHECK (target_type IN ('post', 'comment')),
  post_id uuid REFERENCES public.community_posts(id) ON DELETE CASCADE,
  comment_id uuid REFERENCES public.community_comments(id) ON DELETE CASCADE,
  reporter_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 500),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'resolved', 'dismissed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT community_reports_target_check CHECK (
    (target_type = 'post' AND post_id IS NOT NULL AND comment_id IS NULL)
    OR
    (target_type = 'comment' AND comment_id IS NOT NULL AND post_id IS NULL)
  ),
  CONSTRAINT community_reports_unique_post UNIQUE (reporter_user_id, post_id),
  CONSTRAINT community_reports_unique_comment UNIQUE (reporter_user_id, comment_id)
);
ALTER TABLE public.community_reports ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE ON TABLE public.community_reports TO authenticated;

CREATE POLICY community_reports_insert_own
  ON public.community_reports FOR INSERT TO authenticated
  WITH CHECK (reporter_user_id = (SELECT auth.uid()));
CREATE POLICY community_reports_select_own_or_admin
  ON public.community_reports FOR SELECT TO authenticated
  USING (
    reporter_user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  );
CREATE POLICY community_reports_admin_update
  ON public.community_reports FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
    )
  );

CREATE INDEX IF NOT EXISTS community_reports_status_created_idx
  ON public.community_reports(status, created_at ASC);
CREATE INDEX IF NOT EXISTS community_reports_post_id_idx
  ON public.community_reports(post_id);
CREATE INDEX IF NOT EXISTS community_reports_comment_id_idx
  ON public.community_reports(comment_id);

-- Missing FK indexes identified by the database advisor.
CREATE INDEX IF NOT EXISTS ad_comments_user_id_idx
  ON public.ad_comments(user_id);
CREATE INDEX IF NOT EXISTS ad_reposts_ad_id_idx
  ON public.ad_reposts(ad_id);
CREATE INDEX IF NOT EXISTS ad_saves_ad_id_idx
  ON public.ad_saves(ad_id);
CREATE INDEX IF NOT EXISTS community_comments_user_id_idx
  ON public.community_comments(user_id);
CREATE INDEX IF NOT EXISTS community_post_likes_user_id_idx
  ON public.community_post_likes(user_id);
CREATE INDEX IF NOT EXISTS community_posts_user_id_idx
  ON public.community_posts(user_id);
CREATE INDEX IF NOT EXISTS reviews_user_id_idx
  ON public.reviews(user_id);
CREATE INDEX IF NOT EXISTS user_company_follows_company_user_id_idx
  ON public.user_company_follows(company_user_id);

-- Workload indexes for the active feed and review access paths.
CREATE INDEX IF NOT EXISTS ads_status_created_id_idx
  ON public.ads(status, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS community_posts_created_id_idx
  ON public.community_posts(created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS community_comments_post_created_id_idx
  ON public.community_comments(post_id, created_at ASC, id ASC);
CREATE INDEX IF NOT EXISTS reviews_ad_created_id_idx
  ON public.reviews(ad_id, created_at DESC, id DESC)
  WHERE status = 'visible';

COMMIT;
