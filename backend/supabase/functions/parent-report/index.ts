// Supabase Edge Function «parent-report»: the parent's report in words (the app: GazeCore ParentReport.swift and
// the «Отчёт» card on the plan screen). The app sends a player's last 7 days as numbers only: no name, birth year,
// dates or device. Claude words them as a few sentences; the app shows them only if its own check passes them.
//
// Secrets (Supabase: Edge Functions > Secrets): ANTHROPIC_API_KEY, set there by the project owner and never put in
// the repository or a chat. Optional: REPORT_MODEL (claude-opus-5-5 by default; claude-haiku-5-5 is cheaper) and
// REPORTS_PER_DAY (5 by default, at most 20). Needs the migration 20261129090000_parent_report.sql.
import Anthropic from "npm:@anthropic-ai/sdk";
import { makeHandler } from "./handler.ts";

const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
const client = apiKey ? new Anthropic({ apiKey }) : null;

Deno.serve(makeHandler({
  env: (name) => Deno.env.get(name),
  fetch: (url, init) => fetch(url, init),
  messages: client?.messages ?? { create: () => Promise.reject(new Error("ANTHROPIC_API_KEY is not set")) },
  isRateLimit: (e) => e instanceof Anthropic.RateLimitError,
  isAPIError: (e) => e instanceof Anthropic.APIError,
}));
