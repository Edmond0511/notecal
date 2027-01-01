-- A user without Pro gets a fixed number of AI entries, once. All free users
-- also share a daily pool (UTC), which caps what free use can cost.

CREATE TABLE public.free_entry_settings (
  id BOOLEAN PRIMARY KEY DEFAULT true CHECK (id),
  entries_per_user INTEGER NOT NULL DEFAULT 10 CHECK (entries_per_user >= 0),
  pool_per_day INTEGER NOT NULL DEFAULT 300 CHECK (pool_per_day >= 0)
);
INSERT INTO public.free_entry_settings DEFAULT VALUES;

CREATE TABLE public.free_entries (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  used INTEGER NOT NULL DEFAULT 0 CHECK (used >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE public.free_entry_days (
  day DATE PRIMARY KEY,
  used INTEGER NOT NULL DEFAULT 0 CHECK (used >= 0)
);

ALTER TABLE public.free_entry_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.free_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.free_entry_days ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.free_entry_settings, public.free_entries, public.free_entry_days
  FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.free_entry_settings, public.free_entries, public.free_entry_days
  TO service_role;

CREATE FUNCTION public.claim_free_entry(p_user_id UUID)
RETURNS TABLE (
  allowed BOOLEAN,
  reason TEXT,
  used INTEGER,
  entry_limit INTEGER,
  claim_day DATE
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_day CONSTANT DATE := (NOW() AT TIME ZONE 'UTC')::DATE;
  v_limit INTEGER;
  v_pool INTEGER;
  v_used INTEGER;
BEGIN
  SELECT s.entries_per_user, s.pool_per_day INTO STRICT v_limit, v_pool
  FROM public.free_entry_settings s;

  -- Claim and refund both lock the user row before the day row, so they cannot deadlock.
  INSERT INTO public.free_entries (user_id) VALUES (p_user_id) ON CONFLICT DO NOTHING;
  SELECT e.used INTO STRICT v_used
  FROM public.free_entries e WHERE e.user_id = p_user_id FOR UPDATE;

  IF v_used >= v_limit THEN
    RETURN QUERY SELECT false, 'limit_reached'::TEXT, v_used, v_limit, v_day;
    RETURN;
  END IF;

  INSERT INTO public.free_entry_days (day) VALUES (v_day) ON CONFLICT DO NOTHING;
  UPDATE public.free_entry_days d SET used = d.used + 1
  WHERE d.day = v_day AND d.used < v_pool;
  IF NOT FOUND THEN
    RETURN QUERY SELECT false, 'pool_empty'::TEXT, v_used, v_limit, v_day;
    RETURN;
  END IF;

  UPDATE public.free_entries e SET used = e.used + 1, updated_at = NOW()
  WHERE e.user_id = p_user_id;
  RETURN QUERY SELECT true, NULL::TEXT, v_used + 1, v_limit, v_day;
END;
$$;

CREATE FUNCTION public.refund_free_entry(p_user_id UUID, p_day DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_used INTEGER;
BEGIN
  UPDATE public.free_entries e SET used = e.used - 1, updated_at = NOW()
  WHERE e.user_id = p_user_id AND e.used > 0
  RETURNING e.used INTO v_used;
  IF NOT FOUND THEN
    RETURN 0;
  END IF;

  UPDATE public.free_entry_days d SET used = d.used - 1
  WHERE d.day = p_day AND d.used > 0;
  RETURN v_used;
END;
$$;

CREATE FUNCTION public.free_entries_status()
RETURNS TABLE (used INTEGER, entry_limit INTEGER)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
  SELECT
    COALESCE((SELECT e.used FROM public.free_entries e WHERE e.user_id = auth.uid()), 0),
    s.entries_per_user
  FROM public.free_entry_settings s;
$$;

REVOKE ALL ON FUNCTION public.claim_free_entry(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.refund_free_entry(UUID, DATE) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.free_entries_status() FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.claim_free_entry(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.refund_free_entry(UUID, DATE) TO service_role;
GRANT EXECUTE ON FUNCTION public.free_entries_status() TO authenticated;
