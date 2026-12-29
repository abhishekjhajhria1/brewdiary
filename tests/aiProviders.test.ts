import { describe, expect, it } from "vitest";
import { aiProviders, shouldFallBack, streamChat, type AIProvider } from "@/lib/aiProviders";

const req = { messages: [{ role: "user" as const, content: "a calm drink for a rainy night?" }] };
const empty = (async function* () {})();

describe("aiProviders", () => {
  it("is empty without a key — Ninkasi is off, never a script", () => {
    expect(aiProviders({})).toEqual([]);
  });

  it("keeps the old single-provider setup working, with Groq as the default", () => {
    const [p] = aiProviders({ AI_API_KEY: "k" });
    expect(p).toMatchObject({ label: "primary", baseURL: "https://api.groq.com/openai/v1", model: "llama-3.3-70b-versatile" });
  });

  it("adds fallbacks in order, and only ones that name a key, a URL and a model", () => {
    const list = aiProviders({
      AI_API_KEY: "k",
      AI_FALLBACK_1_API_KEY: "k1",
      AI_FALLBACK_1_BASE_URL: "https://one.example/v1",
      AI_FALLBACK_1_MODEL: "m1",
      AI_FALLBACK_2_API_KEY: "k2", // no URL or model: skipped, not guessed
      AI_FALLBACK_3_API_KEY: "k3",
      AI_FALLBACK_3_BASE_URL: "https://three.example/v1",
      AI_FALLBACK_3_MODEL: "m3",
    });
    expect(list.map((p) => p.label)).toEqual(["primary", "fallback 1", "fallback 3"]);
  });

  it("can run on fallbacks alone", () => {
    expect(aiProviders({ AI_FALLBACK_1_API_KEY: "k1", AI_FALLBACK_1_BASE_URL: "https://one.example/v1", AI_FALLBACK_1_MODEL: "m1" })).toHaveLength(1);
  });
});

describe("shouldFallBack", () => {
  it("moves on for a rate limit, a server error, a refused key or no connection", () => {
    for (const status of [401, 403, 404, 408, 429, 500, 503]) expect(shouldFallBack({ status })).toBe(true);
    expect(shouldFallBack(new Error("ECONNRESET"))).toBe(true);
  });

  it("stops for a malformed request — the next provider would refuse it too", () => {
    expect(shouldFallBack({ status: 400 })).toBe(false);
    expect(shouldFallBack({ status: 422 })).toBe(false);
  });
});

describe("streamChat", () => {
  const providers: AIProvider[] = [
    { label: "primary", apiKey: "a", baseURL: "https://a/v1", model: "big" },
    { label: "fallback 1", apiKey: "b", baseURL: "https://b/v1", model: "small" },
  ];

  it("asks the next provider when the first is rate-limited, and says which answered", async () => {
    const asked: string[] = [];
    const { provider } = await streamChat(req, providers, async (p) => {
      asked.push(p.label);
      if (p.label === "primary") throw Object.assign(new Error("rate limited"), { status: 429 });
      return empty;
    });
    expect(asked).toEqual(["primary", "fallback 1"]);
    expect(provider.model).toBe("small");
  });

  it("only the last provider is allowed the SDK's retry", async () => {
    const lasts: boolean[] = [];
    await streamChat(req, providers, async (p, _r, last) => {
      lasts.push(last);
      if (p.label === "primary") throw Object.assign(new Error("down"), { status: 503 });
      return empty;
    });
    expect(lasts).toEqual([false, true]);
  });

  it("does not try the next one for a bad request, and throws so the route says 502", async () => {
    const asked: string[] = [];
    await expect(
      streamChat(req, providers, async (p) => {
        asked.push(p.label);
        throw Object.assign(new Error("bad"), { status: 400 });
      }),
    ).rejects.toThrow("bad");
    expect(asked).toEqual(["primary"]);
  });

  it("throws the last error when every provider is down", async () => {
    await expect(
      streamChat(req, providers, async (p) => {
        throw Object.assign(new Error(`${p.label} down`), { status: 503 });
      }),
    ).rejects.toThrow("fallback 1 down");
  });
});
