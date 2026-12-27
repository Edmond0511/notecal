const TEAM_ID = "L6M742B8MJ";
const CLIENT_ID = "com.edmond0511.notecal";
const APPLE = "https://appleid.apple.com";

export interface AppleKey {
  id: string;
  /** The contents of the .p8 file. */
  pem: string;
}

/** Disconnects the app from the user's Apple Account. Throws if Apple refuses. */
export async function revokeAppleAccess(
  code: string,
  key: AppleKey,
  fetchFn: typeof fetch = fetch,
): Promise<void> {
  const credentials = { client_id: CLIENT_ID, client_secret: await clientSecret(key) };
  const post = async (path: string, fields: Record<string, string>) => {
    const response = await fetchFn(`${APPLE}/auth/${path}`, {
      method: "POST",
      body: new URLSearchParams({ ...credentials, ...fields }),
      signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) throw new Error(`Apple ${path} failed: ${response.status} ${await response.text()}`);
    return response;
  };

  const token = await post("token", { grant_type: "authorization_code", code });
  const { refresh_token } = await token.json();
  if (!refresh_token) throw new Error("Apple token reply has no refresh token");
  await post("revoke", { token: refresh_token, token_type_hint: "refresh_token" });
}

async function clientSecret({ id, pem }: AppleKey): Promise<string> {
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----|\\n|\s/g, "")), (c) => c.charCodeAt(0));
  const algorithm = { name: "ECDSA", namedCurve: "P-256" };
  const key = await crypto.subtle.importKey("pkcs8", der, algorithm, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const claims = { iss: TEAM_ID, iat: now, exp: now + 300, aud: APPLE, sub: CLIENT_ID };
  const unsigned = [{ alg: "ES256", kid: id }, claims].map((part) => base64Url(encode(JSON.stringify(part)))).join(".");
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, encode(unsigned));
  return `${unsigned}.${base64Url(new Uint8Array(signature))}`;
}

const encode = (text: string) => new TextEncoder().encode(text);

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}
