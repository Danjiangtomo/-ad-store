-- AD STORE: external inventory foundation and stricter direct-ad ownership
CREATE TABLE IF NOT EXISTS public.ad_network_partners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  integration_type text NOT NULL DEFAULT 'manual'
    CHECK (integration_type IN ('manual','vast','api','sdk')),
  connection_status text NOT NULL DEFAULT 'not_connected'
    CHECK (connection_status IN ('not_connected','manual_ready','testing','paused')),
  website_url text,
  notes text NOT NULL DEFAULT '',
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL DEFAULT auth.uid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ad_network_partners_website_https
    CHECK (website_url IS NULL OR website_url ~ '^https://')
);
ALTER TABLE public.ads
  ADD COLUMN IF NOT EXISTS source_type text NOT NULL DEFAULT 'direct',
  ADD COLUMN IF NOT EXISTS placement text NOT NULL DEFAULT 'all',
  ADD COLUMN IF NOT EXISTS external_provider text,
  ADD COLUMN IF NOT EXISTS external_campaign_id text,
  ADD COLUMN IF NOT EXISTS network_partner_id uuid;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='ads_source_type_check' AND conrelid='public.ads'::regclass) THEN
    ALTER TABLE public.ads ADD CONSTRAINT ads_source_type_check CHECK (source_type IN ('direct','network'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='ads_placement_check' AND conrelid='public.ads'::regclass) THEN
    ALTER TABLE public.ads ADD CONSTRAINT ads_placement_check CHECK (placement IN ('all','feed','search','reels'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='ads_network_inventory_fields_check' AND conrelid='public.ads'::regclass) THEN
    ALTER TABLE public.ads ADD CONSTRAINT ads_network_inventory_fields_check CHECK (
      (source_type='direct' AND network_partner_id IS NULL AND external_provider IS NULL AND external_campaign_id IS NULL AND placement='all')
      OR
      (source_type='network' AND network_partner_id IS NOT NULL
        AND nullif(btrim(external_provider),'') IS NOT NULL
        AND nullif(btrim(external_campaign_id),'') IS NOT NULL
        AND media_type IN ('image','video') AND nullif(btrim(media_url),'') IS NOT NULL
        AND media_url ~ '^https://' AND nullif(btrim(target_url),'') IS NOT NULL
        AND target_url ~ '^https://' AND (placement <> 'reels' OR media_type='video'))
    );
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='ads_network_partner_id_fkey' AND conrelid='public.ads'::regclass) THEN
    ALTER TABLE public.ads ADD CONSTRAINT ads_network_partner_id_fkey
      FOREIGN KEY (network_partner_id) REFERENCES public.ad_network_partners(id) ON DELETE RESTRICT;
  END IF;
END $$;
CREATE INDEX IF NOT EXISTS ads_placement_status_created_idx ON public.ads (placement, status, created_at DESC);
CREATE INDEX IF NOT EXISTS ads_network_partner_id_idx ON public.ads (network_partner_id) WHERE source_type='network';
CREATE UNIQUE INDEX IF NOT EXISTS ads_network_campaign_unique ON public.ads (network_partner_id, external_campaign_id) WHERE source_type='network';
ALTER TABLE public.ad_network_partners ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.ad_network_partners FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.ad_network_partners TO authenticated;
DROP POLICY IF EXISTS ad_network_partners_admin_select ON public.ad_network_partners;
CREATE POLICY ad_network_partners_admin_select ON public.ad_network_partners FOR SELECT TO authenticated USING (private.is_adstore_admin());
DROP POLICY IF EXISTS ad_network_partners_admin_insert ON public.ad_network_partners;
CREATE POLICY ad_network_partners_admin_insert ON public.ad_network_partners FOR INSERT TO authenticated WITH CHECK (private.is_adstore_admin());
DROP POLICY IF EXISTS ad_network_partners_admin_update ON public.ad_network_partners;
CREATE POLICY ad_network_partners_admin_update ON public.ad_network_partners FOR UPDATE TO authenticated USING (private.is_adstore_admin()) WITH CHECK (private.is_adstore_admin());
DROP POLICY IF EXISTS ad_network_partners_admin_delete ON public.ad_network_partners;
CREATE POLICY ad_network_partners_admin_delete ON public.ad_network_partners FOR DELETE TO authenticated USING (private.is_adstore_admin());
DROP POLICY IF EXISTS ads_create_approved_business_own ON public.ads;
CREATE POLICY ads_create_approved_business_own ON public.ads FOR INSERT TO authenticated WITH CHECK (
  owner_id=(SELECT auth.uid()) AND source_type='direct' AND placement='all'
  AND network_partner_id IS NULL AND external_provider IS NULL AND external_campaign_id IS NULL
  AND (EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='business')
    OR EXISTS (SELECT 1 FROM public.business_applications ba WHERE ba.user_id=(SELECT auth.uid()) AND ba.status='approved'))
);
DROP POLICY IF EXISTS ads_admin_create_network ON public.ads;
CREATE POLICY ads_admin_create_network ON public.ads FOR INSERT TO authenticated WITH CHECK (
  owner_id=(SELECT auth.uid()) AND source_type='network'
  AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='admin')
);
CREATE OR REPLACE FUNCTION public.guard_ads_owner_update()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role='admin') THEN RETURN NEW; END IF;
  IF OLD.owner_id IS DISTINCT FROM NEW.owner_id THEN RAISE EXCEPTION '広告の所有者は変更できません'; END IF;
  IF OLD.views IS DISTINCT FROM NEW.views OR OLD.clicks IS DISTINCT FROM NEW.clicks THEN RAISE EXCEPTION '閲覧数・クリック数は変更できません'; END IF;
  IF OLD.source_type <> 'direct' OR NEW.source_type <> 'direct' OR NEW.network_partner_id IS NOT NULL
     OR NEW.external_provider IS NOT NULL OR NEW.external_campaign_id IS NOT NULL OR NEW.placement <> 'all' THEN
    RAISE EXCEPTION '外部提携広告の情報は変更できません';
  END IF;
  IF NEW.status NOT IN ('pending','cancelled') THEN RAISE EXCEPTION '広告は審査待ちまたは取り下げ状態に限り更新できます'; END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION private.set_ad_company_name_from_profile()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
