
CREATE OR REPLACE FUNCTION public.admin_decide_business_application(p_application_id uuid, p_decision text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  app_row public.business_applications%ROWTYPE;
BEGIN
  IF p_decision NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION '審査結果が不正です';
  END IF;

  UPDATE public.business_applications
     SET status = p_decision,
         reviewed_at = now()
   WHERE id = p_application_id
     AND status = 'pending'
   RETURNING * INTO app_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION '申請が見つからないか、すでに審査済みです';
  END IF;

  IF p_decision = 'approved' THEN
    -- Keep existing administrators as administrators; promote ordinary users only.
    UPDATE public.profiles
       SET role = CASE WHEN role = 'admin' THEN 'admin' ELSE 'business' END,
           updated_at = now()
     WHERE id = app_row.user_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION '企業アカウント権限を確認できませんでした';
    END IF;

    INSERT INTO public.company_profiles (id, company_name, website_url)
    VALUES (app_row.user_id, app_row.company_name, app_row.website_url)
    ON CONFLICT (id) DO UPDATE
      SET company_name = EXCLUDED.company_name,
          website_url = COALESCE(EXCLUDED.website_url, public.company_profiles.website_url),
          updated_at = now();
  END IF;

  RETURN jsonb_build_object(
    'id', app_row.id,
    'user_id', app_row.user_id,
    'company_name', app_row.company_name,
    'status', app_row.status
  );
END;
$function$;

-- This function is only called by the trusted Edge Function using service_role.
REVOKE EXECUTE ON FUNCTION public.admin_decide_business_application(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_decide_business_application(uuid, text) TO service_role;

-- The network-partner validator is a trigger function, not a client RPC.
-- Keep trigger execution while preventing direct client invocation.
REVOKE EXECUTE ON FUNCTION public.ensure_network_ad_partner_ready() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ensure_network_ad_partner_ready() TO service_role;
