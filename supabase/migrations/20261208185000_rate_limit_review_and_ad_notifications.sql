-- Add server-side cooldowns for user-triggered email notifications.
CREATE TABLE IF NOT EXISTS private.notification_rate_limits (
  notification_key text PRIMARY KEY,
  last_sent_at timestamptz NOT NULL
);

ALTER TABLE private.notification_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.notification_rate_limits FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.claim_notification_slot(
  p_notification_key text,
  p_cooldown_seconds integer DEFAULT 600
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  claimed boolean := false;
BEGIN
  IF p_notification_key IS NULL
     OR char_length(p_notification_key) NOT BETWEEN 1 AND 200
     OR p_cooldown_seconds < 60
     OR p_cooldown_seconds > 86400 THEN
    RAISE EXCEPTION 'Invalid notification rate limit parameters';
  END IF;

  INSERT INTO private.notification_rate_limits(notification_key, last_sent_at)
  VALUES (p_notification_key, clock_timestamp())
  ON CONFLICT (notification_key) DO UPDATE
    SET last_sent_at = EXCLUDED.last_sent_at
    WHERE private.notification_rate_limits.last_sent_at
      <= clock_timestamp() - make_interval(secs => p_cooldown_seconds)
  RETURNING true INTO claimed;

  RETURN coalesce(claimed, false);
END;
$$;

REVOKE ALL ON FUNCTION public.claim_notification_slot(text, integer)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_notification_slot(text, integer)
TO service_role;
