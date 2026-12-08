-- Recover unclaimed stamp milestones from historical consecutive-day runs.
CREATE OR REPLACE FUNCTION public.claim_daily_stamp()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  stamp_day date := (now() AT TIME ZONE 'Asia/Tokyo')::date;
  added integer := 0;
  total integer := 0;
  current_streak integer := 0;
  coupon_added integer := 0;
  inserted_coupon integer := 0;
  cid uuid;
  reward_unavailable boolean := false;
  pending_milestones integer[] := ARRAY[]::integer[];
  milestone integer;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'ログインが必要です'; END IF;

  INSERT INTO public.daily_stamps(user_id, stamp_date)
  VALUES (uid, stamp_day)
  ON CONFLICT (user_id, stamp_date) DO NOTHING;
  GET DIAGNOSTICS added = ROW_COUNT;

  SELECT count(*)::integer INTO total
  FROM public.daily_stamps WHERE user_id = uid;

  SELECT count(*)::integer INTO current_streak
  FROM (
    SELECT stamp_date,
           row_number() OVER (ORDER BY stamp_date DESC) AS day_number
    FROM public.daily_stamps WHERE user_id = uid
  ) consecutive
  WHERE stamp_date = stamp_day - (day_number::integer - 1);

  IF added = 1 THEN
    WITH numbered AS (
      SELECT stamp_date,
             stamp_date - (row_number() OVER (ORDER BY stamp_date))::integer AS streak_group
      FROM public.daily_stamps WHERE user_id = uid
    ),
    runs AS (
      SELECT min(stamp_date) AS start_date, count(*)::integer AS run_length
      FROM numbered GROUP BY streak_group
    ),
    milestones AS (
      SELECT (
        SELECT count(*)::integer
        FROM public.daily_stamps d
        WHERE d.user_id = uid
          AND d.stamp_date <= r.start_date + (g.milestone_days - 1)
      ) AS total_stamps
      FROM runs r
      CROSS JOIN LATERAL generate_series(10, r.run_length, 10) AS g(milestone_days)
    )
    SELECT coalesce(array_agg(DISTINCT m.total_stamps ORDER BY m.total_stamps), ARRAY[]::integer[])
      INTO pending_milestones
    FROM milestones m
    WHERE NOT EXISTS (
      SELECT 1 FROM public.user_coupons uc
      WHERE uc.user_id = uid AND uc.stamp_milestone = m.total_stamps
    );

    IF cardinality(pending_milestones) > 0 THEN
      SELECT id INTO cid FROM public.coupons
      WHERE code = 'ADSTORE10' AND is_active = true LIMIT 1;

      IF cid IS NULL THEN
        reward_unavailable := true;
      ELSE
        FOREACH milestone IN ARRAY pending_milestones LOOP
          INSERT INTO public.user_coupons(user_id, coupon_id, stamp_milestone)
          VALUES (uid, cid, milestone)
          ON CONFLICT (user_id, stamp_milestone) DO NOTHING;
          GET DIAGNOSTICS inserted_coupon = ROW_COUNT;
          coupon_added := coupon_added + inserted_coupon;
        END LOOP;
      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'stamped', added = 1,
    'total_stamps', total,
    'current_streak', current_streak,
    'coupon_earned', coupon_added > 0,
    'coupons_earned', coupon_added,
    'reward_unavailable', reward_unavailable,
    'stamp_date', stamp_day
  );
END;
$$;
