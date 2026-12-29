// Ninkasi's providers, in the order to try them.
//
// The free tiers that make Ninkasi affordable (Groq's, Cloudflare Workers AI's) cap
// requests and — the one that bites first — tokens per minute. On a busy evening the
// first provider answers 429; rather than tell the guest "couldn't answer", the route
// asks the next one. Every provider is any OpenAI-compatible endpoint, configured only
// on the server (secrets never reach a client):
//
//   AI_API_KEY / AI_BASE_URL / AI_MODEL                      the first choice (as before)
//   AI_FALLBACK_1_API_KEY / _BASE_URL / _MODEL               tried next, then _2_, _3_
//
// Never a provider whose free tier keeps prompts for its own training (Gemini's unpaid
// tier does) for anything a guest wrote — docs/10 says which are safe.
import OpenAI from "openai";
import type { ChatCompletionChunk, ChatCompletionMessageParam } from "openai/resources/chat/completions";

export type AIProvider = { label: string; baseURL: string; apiKey: string; model: string };

type Env = Record<string, string | undefined>;

const DEFAULT_BASE_URL = "https://api.groq.com/openai/v1";
const DEFAULT_MODEL = "llama-3.3-70b-versatile";
const MAX_FALLBACKS = 3;

/** The providers to try, in order. Empty when none is configured (Ninkasi is off). */
export function aiProviders(env: Env = process.env): AIProvider[] {
  const out: AIProvider[] = [];
  const key = env.AI_API_KEY?.trim();
  if (key) out.push({ label: "primary", apiKey: key, baseURL: env.AI_BASE_URL?.trim() || DEFAULT_BASE_URL, model: env.AI_MODEL?.trim() || DEFAULT_MODEL });
  for (let i = 1; i <= MAX_FALLBACKS; i++) {
    const k = env[`AI_FALLBACK_${i}_API_KEY`]?.trim();
    const url = env[`AI_FALLBACK_${i}_BASE_URL`]?.trim();
    const model = env[`AI_FALLBACK_${i}_MODEL`]?.trim();
    // A fallback names all three: guessing a URL or a model for someone else's API
    // would only fail later, at the worst moment.
    if (k && url && model) out.push({ label: `fallback ${i}`, apiKey: k, baseURL: url, model });
  }
  return out;
}

/** Is it worth asking the next provider? A rate limit, a server error, a timeout, no
 *  connection, or a key this provider refused: yes — the next one has its own limits
 *  and key. A malformed request (400, 422): no — the next would refuse it too. */
export function shouldFallBack(err: unknown): boolean {
  const status = (err as { status?: unknown } | null)?.status;
  if (typeof status !== "number") return true;
  return status === 401 || status === 403 || status === 404 || status === 408 || status === 409 || status === 429 || status >= 500;
}

export type ChatRequest = { messages: ChatCompletionMessageParam[]; temperature?: number; max_tokens?: number };
type Create = (provider: AIProvider, req: ChatRequest, last: boolean) => Promise<AsyncIterable<ChatCompletionChunk>>;

const openAiCreate: Create = (p, req, last) =>
  new OpenAI({
    apiKey: p.apiKey,
    baseURL: p.baseURL,
    // With another provider waiting, don't sit through the SDK's back-off retries on a
    // 429 — move on. The last one gets a single retry.
    maxRetries: last ? 1 : 0,
    timeout: 20_000,
  }).chat.completions.create({ ...req, model: p.model, stream: true });

/** Start a streamed chat with the first provider that answers, and say which one did
 *  (for the model header and the training corpus's provenance). Throws the last error
 *  when none answered; the route turns that into an honest 502. */
export async function streamChat(
  req: ChatRequest,
  providers: AIProvider[] = aiProviders(),
  create: Create = openAiCreate,
): Promise<{ stream: AsyncIterable<ChatCompletionChunk>; provider: AIProvider }> {
  if (providers.length === 0) throw new Error("no AI provider configured");
  let lastErr: unknown;
  for (let i = 0; i < providers.length; i++) {
    const provider = providers[i];
    try {
      const stream = await create(provider, req, i === providers.length - 1);
      return { stream, provider };
    } catch (err) {
      lastErr = err;
      if (!shouldFallBack(err)) break;
    }
  }
  throw lastErr;
}
