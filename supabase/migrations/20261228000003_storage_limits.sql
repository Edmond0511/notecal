-- A custom meal can hold many foods with about 10 KB of serving data each, hence the 512 KB for items.
-- weight_entries.health_sample_id is skipped where its own migration has not run yet.
DO $$
DECLARE
  v_table text;
  v_column text;
  v_name text;
  v_size text;
  v_limit integer;
BEGIN
  FOR v_table, v_column, v_size, v_limit IN
    SELECT l.tab, l.col, CASE WHEN a.atttypid = 'jsonb'::regtype THEN 'octet_length' ELSE 'char_length' END, l.max_size
    FROM (VALUES
      ('food_entries', 'id', 200),
      ('food_entries', 'date', 40),
      ('food_entries', 'raw_text', 20000),
      ('food_entries', 'meal_name', 1000),
      ('food_entries', 'inline_kcal', 100),
      ('food_entries', 'items', 524288),
      ('documents', 'date', 40),
      ('documents', 'content', 200000),
      ('saved_entries', 'id', 200),
      ('saved_entries', 'raw_text', 20000),
      ('saved_entries', 'total_kcal', 100),
      ('saved_entries', 'items', 524288),
      ('custom_meals', 'id', 200),
      ('custom_meals', 'name', 1000),
      ('custom_meals', 'total_macros', 4096),
      ('custom_meals', 'items', 524288),
      ('weight_entries', 'id', 200),
      ('weight_entries', 'date', 40),
      ('weight_entries', 'weight_kg', 100),
      ('weight_entries', 'note', 5000),
      ('weight_entries', 'photo_uri', 2000),
      ('weight_entries', 'photo_uris', 32768),
      ('weight_entries', 'health_sample_id', 200),
      ('user_goals', 'height_cm', 100),
      ('user_goals', 'weight_kg', 100),
      ('user_goals', 'body_fat_percentage', 100),
      ('user_goals', 'target_weight_kg', 100),
      ('user_goals', 'manual_targets', 4096),
      ('profiles', 'email', 320),
      ('profiles', 'subscription_tier', 50),
      ('profiles', 'preferred_units', 50),
      ('favorite_foods', 'food_label', 500),
      ('favorite_foods', 'standard_portion_unit', 50),
      ('nutrition_feedback', 'food_query', 5000),
      ('nutrition_feedback', 'nutrition_data', 131072),
      ('nutrition_feedback', 'accuracy_feedback', 5000)
    ) AS l(tab, col, max_size)
    JOIN pg_attribute a ON a.attrelid = ('public.' || l.tab)::regclass AND a.attname = l.col AND NOT a.attisdropped
  LOOP
    v_name := v_table || '_' || v_column || '_size_check';
    EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT IF EXISTS %I', v_table, v_name);
    EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I CHECK (%s(%I::text) <= %s)', v_table, v_name, v_size, v_column, v_limit);
  END LOOP;
END;
$$;

CREATE TABLE IF NOT EXISTS public.user_storage (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  bytes bigint NOT NULL
);

ALTER TABLE public.user_storage ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_storage FROM PUBLIC, anon, authenticated;

-- Skips timestamps so a soft delete never grows a row, and nulls so a new nullable column
-- does not change the size of older rows.
CREATE OR REPLACE FUNCTION public.stored_row_bytes(p_row jsonb)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path TO ''
AS $$
  SELECT coalesce(sum(octet_length(key) + pg_column_size(value)), 0)::bigint
  FROM jsonb_each(p_row - ARRAY['created_at', 'updated_at', 'deleted_at', 'last_modified', 'last_used_at'])
  WHERE value <> 'null'::jsonb;
$$;

REVOKE ALL ON FUNCTION public.stored_row_bytes(jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.track_user_storage()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_limit constant bigint := 25 * 1024 * 1024;
  v_user_id uuid := coalesce(to_jsonb(NEW), to_jsonb(OLD)) ->> TG_ARGV[0];
  v_delta bigint := public.stored_row_bytes(to_jsonb(NEW)) - public.stored_row_bytes(to_jsonb(OLD));
  v_total bigint;
BEGIN
  IF v_user_id IS NULL OR v_delta = 0 THEN
    RETURN NULL;
  END IF;

  IF v_delta < 0 THEN
    -- While an account is being deleted its counter is left to the cascade.
    UPDATE public.user_storage SET bytes = bytes + v_delta
      WHERE user_id = v_user_id AND EXISTS (SELECT 1 FROM auth.users WHERE id = v_user_id);
    RETURN NULL;
  END IF;

  INSERT INTO public.user_storage AS s (user_id, bytes) VALUES (v_user_id, v_delta)
    ON CONFLICT (user_id) DO UPDATE SET bytes = s.bytes + excluded.bytes
    RETURNING bytes INTO v_total;

  IF v_total > v_limit THEN
    RAISE EXCEPTION 'storage_limit_reached' USING ERRCODE = 'NC001';
  END IF;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.track_user_storage() FROM PUBLIC, anon, authenticated;

-- One block, so no write can land between creating the triggers and counting the existing rows.
DO $$
DECLARE
  v_table text;
  v_owner text;
BEGIN
  DELETE FROM public.user_storage;

  FOR v_table, v_owner IN
    VALUES
      ('food_entries', 'user_id'),
      ('documents', 'user_id'),
      ('saved_entries', 'user_id'),
      ('custom_meals', 'user_id'),
      ('weight_entries', 'user_id'),
      ('user_goals', 'user_id'),
      ('favorite_foods', 'user_id'),
      ('nutrition_feedback', 'user_id'),
      ('profiles', 'id')
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS track_user_storage_trigger ON public.%I', v_table);
    EXECUTE format(
      'CREATE TRIGGER track_user_storage_trigger AFTER INSERT OR UPDATE OR DELETE ON public.%I
         FOR EACH ROW EXECUTE FUNCTION public.track_user_storage(%L)', v_table, v_owner);
    EXECUTE format(
      'INSERT INTO public.user_storage AS s (user_id, bytes)
         SELECT t.%1$I, sum(public.stored_row_bytes(to_jsonb(t))) FROM public.%2$I t WHERE t.%1$I IS NOT NULL GROUP BY 1
         ON CONFLICT (user_id) DO UPDATE SET bytes = s.bytes + excluded.bytes', v_owner, v_table);
  END LOOP;
END;
$$;
