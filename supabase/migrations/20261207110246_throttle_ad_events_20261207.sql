
BEGIN;
CREATE TABLE IF NOT EXISTS private.ad_event_rate_limits(
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  ad_id uuid NOT NULL REFERENCES public.ads(id) ON DELETE CASCADE,
  event_type text NOT NULL CHECK(event_type IN ('view','click')),
  last_recorded_at timestamptz NOT NULL,
  PRIMARY KEY(user_id,ad_id,event_type)
);
ALTER TABLE private.ad_event_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.ad_event_rate_limits FROM PUBLIC, anon, authenticated;

CREATE POLICY ad_event_rate_limits_deny_clients
  ON private.ad_event_rate_limits FOR ALL TO PUBLIC
  USING(false) WITH CHECK(false);

CREATE OR REPLACE FUNCTION public.record_ad_event(p_ad_id uuid,p_event text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  accepted boolean;
  cooldown interval;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'ログインが必要です'; END IF;
  IF p_event NOT IN ('view','click') THEN RAISE EXCEPTION '不正なイベント'; END IF;

  cooldown := CASE WHEN p_event='view' THEN interval '30 minutes' ELSE interval '1 minute' END;

  INSERT INTO private.ad_event_rate_limits(user_id,ad_id,event_type,last_recorded_at)
  SELECT uid,a.id,p_event,clock_timestamp()
  FROM public.ads a
  WHERE a.id=p_ad_id AND a.status='approved'
  ON CONFLICT(user_id,ad_id,event_type) DO UPDATE
    SET last_recorded_at=EXCLUDED.last_recorded_at
    WHERE private.ad_event_rate_limits.last_recorded_at < clock_timestamp()-cooldown
  RETURNING true INTO accepted;

  IF accepted IS DISTINCT FROM true THEN RETURN; END IF;

  IF p_event='view' THEN
    UPDATE public.ads SET views=views+1 WHERE id=p_ad_id AND status='approved';
  ELSE
    UPDATE public.ads SET clicks=clicks+1 WHERE id=p_ad_id AND status='approved';
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.record_ad_event(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.record_ad_event(uuid,text) TO authenticated;
COMMIT;
