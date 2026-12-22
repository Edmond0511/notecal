const MAX_REDIRECTS = 4;
const REDIRECT_STATUSES = [301, 302, 303, 307, 308];
const USER_AGENT = "NoteCal/1.0 (nutrition lookup)";

type ResolveFn = (host: string, signal: AbortSignal) => Promise<string[]>;
type ResolveDns = (
  host: string,
  type: "A" | "AAAA",
  options: { signal: AbortSignal },
) => Promise<string[]>;

export async function safeFetch(
  url: string,
  opts: { maxBytes: number; timeoutMs: number; accept?: string },
  fetchFn: typeof fetch = fetch,
  resolveFn: ResolveFn = resolveHost,
): Promise<{ url: string; contentType: string; body: Uint8Array } | null> {
  let host = "";
  const refuse = (reason: string) => {
    console.warn(`safeFetch ${host}: ${reason}`);
    return null;
  };

  try {
    const signal = AbortSignal.timeout(opts.timeoutMs);
    const headers: Record<string, string> = { "User-Agent": USER_AGENT };
    if (opts.accept) headers.Accept = opts.accept;

    let target = new URL(url);
    for (let redirects = 0; redirects <= MAX_REDIRECTS; redirects++) {
      host = target.hostname;
      if (!isAllowedUrl(target)) return refuse("url not allowed");

      const addresses = await resolveFn(host, signal);
      if (addresses.length === 0 || !addresses.every(isPublicAddress)) {
        return refuse("address not allowed");
      }

      const response = await fetchFn(target.href, {
        headers,
        redirect: "manual",
        credentials: "omit",
        signal,
      });

      const location = response.headers.get("location");
      if (REDIRECT_STATUSES.includes(response.status) && location) {
        await response.body?.cancel();
        target = new URL(location, target);
        continue;
      }
      if (!response.ok) {
        await response.body?.cancel();
        return refuse(`status ${response.status}`);
      }

      const body = await readBody(response, opts.maxBytes);
      if (!body) return refuse("body too large");
      return { url: target.href, contentType: response.headers.get("content-type") ?? "", body };
    }
    return refuse("too many redirects");
  } catch (error) {
    // Error messages can hold the full URL, which may contain the food text.
    return refuse(error instanceof Error ? error.name : "failed");
  }
}

function isAllowedUrl(url: URL): boolean {
  const isIpLiteral = url.hostname.startsWith("[") || /^\d+(\.\d+){3}$/.test(url.hostname);
  return url.protocol === "https:" && !url.port && !url.username && !url.password && !isIpLiteral;
}

async function readBody(response: Response, maxBytes: number): Promise<Uint8Array | null> {
  const chunks: Uint8Array[] = [];
  let size = 0;
  for await (const chunk of response.body ?? []) {
    size += chunk.length;
    if (size > maxBytes) return null;
    chunks.push(chunk);
  }

  const body = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    body.set(chunk, offset);
    offset += chunk.length;
  }
  return body;
}

async function resolveHost(host: string, signal: AbortSignal): Promise<string[]> {
  const { resolveDns } = (globalThis as unknown as { Deno: { resolveDns: ResolveDns } }).Deno;
  const lookup = (type: "A" | "AAAA") =>
    resolveDns(host, type, { signal }).catch((error: Error) => {
      if (error.name === "NotFound") return [];
      throw error;
    });
  return (await Promise.all([lookup("A"), lookup("AAAA")])).flat();
}

function isPublicAddress(address: string): boolean {
  return address.includes(":") ? isPublicIpv6(address) : isPublicIpv4(address);
}

function isPublicIpv4(address: string): boolean {
  const parts = address.split(".").map(Number);
  if (parts.length !== 4 || !parts.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)) {
    return false;
  }
  const [a, b, c] = parts;
  if (a === 0 || a === 10 || a === 127 || a >= 224) return false;
  if (a === 100) return b < 64 || b > 127;
  if (a === 169) return b !== 254;
  if (a === 172) return b < 16 || b > 31;
  if (a === 192) {
    return b !== 168 && !(b === 0 && (c === 0 || c === 2)) && !(b === 88 && c === 99);
  }
  if (a === 198) return b !== 18 && b !== 19 && !(b === 51 && c === 100);
  return !(a === 203 && b === 0 && c === 113);
}

// Only 2000::/3 is public, which also rules out IPv4-mapped, unique-local and link-local.
function isPublicIpv6(address: string): boolean {
  const [first, second] = address.split(":").map((group) => parseInt(group || "0", 16));
  if (!(first >= 0x2000 && first <= 0x3fff)) return false;
  if (first === 0x2001) return second >= 0x200 && second !== 0xdb8;
  if (first === 0x3fff) return second >= 0x1000;
  return first !== 0x2002;
}
