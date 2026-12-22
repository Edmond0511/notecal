export interface GeminiConfig {
  apiKey: string;
  models: { primary: string; fallback: string };
  isRateLimited(): Promise<boolean>;
  setRateLimited(seconds: number): Promise<void>;
}

export interface Photo {
  base64: string;
  mimeType: string;
}

export async function askGemini(
  config: GeminiConfig,
  system: string,
  user: string,
  timeoutMs: number,
  photo?: Photo,
  fetchFn: typeof fetch = fetch,
): Promise<{ json: unknown; tokens: number }> {
  const { primary, fallback } = config.models;
  const image = photo ? [{ inline_data: { mime_type: photo.mimeType, data: photo.base64 } }] : [];
  const signal = AbortSignal.timeout(timeoutMs);
  const models = (await config.isRateLimited()) ? [fallback] : [primary, fallback];
  let tokens = 0;
  let problem = "";

  for (const model of models) {
    const response = await fetchFn(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: "POST",
        signal,
        headers: { "Content-Type": "application/json", "x-goog-api-key": config.apiKey },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: system }] },
          contents: [{ role: "user", parts: [...image, { text: user }] }],
          generationConfig: { responseMimeType: "application/json" },
        }),
      },
    );
    if (response.status === 429 || response.status === 503) {
      problem = `status ${response.status}`;
      if (model === primary) {
        await config.setRateLimited(parseInt(response.headers.get("retry-after") ?? "", 10) || 60);
      }
      continue;
    }
    if (!response.ok) throw new Error(`Gemini failed: status ${response.status}`);

    const data = await response.json();
    tokens += data.usageMetadata?.totalTokenCount ?? 0;
    const parts: { text?: string }[] = data.candidates?.[0]?.content?.parts ?? [];
    try {
      return { json: JSON.parse(parts.map((part) => part.text ?? "").join("")), tokens };
    } catch {
      problem = "broken JSON";
    }
  }
  throw new Error(`Gemini failed: ${problem}`);
}
