export interface SiteCache {
  get(key: string): Promise<{ value: string; fetchedAt: number } | null>;
  set(key: string, value: string): Promise<void>;
}

// The real client type is too deep for TypeScript to compare with a narrower one.
// deno-lint-ignore no-explicit-any
type CacheClient = { from(table: string): any };

const TABLE = "lookup_site_cache";

export function siteCache(client: CacheClient): SiteCache {
  return {
    async get(key) {
      try {
        const { data, error } = await client
          .from(TABLE)
          .select("value, fetched_at")
          .eq("key", key)
          .maybeSingle();
        if (error) throw error;
        return data && { value: data.value, fetchedAt: Date.parse(data.fetched_at) };
      } catch {
        console.warn("siteCache: read failed");
        return null;
      }
    },
    async set(key, value) {
      try {
        const { error } = await client
          .from(TABLE)
          .upsert({ key, value, fetched_at: new Date().toISOString() });
        if (error) throw error;
      } catch {
        console.warn("siteCache: write failed");
      }
    },
  };
}
