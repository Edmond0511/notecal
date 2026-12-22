-- Site icons and pages found by nutrition lookups, keyed by host. Holds nothing about users.
-- Service role only: RLS with no policies gives clients no access.
CREATE TABLE IF NOT EXISTS public.lookup_site_cache (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.lookup_site_cache ENABLE ROW LEVEL SECURITY;
