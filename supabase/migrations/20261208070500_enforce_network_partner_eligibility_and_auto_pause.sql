-- Enforce partner eligibility in the database, and stop inventory when partner is paused.
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='ad_network_partner_manual_ready_only_for_manual' AND conrelid='public.ad_network_partners'::regclass) THEN
  ALTER TABLE public.ad_network_partners
   ADD CONSTRAINT ad_network_partner_manual_ready_only_for_manual
   CHECK (connection_status <> 'manual_ready' OR integration_type='manual');
 END IF;
END $$;

CREATE OR REPLACE FUNCTION public.ensure_network_ad_partner_ready()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
 partner_row record;
BEGIN
 IF NEW.source_type <> 'network' THEN RETURN NEW; END IF;

 SELECT p.name,p.integration_type,p.connection_status
   INTO partner_row
   FROM public.ad_network_partners p
  WHERE p.id=NEW.network_partner_id
  FOR KEY SHARE;

 IF NOT FOUND THEN
  RAISE EXCEPTION '提携先が見つかりません。提携先の設定を確認してください。';
 END IF;
 IF partner_row.integration_type <> 'manual' THEN
  RAISE EXCEPTION 'この提携先は手動素材登録に対応していません。';
 END IF;
 IF NEW.external_provider IS DISTINCT FROM partner_row.name THEN
  RAISE EXCEPTION '提携先名が登録情報と一致しません。';
 END IF;
 IF NEW.status IN ('pending','approved') AND partner_row.connection_status <> 'manual_ready' THEN
  RAISE EXCEPTION 'この提携先は契約確認済み・手動素材登録可の状態ではありません。';
 END IF;
 IF TG_OP='INSERT' AND NEW.status <> 'pending' THEN
  RAISE EXCEPTION '提携広告は審査待ちとして登録してください。';
 END IF;
 RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS ads_validate_network_partner ON public.ads;
CREATE TRIGGER ads_validate_network_partner
BEFORE INSERT OR UPDATE OF source_type,network_partner_id,external_provider,external_campaign_id,status
ON public.ads
FOR EACH ROW EXECUTE FUNCTION public.ensure_network_ad_partner_ready();

CREATE OR REPLACE FUNCTION private.pause_network_ads_when_partner_unavailable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
 IF OLD.connection_status='manual_ready' AND NEW.connection_status<>'manual_ready' THEN
  UPDATE public.ads
     SET status='paused', updated_at=now()
   WHERE source_type='network'
     AND network_partner_id=NEW.id
     AND status='approved';
 END IF;
 RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS ad_network_partner_pause_inventory ON public.ad_network_partners;
CREATE TRIGGER ad_network_partner_pause_inventory
AFTER UPDATE OF connection_status ON public.ad_network_partners
FOR EACH ROW EXECUTE FUNCTION private.pause_network_ads_when_partner_unavailable();