DECLARE canonical_name text; approved_website text;
BEGIN
  IF NEW.source_type='network' THEN
    IF nullif(btrim(NEW.company_name),'') IS NULL THEN RAISE EXCEPTION '提携広告の表示企業名を入力してください'; END IF;
    RETURN NEW;
  END IF;
  SELECT cp.company_name INTO canonical_name FROM public.company_profiles cp WHERE cp.id=NEW.owner_id;
  IF canonical_name IS NULL THEN
    SELECT ba.company_name,ba.website_url INTO canonical_name,approved_website FROM public.business_applications ba
    WHERE ba.user_id=NEW.owner_id AND ba.status='approved' ORDER BY ba.created_at DESC LIMIT 1;
    IF canonical_name IS NOT NULL THEN
      INSERT INTO public.company_profiles(id,company_name,website_url) VALUES(NEW.owner_id,canonical_name,approved_website) ON CONFLICT(id) DO NOTHING;
      SELECT cp.company_name INTO canonical_name FROM public.company_profiles cp WHERE cp.id=NEW.owner_id;
    END IF;
  END IF;
  IF canonical_name IS NULL OR btrim(canonical_name)='' THEN RAISE EXCEPTION '承認済みの企業プロフィールが見つかりません。企業プロフィールを確認してください。'; END IF;
  NEW.company_name:=canonical_name;RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION private.sync_company_profile_name_to_ads()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
BEGIN
  IF TG_OP='INSERT' OR NEW.company_name IS DISTINCT FROM OLD.company_name THEN
    UPDATE public.ads SET company_name=NEW.company_name,updated_at=now()
      WHERE owner_id=NEW.id AND source_type='direct' AND company_name IS DISTINCT FROM NEW.company_name;
  END IF;
  RETURN NEW;
END;
$function$;
