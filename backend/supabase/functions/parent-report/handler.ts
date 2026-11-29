// The request flow of the parent-report function, apart from Deno and the SDK so that it can be tested
// (backend/test/parent_report.test.ts). index.ts wires it to Deno.serve and the Anthropic client.
import { cleanFacts, looksSafe, SYSTEM, userMessage } from "./report.ts";

export type Deps = {
  env: (name: string) => string | undefined;
  fetch: (url: string, init: RequestInit) => Promise<Response>;
  messages: { create: (body: Record<string, unknown>) => Promise<any> };
  isRateLimit: (e: unknown) => boolean;
  isAPIError: (e: unknown) => boolean;
};

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

export function makeHandler(d: Deps): (req: Request) => Promise<Response> {
  return async (req) => {
    if (req.method !== "POST") return json({ error: "method" }, 405);
    let body: unknown;
    try {
      body = await req.json();
    } catch {
      return json({ error: "bad_json" }, 400);
    }
    const facts = cleanFacts((body as Record<string, unknown> | null)?.facts);
    if (!facts || facts.plays === 0) return json({ error: "bad_facts" }, 400);

    // One of the account's reports for the day, taken with the adult's own sign-in: the database knows who it is
    // and holds the account to REPORTS_PER_DAY (take_ai_report).
    const url = d.env("SUPABASE_URL");
    const key = req.headers.get("apikey") ?? d.env("SUPABASE_ANON_KEY");
    const auth = req.headers.get("Authorization");
    if (!url || !key || !auth) return json({ error: "not_signed_in" }, 401);
    const perDay = Number(d.env("REPORTS_PER_DAY") ?? "5");
    const quota = await d.fetch(`${url}/rest/v1/rpc/take_ai_report`, {
      method: "POST",
      headers: { apikey: key, Authorization: auth, "Content-Type": "application/json" },
      body: JSON.stringify({ per_day: Number.isFinite(perDay) ? perDay : 5 }),
    });
    if (!quota.ok) return json({ error: "not_signed_in" }, 401);
    if ((await quota.json()) !== true) return json({ error: "daily_limit" }, 429);

    try {
      const response = await d.messages.create({
        model: d.env("REPORT_MODEL") ?? "claude-opus-5-5",
        max_tokens: 2000,
        output_config: { effort: "low" },
        system: SYSTEM,
        messages: [{ role: "user", content: userMessage(facts) }],
      });
      // A refusal, or a note cut short, is no note: the app keeps its phrase-bank report.
      if (response.stop_reason !== "end_turn") return json({ error: response.stop_reason ?? "no_text" }, 502);
      let text = "";
      for (const block of response.content) {
        if (block.type === "text") text += block.text;
      }
      text = text.trim();
      if (!looksSafe(text)) return json({ error: "unsafe_text" }, 502);
      return json({ text }, 200);
    } catch (e) {
      if (d.isRateLimit(e)) return json({ error: "busy" }, 503);
      if (d.isAPIError(e)) return json({ error: "ai_error" }, 502);
      return json({ error: "failed" }, 500);
    }
  };
}
