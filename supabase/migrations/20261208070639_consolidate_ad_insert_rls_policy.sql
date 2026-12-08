
DROP POLICY IF EXISTS ads_admin_create_network ON public.ads;
DROP POLICY IF EXISTS ads_create_approved_business_own ON public.ads;

CREATE POLICY ads_insert_owned_direct_or_admin_network
ON public.ads
FOR INSERT
TO authenticated
WITH CHECK (
  owner_id = (SELECT auth.uid())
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
          WHERE p.id = (SELECT auth.uid())
            AND p.role = 'business'
        )
        OR EXISTS (
          SELECT 1 FROM public.business_applications ba
          WHERE ba.user_id = (SELECT auth.uid())
            AND ba.status = 'approved'
        )
      )
    )
    OR (
      source_type = 'network'
      AND EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE p.id = (SELECT auth.uid())
          AND p.role = 'admin'
      )
    )
  )
);
