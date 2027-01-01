-- Answers to common typed entries, shared by everyone. No row names a user id.
CREATE TABLE public.lookup_answer_cache (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX lookup_answer_cache_expires_at_idx ON public.lookup_answer_cache (expires_at);

ALTER TABLE public.lookup_answer_cache ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.lookup_answer_cache FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.lookup_answer_cache TO service_role;
