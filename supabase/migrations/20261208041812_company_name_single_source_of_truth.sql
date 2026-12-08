-- Keep the company profile as the single source of truth for the public company name.
CREATE OR REPLACE FUNCTION private.sync_company_profile_name_to_ads()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' OR NEW.company_name IS DISTINCT FROM OLD.company_name THEN
    UPDATE public.ads
       SET company_name = NEW.company_name,
           updated_at = now()
     WHERE owner_id = NEW.id
       AND company_name IS DISTINCT FROM NEW.company_name;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER company_profiles_sync_ads_after_insert
AFTER INSERT ON public.company_profiles
FOR EACH ROW
EXECUTE FUNCTION private.sync_company_profile_name_to_ads();

CREATE TRIGGER company_profiles_sync_ads_after_name_update
AFTER UPDATE OF company_name ON public.company_profiles
FOR EACH ROW
EXECUTE FUNCTION private.sync_company_profile_name_to_ads();

-- Ignore any company name submitted by the browser; always take it from the approved
-- company's profile (or initialize that profile from its approved application).
CREATE OR REPLACE FUNCTION private.set_ad_company_name_from_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  canonical_name text;
  approved_website text;
BEGIN
  SELECT cp.company_name
    INTO canonical_name
    FROM public.company_profiles cp
   WHERE cp.id = NEW.owner_id;

  IF canonical_name IS NULL THEN
    SELECT ba.company_name, ba.website_url
      INTO canonical_name, approved_website
      FROM public.business_applications ba
     WHERE ba.user_id = NEW.owner_id
       AND ba.status = 'approved'
     ORDER BY ba.created_at DESC
     LIMIT 1;

    IF canonical_name IS NOT NULL THEN
      INSERT INTO public.company_profiles (id, company_name, website_url)
      VALUES (NEW.owner_id, canonical_name, approved_website)
      ON CONFLICT (id) DO NOTHING;

      SELECT cp.company_name
        INTO canonical_name
        FROM public.company_profiles cp
       WHERE cp.id = NEW.owner_id;
    END IF;
  END IF;

  IF canonical_name IS NULL OR btrim(canonical_name) = '' THEN
    RAISE EXCEPTION '承認済みの企業プロフィールが見つかりません。企業プロフィールを確認してください。';
  END IF;

  NEW.company_name := canonical_name;
  RETURN NEW;
END;
$$;

CREATE TRIGGER ads_set_company_name_before_insert
BEFORE INSERT ON public.ads
FOR EACH ROW
EXECUTE FUNCTION private.set_ad_company_name_from_profile();

CREATE TRIGGER ads_set_company_name_before_owner_or_name_update
BEFORE UPDATE OF owner_id, company_name ON public.ads
FOR EACH ROW
EXECUTE FUNCTION private.set_ad_company_name_from_profile();

-- When an application is approved, ensure the company profile exists without
-- overwriting a profile that the company has already customized.
CREATE OR REPLACE FUNCTION private.promote_business_on_approval()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NEW.status = 'approved' AND OLD.status IS DISTINCT FROM NEW.status THEN
    UPDATE public.profiles
       SET role = 'business', updated_at = now()
     WHERE id = NEW.user_id
       AND role = 'user';

    INSERT INTO public.company_profiles (id, company_name, website_url)
    VALUES (NEW.user_id, NEW.company_name, NEW.website_url)
    ON CONFLICT (id) DO NOTHING;

    NEW.reviewed_at := now();
  ELSIF NEW.status = 'rejected' AND OLD.status IS DISTINCT FROM NEW.status THEN
    NEW.reviewed_at := now();
  END IF;
  RETURN NEW;
END;
$function$;

-- Approved applications also authorize an account whose profile role is admin.
DROP POLICY IF EXISTS ads_create_business_own ON public.ads;
CREATE POLICY ads_create_approved_business_own
ON public.ads
FOR INSERT
TO authenticated
WITH CHECK (
  owner_id = (SELECT auth.uid())
  AND (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid()) AND p.role = 'business'
    )
    OR EXISTS (
      SELECT 1 FROM public.business_applications ba
      WHERE ba.user_id = (SELECT auth.uid()) AND ba.status = 'approved'
    )
  )
);

-- Repair existing denormalized names immediately.
UPDATE public.ads a
   SET company_name = cp.company_name,
       updated_at = now()
  FROM public.company_profiles cp
 WHERE cp.id = a.owner_id
   AND a.company_name IS DISTINCT FROM cp.company_name;

REVOKE ALL ON FUNCTION private.sync_company_profile_name_to_ads() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.set_ad_company_name_from_profile() FROM PUBLIC, anon, authenticated;
