-- When the server last changed a row, which is what a device needs to ask for changes since its last pull.
-- The older columns cannot answer that: clients set last_modified, last_used_at and the first updated_at.
CREATE OR REPLACE FUNCTION public.stamp_synced_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  -- The Expo app pushes back every row it pulls. Saving those copies would give them a new time and repeat the loop.
  IF TG_OP = 'UPDATE'
    AND to_jsonb(NEW) - 'updated_at' - 'synced_at' = to_jsonb(OLD) - 'updated_at' - 'synced_at' THEN
    RETURN NULL;
  END IF;
  NEW.synced_at := clock_timestamp();
  RETURN NEW;
END;
$$;

DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['food_entries', 'documents', 'saved_entries', 'custom_meals', 'weight_entries', 'user_goals'] LOOP
    EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS synced_at TIMESTAMPTZ NOT NULL DEFAULT now()', t);
    EXECUTE format('CREATE OR REPLACE TRIGGER stamp_synced_at BEFORE INSERT OR UPDATE ON public.%I '
      'FOR EACH ROW EXECUTE FUNCTION public.stamp_synced_at()', t);
  END LOOP;
END;
$$;

-- The other tables hold a few rows per user, so their user_id indexes are enough.
CREATE INDEX IF NOT EXISTS idx_food_entries_user_synced ON public.food_entries (user_id, synced_at);
CREATE INDEX IF NOT EXISTS idx_documents_user_synced ON public.documents (user_id, synced_at);

-- Same as before plus synced_at, so the new column never counts towards a user's storage limit.
CREATE OR REPLACE FUNCTION public.stored_row_bytes(p_row jsonb)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT coalesce(sum(octet_length(key) + pg_column_size(value)), 0)::bigint
  FROM jsonb_each(p_row - ARRAY['created_at', 'updated_at', 'deleted_at', 'last_modified', 'last_used_at', 'synced_at'])
  WHERE value <> 'null'::jsonb;
$$;
