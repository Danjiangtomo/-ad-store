CREATE OR REPLACE FUNCTION public.claim_daily_stamp()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  stamp_day date := (now() AT TIME ZONE 'Asia/Tokyo')::date;
  added integer := 0;
  total integer := 0;
  current_streak integer := 0;
  coupon_added integer := 0;
  cid uuid;
  reward_milestone boolean := false;
  reward_unavailable boolean := false;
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

  SELECT count(*)::integer INTO current_streak
  FROM (
    SELECT stamp_date,
           row_number() OVER (ORDER BY stamp_date DESC) AS day_number
    FROM public.daily_stamps
    WHERE user_id = uid
  ) consecutive
  WHERE stamp_date = stamp_day - (day_number::integer - 1);

  reward_milestone := added = 1 AND current_streak > 0 AND current_streak % 10 = 0;

  IF reward_milestone THEN
    SELECT id INTO cid
    FROM public.coupons
    WHERE code = 'ADSTORE10' AND is_active = true
    LIMIT 1;

    IF cid IS NOT NULL THEN
      INSERT INTO public.user_coupons(user_id, coupon_id, stamp_milestone)
      VALUES (uid, cid, total)
      ON CONFLICT (user_id, stamp_milestone) DO NOTHING;
      GET DIAGNOSTICS coupon_added = ROW_COUNT;
    ELSE
      reward_unavailable := true;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'stamped', added = 1,
    'total_stamps', total,
    'current_streak', current_streak,
    'coupon_earned', coupon_added = 1,
    'reward_unavailable', reward_unavailable,
    'stamp_date', stamp_day
  );
END;
$function$;