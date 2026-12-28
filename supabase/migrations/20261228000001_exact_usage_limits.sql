-- Make check_and_record_usage exact for concurrent calls and cap the total
-- AI credits used across all users in 24 hours.

CREATE INDEX IF NOT EXISTS api_usage_ai_created_idx
  ON public.api_usage (created_at)
  WHERE request_type IN ('nutrition', 'photo', 'correction');

CREATE OR REPLACE FUNCTION public.check_and_record_usage(
  p_user_id UUID,
  p_ip_hash TEXT,
  p_request_type TEXT,
  p_cost_credits INTEGER
) RETURNS TABLE (
  allowed BOOLEAN,
  reason TEXT,
  used_minute INTEGER,
  used_day INTEGER,
  limit_minute INTEGER,
  limit_day INTEGER,
  retry_after_seconds INTEGER,
  pending_row_id BIGINT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_limit_ai_total CONSTANT INTEGER := 1000;
  v_limit_minute INTEGER;
  v_limit_day INTEGER;
  v_used_minute INTEGER;
  v_used_day INTEGER;
  v_used_ai_total INTEGER;
  v_inserted_id BIGINT;
BEGIN
  IF p_user_id IS NOT NULL THEN
    v_limit_minute := 30;
    v_limit_day := 250;
  ELSE
    v_limit_minute := 5;
    v_limit_day := 30;
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(COALESCE(p_user_id::TEXT, p_ip_hash), 0)
  );

  SELECT COALESCE(SUM(cost_credits), 0) INTO v_used_minute
  FROM public.api_usage
  WHERE created_at > NOW() - INTERVAL '1 minute'
    AND ((p_user_id IS NOT NULL AND user_id = p_user_id)
      OR (p_user_id IS NULL AND ip_hash = p_ip_hash));

  SELECT COALESCE(SUM(cost_credits), 0) INTO v_used_day
  FROM public.api_usage
  WHERE created_at > NOW() - INTERVAL '24 hours'
    AND ((p_user_id IS NOT NULL AND user_id = p_user_id)
      OR (p_user_id IS NULL AND ip_hash = p_ip_hash));

  IF v_used_minute + p_cost_credits > v_limit_minute THEN
    RETURN QUERY SELECT
      false, 'minute_limit'::TEXT,
      v_used_minute, v_used_day, v_limit_minute, v_limit_day, 60, NULL::BIGINT;
    RETURN;
  END IF;

  IF v_used_day + p_cost_credits > v_limit_day THEN
    RETURN QUERY SELECT
      false, 'day_limit'::TEXT,
      v_used_minute, v_used_day, v_limit_minute, v_limit_day, 3600, NULL::BIGINT;
    RETURN;
  END IF;

  IF p_request_type IN ('nutrition', 'photo', 'correction') THEN
    SELECT COALESCE(SUM(cost_credits), 0) INTO v_used_ai_total
    FROM public.api_usage
    WHERE created_at > NOW() - INTERVAL '24 hours'
      AND request_type IN ('nutrition', 'photo', 'correction');

    -- Clients only know minute_limit and day_limit.
    IF v_used_ai_total + p_cost_credits > v_limit_ai_total THEN
      RETURN QUERY SELECT
        false, 'day_limit'::TEXT,
        v_used_minute, v_used_day, v_limit_minute, v_limit_day, 3600, NULL::BIGINT;
      RETURN;
    END IF;
  END IF;

  INSERT INTO public.api_usage (user_id, ip_hash, request_type, cost_credits, status)
  VALUES (p_user_id, p_ip_hash, p_request_type, p_cost_credits, 'pending')
  RETURNING id INTO v_inserted_id;

  RETURN QUERY SELECT
    true, NULL::TEXT,
    v_used_minute + p_cost_credits, v_used_day + p_cost_credits,
    v_limit_minute, v_limit_day, 0, v_inserted_id;
END;
$$;

REVOKE ALL ON FUNCTION public.check_and_record_usage(UUID, TEXT, TEXT, INTEGER)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_and_record_usage(UUID, TEXT, TEXT, INTEGER)
  TO service_role;
