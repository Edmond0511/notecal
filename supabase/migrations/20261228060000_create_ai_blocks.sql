-- Users listed here cannot use AI. Add a row to block someone, delete it to unblock.
CREATE TABLE public.ai_blocks (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.ai_blocks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.ai_blocks FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.ai_blocks TO service_role;
