DROP POLICY IF EXISTS ad_media_business_upload ON storage.objects;

CREATE POLICY ad_media_business_upload
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'ad-media'
  AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
  AND (
    EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
        AND p.role = 'business'
    )
    OR EXISTS (
      SELECT 1
      FROM public.business_applications ba
      WHERE ba.user_id = (SELECT auth.uid())
        AND ba.status = 'approved'
    )
  )
);