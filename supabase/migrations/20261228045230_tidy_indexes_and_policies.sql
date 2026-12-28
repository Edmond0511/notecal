-- Each dropped index is covered by a unique constraint or a wider index on the same leading columns.
DROP INDEX IF EXISTS public.idx_food_search_cache_query;
DROP INDEX IF EXISTS public.idx_user_goals_user_id;
DROP INDEX IF EXISTS public.idx_user_goals_active;
DROP INDEX IF EXISTS public.idx_custom_meals_user;
DROP INDEX IF EXISTS public.idx_subscriptions_user;
DROP INDEX IF EXISTS public.idx_favorite_foods_user_id;
DROP INDEX IF EXISTS public.idx_api_usage_user_id_created_at;

-- The subselect makes Postgres evaluate auth.uid() once per query instead of once per row.
DO $$
DECLARE
  p RECORD;
BEGIN
  FOR p IN
    SELECT tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname = 'public'
      AND concat(qual, with_check) LIKE '%auth.uid()%'
      AND concat(qual, with_check) NOT ILIKE '%select auth.uid()%'
  LOOP
    EXECUTE format('ALTER POLICY %I ON public.%I', p.policyname, p.tablename)
      || coalesce(' USING (' || replace(p.qual, 'auth.uid()', '(select auth.uid())') || ')', '')
      || coalesce(' WITH CHECK (' || replace(p.with_check, 'auth.uid()', '(select auth.uid())') || ')', '');
  END LOOP;
END $$;
