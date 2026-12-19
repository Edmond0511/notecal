-- Lets synced weights keep their Apple Health origin. Nullable because existing rows have none.
ALTER TABLE weight_entries
  ADD COLUMN IF NOT EXISTS source TEXT CHECK (source IN ('manual', 'health')),
  ADD COLUMN IF NOT EXISTS health_sample_id TEXT;
