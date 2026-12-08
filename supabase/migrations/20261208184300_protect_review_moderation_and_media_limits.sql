-- Tighten review moderation, anonymous profile access, and ad media limits.
REVOKE SELECT ON TABLE public.profiles FROM anon;

CREATE OR REPLACE FUNCTION public.guard_review_mutation()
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
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'admin'
  ) INTO caller_is_admin;

  IF caller_is_admin THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.user_id IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION '口コミの投稿者情報が一致しません';
    END IF;
    NEW.status := 'visible';
    NEW.created_at := now();
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.ad_id IS DISTINCT FROM OLD.ad_id
     OR NEW.status IS DISTINCT FROM OLD.status
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION '口コミの管理状態・投稿者・対象広告・投稿日時は変更できません';
  END IF;

  IF OLD.status <> 'visible' THEN
    RAISE EXCEPTION '非表示の口コミは編集できません';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_review_mutation ON public.reviews;
CREATE TRIGGER guard_review_mutation
BEFORE INSERT OR UPDATE ON public.reviews
FOR EACH ROW
EXECUTE FUNCTION public.guard_review_mutation();

DROP POLICY IF EXISTS reviews_owner_or_admin_update ON public.reviews;
CREATE POLICY reviews_owner_or_admin_update
ON public.reviews
FOR UPDATE
TO authenticated
USING (
  (user_id = (SELECT auth.uid()) AND status = 'visible')
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
)
WITH CHECK (
  (user_id = (SELECT auth.uid()) AND status = 'visible')
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
  )
);

UPDATE storage.buckets
SET file_size_limit = 52428800
WHERE id = 'ad-media';

CREATE INDEX IF NOT EXISTS ad_network_partners_created_by_idx
ON public.ad_network_partners (created_by);
