#!/usr/bin/env bash
# Checks the free entry functions in a throwaway Postgres. Needs Docker.
set -euo pipefail

migration="$(dirname "$0")/../migrations/20270102000000_free_entries.sql"
container="free-entries-test-$$"
trap 'docker rm -f "$container" >/dev/null 2>&1 || true' EXIT

sql() { docker exec -i "$container" psql -h 127.0.0.1 -U postgres -qAt -v ON_ERROR_STOP=1 "$@"; }

expect() {
  if [ "$2" != "$3" ]; then
    printf 'FAIL %s\nexpected: %s\ngot: %s\n' "$1" "$2" "$3"
    exit 1
  fi
  echo "ok   $1"
}

expect_denied() {
  local output
  if output=$(sql -c "SET ROLE $1; $2" 2>&1); then
    echo "FAIL $1 could run: $2"
    exit 1
  fi
  case "$output" in
    *"permission denied for"*) echo "ok   $1 denied: $2" ;;
    *) echo "FAIL $1, unexpected error: $output"; exit 1 ;;
  esac
}

user() { printf '00000000-0000-0000-0000-%012d' "$1"; }

# Sessions sleep until one shared moment, so the claims really overlap.
claim_together() {
  local at i
  at=$(sql -c "SELECT clock_timestamp() + interval '5 seconds'")
  for i in $(seq "$1" "$2"); do
    sql -c "SELECT pg_sleep_until('$at')" \
      -c "SELECT COALESCE(reason, 'allowed') FROM public.claim_free_entry('$(user "${3:-$i}")')" &
  done | grep . | sort | uniq -c | awk '{print $2 "=" $1}' | paste -sd ' ' -
}

docker run -d --name "$container" -e POSTGRES_HOST_AUTH_METHOD=trust postgres:17-alpine >/dev/null
for _ in $(seq 60); do
  docker exec "$container" pg_isready -q -h 127.0.0.1 && break
  sleep 0.5
done

# Supabase grants everything in public by default, so the migration has to revoke it.
sql <<'SQL'
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role BYPASSRLS;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
CREATE SCHEMA auth;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
CREATE TABLE auth.users (id UUID PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS UUID LANGUAGE sql STABLE
  AS $$ SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::UUID $$;
INSERT INTO auth.users SELECT ('00000000-0000-0000-0000-' || lpad(n::TEXT, 12, '0'))::UUID
FROM generate_series(1, 30) n;
SQL
sql < "$migration"

expect "25 claims at once" "allowed=10 limit_reached=15" "$(claim_together 1 25 1)"
expect "count and pool after them" "10|10" \
  "$(sql -c "SELECT e.used, d.used FROM public.free_entries e, public.free_entry_days d")"

refund="SELECT public.refund_free_entry('$(user 1)', (NOW() AT TIME ZONE 'UTC')::DATE)"
expect "refund gives back one" "9" "$(sql -c "SET ROLE service_role; $refund")"
expect "refund gives the pool one back" "9" "$(sql -c "SELECT used FROM public.free_entry_days")"
expect "refunds stop at 0" "0" "$(sql -c "SELECT min(r) FROM generate_series(1, 12), LATERAL (
  SELECT public.refund_free_entry('$(user 1)', (NOW() AT TIME ZONE 'UTC')::DATE + 0 * generate_series) r) x")"
expect "count and pool are 0" "0|0" \
  "$(sql -c "SELECT e.used, d.used FROM public.free_entries e, public.free_entry_days d")"

sql -c "UPDATE public.free_entry_settings SET pool_per_day = 5"
expect "20 users, pool of 5" "allowed=5 pool_empty=15" "$(claim_together 2 21)"
expect "refused users keep 0 used" "0=16 1=5" \
  "$(sql -c "SELECT used || '=' || count(*) FROM public.free_entries GROUP BY used ORDER BY used" | paste -sd ' ' -)"

sql -c "UPDATE public.free_entry_settings SET pool_per_day = 300, entries_per_user = 1"
claim="SELECT allowed, reason, used, entry_limit FROM public.claim_free_entry('$(user 30)')"
expect "a limit of 1 allows one" "t||1|1" "$(sql -c "SET ROLE service_role; $claim")"
expect "and refuses the next" "f|limit_reached|1|1" "$(sql -c "$claim")"
sql -c "UPDATE public.free_entry_settings SET entries_per_user = 2"
expect "a raised limit works at once" "t||2|2" "$(sql -c "$claim")"

for role in anon authenticated; do
  for table in free_entry_settings free_entries free_entry_days; do
    expect_denied "$role" "SELECT * FROM public.$table"
  done
  expect_denied "$role" "$claim"
  expect_denied "$role" "$refund"
done
expect_denied anon "SELECT * FROM public.free_entries_status()"

status() {
  sql -c "SET ROLE authenticated; SET request.jwt.claim.sub = '$(user "$1")'; SELECT * FROM public.free_entries_status()"
}
expect "status shows the user's own row" "2|2" "$(status 30)"
expect "status is 0 without a row" "0|2" "$(status 29)"
echo "All free entry checks passed"
