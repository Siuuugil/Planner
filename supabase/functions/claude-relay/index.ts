// 비서 대화 중계: PC 앱이 꺼져 있을 때 폰·웹의 질문을 Claude API로 보낸다 (쓴 만큼 요금)
// - 주인 계정만 (verify_jwt + sub === OWNER_USER_ID). 이 앱은 공개라 다른 가입자가 요금을 쓰지 못하게 막는다
// - 비밀값 ANTHROPIC_API_KEY · OWNER_USER_ID 는 Supabase Edge Function Secrets 에만. 하나라도 없으면 꺼진 것으로 답한다
// - 질문·답은 저장하지도 로그에 남기지도 않는다
// 응답은 항상 200: { answer } · { error } · { off: true } (off = 앱이 PC를 계속 기다린다)
import Anthropic from "npm:@anthropic-ai/sdk@1.25.0";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const reply = (body: { answer: string } | { error: string } | { off: true }) =>
  new Response(JSON.stringify(body), { headers: { ...cors, "Content-Type": "application/json" } });

// 앱의 대화 속도(AiService.chatModels) → API 모델
const MODELS: Record<string, string> = {
  haiku: "claude-haiku-5-5",
  sonnet: "claude-sonnet-5-6",
  "": "claude-opus-5-6",
};
const MAX_PROMPT = 60_000; // 글자. 대화 프롬프트는 보통 몇 천 자

/** 서명은 verify_jwt가 이미 확인했다. 여기서는 누구인지만 본다. */
export function userId(req: Request): string | null {
  const part = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").split(".")[1];
  if (!part) return null;
  try {
    const p = JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/")));
    return p.role === "authenticated" && typeof p.sub === "string" ? p.sub : null;
  } catch {
    return null;
  }
}

export async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  const owner = Deno.env.get("OWNER_USER_ID")?.trim();
  if (req.method !== "POST" || !apiKey || !owner || userId(req) !== owner) return reply({ off: true });

  let input: { prompt?: unknown; model?: unknown };
  try {
    input = await req.json();
  } catch {
    return reply({ error: "요청을 읽지 못했어요" });
  }
  const { prompt } = input;
  const model = MODELS[String(input.model ?? "sonnet")];
  if (typeof prompt !== "string" || !prompt || prompt.length > MAX_PROMPT || !model) {
    return reply({ error: "요청이 잘못됐거나 너무 길어요" });
  }

  try {
    const client = new Anthropic({ apiKey: apiKey.trim(), timeout: 100_000, maxRetries: 1 });
    const res = await client.beta.messages.create({
      model,
      max_tokens: 8000,
      output_config: { effort: "low" },
      messages: [{ role: "user", content: prompt }],
      // 안전 분류기가 잘못 막으면 다른 모델이 이어서 답한다 (Haiku는 지원 안 함)
      ...(model === MODELS.haiku ? {} : { betas: ["server-side-fallback-2026-07-01"], fallbacks: "default" as const }),
    });
    if (res.stop_reason === "refusal") return reply({ error: "Claude가 답하지 않기로 한 질문이에요" });
    if (res.stop_reason === "max_tokens") return reply({ error: "답이 너무 길어서 끊겼어요" });
    return reply({ answer: res.content.map((b) => (b.type === "text" ? b.text : "")).join("") });
  } catch (e) {
    if (e instanceof Anthropic.APIError) {
      console.error("claude api", e.status, e.type);
      if (e instanceof Anthropic.AuthenticationError) return reply({ off: true });
      if (e instanceof Anthropic.RateLimitError) return reply({ error: "지금 요청이 몰렸어요. 잠시 뒤 다시 물어봐 주세요" });
      return reply({ error: `Claude API 오류 (${e.status ?? "연결 실패"}). 크레딧이 남았는지도 확인해 주세요` });
    }
    console.error("relay", e instanceof Error ? e.name : "unknown");
    return reply({ error: "서버에서 답을 만들지 못했어요" });
  }
}

Deno.serve(handle);
