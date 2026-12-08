
CREATE OR REPLACE FUNCTION public.force_new_ad_pending()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user <> 'authenticated' THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.role = 'admin'
  ) THEN
    RETURN NEW;
  END IF;

  IF NEW.owner_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION '広告の所有者が一致しません';
  END IF;

  NEW.status := 'pending';
  NEW.views := 0;
  NEW.clicks := 0;
  NEW.created_at := now();
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS force_new_ad_pending ON public.ads;
CREATE TRIGGER force_new_ad_pending
BEFORE INSERT ON public.ads
FOR EACH ROW EXECUTE FUNCTION public.force_new_ad_pending();

DROP POLICY IF EXISTS ads_insert_owned_direct_or_admin_network ON public.ads;
CREATE POLICY ads_insert_owned_direct_or_admin_network
ON public.ads
FOR INSERT TO authenticated
WITH CHECK (
  owner_id = (SELECT auth.uid())
  AND status = 'pending'
  AND (
    (
      source_type = 'direct'
      AND placement = 'all'
      AND network_partner_id IS NULL
      AND external_provider IS NULL
      AND external_campaign_id IS NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.profiles p
          WHERE p.id = (SELECT auth.uid()) AND p.role IN ('business','admin')
        )
        OR EXISTS (
          SELECT 1 FROM public.business_applications ba
          WHERE ba.user_id = (SELECT auth.uid()) AND ba.status = 'approved'
        )
      )
    )
    OR (
      source_type = 'network'
      AND EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE p.id = (SELECT auth.uid()) AND p.role = 'admin'
      )
    )
  )
);
