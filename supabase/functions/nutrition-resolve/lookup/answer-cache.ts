import type { Item } from "./resolve.ts";

export interface Answer {
  items: Item[];
  totals: Item["macros"];
  mealName?: string;
}

export interface AnswerCache {
  get(text: string): Promise<Answer | null>;
  set(text: string, answer: Answer): Promise<void>;
}

// The real client type is too deep for TypeScript to compare with a narrower one.
// deno-lint-ignore no-explicit-any
type CacheClient = { from(table: string): any };

const TABLE = "lookup_answer_cache";
// Bump when the prompts or the model change.
const VERSION = "v1";
const MAX_TEXT = 80;
const LIFETIME_MS = 30 * 24 * 60 * 60 * 1000;
const STORED_SOURCES: Item["source"][] = ["brand", "USDA", "CoFID", "OFF"];

export function answerCache(client: CacheClient): AnswerCache {
  return {
    async get(text) {
      if (text.length > MAX_TEXT) return null;
      try {
        const { data, error } = await client
          .from(TABLE)
          .select("value, expires_at")
          .eq("key", await keyFor(text))
          .maybeSingle();
        if (error) throw error;
        return data && Date.parse(data.expires_at) > Date.now() ? data.value : null;
      } catch {
        console.warn("answerCache: read failed");
        return null;
      }
    },
    async set(text, answer) {
      try {
        if (text.length > MAX_TEXT || !isShareable(answer)) return;
        const now = Date.now();
        const written = await client.from(TABLE).upsert({
          key: await keyFor(text),
          value: answer,
          expires_at: new Date(now + LIFETIME_MS).toISOString(),
          created_at: new Date(now).toISOString(),
        });
        if (written.error) throw written.error;
        const deleted = await client.from(TABLE).delete().lte("expires_at", new Date(now).toISOString());
        if (deleted.error) throw deleted.error;
      } catch {
        console.warn("answerCache: write failed");
      }
    },
  };
}

async function keyFor(text: string): Promise<string> {
  // "1 T" is a tablespoon and "1 t" a teaspoon, so a mark keeps them apart.
  const marked = text.replace(/(\p{N}[\s-]*)T(?![\p{L}\p{N}-])/gu, "$1T|");
  const normalized = marked.trim().toLowerCase().replace(/\s+/g, " ");
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`${VERSION}|${normalized}`));
  return Array.from(new Uint8Array(hash), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

// An AI estimate may be a failed lookup, or private text that is not food. FatSecret's terms forbid storing its data,
// and as a second source or for filled gaps it appears only in the data source links.
function isShareable({ items }: Answer): boolean {
  return items.length > 0 && items.every(({ source, confidence, reasoning }) =>
    STORED_SOURCES.includes(source) && confidence > 0 && !reasoning.dataSource.includes("[FatSecret]("));
}
