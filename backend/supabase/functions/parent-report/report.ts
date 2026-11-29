// The pure parts of the parent-report function, shared with its test (backend/test/parent_report.test.ts): the
// facts the app may send, the instructions for the model, and a last word check on its answer.

export const MODES = ["moles", "fishing", "meteors", "circles"];
const BANDS = ["morning", "day", "evening"];

export type ModeFact = { mode: string; plays: number; focus: number; focusBefore: number | null };
export type Facts = {
  language: "ru" | "kk" | "en";
  days: number;
  plays: number;
  planNextDay: number;
  planDaysPlayed: number;
  modes: ModeFact[];
  checks: number[];
  molesReactionSec: number[];
  bestTime: string | null;
  timeReady: boolean;
  timeDaysLeft: number;
};

function int(v: unknown, lo: number, hi: number): number | null {
  return typeof v === "number" && Number.isInteger(v) && v >= lo && v <= hi ? v : null;
}

/** The app's facts (GazeCore ReportFacts) rebuilt from the known keys only: whole numbers in range and fixed words,
 *  never free text, so nothing in them can speak to the model. Null when anything is off. */
export function cleanFacts(raw: unknown): Facts | null {
  if (typeof raw !== "object" || raw === null) return null;
  const r = raw as Record<string, unknown>;
  const language = r.language;
  if (language !== "ru" && language !== "kk" && language !== "en") return null;
  const days = int(r.days, 0, 7);
  const plays = int(r.plays, 0, 1000);
  const planNextDay = int(r.planNextDay, 1, 31);
  const planDaysPlayed = int(r.planDaysPlayed, 0, 30);
  const timeDaysLeft = int(r.timeDaysLeft ?? 0, 0, 14);
  if (days === null || plays === null || planNextDay === null || planDaysPlayed === null || timeDaysLeft === null) {
    return null;
  }
  if (!Array.isArray(r.modes) || r.modes.length > MODES.length) return null;
  const modes: ModeFact[] = [];
  for (const m of r.modes) {
    if (typeof m !== "object" || m === null) return null;
    const x = m as Record<string, unknown>;
    const p = int(x.plays, 1, 1000);
    const f = int(x.focus, 0, 100);
    const hasBefore = x.focusBefore !== undefined && x.focusBefore !== null;
    const before = hasBefore ? int(x.focusBefore, 0, 100) : null;
    if (typeof x.mode !== "string" || !MODES.includes(x.mode) || p === null || f === null) return null;
    if (hasBefore && before === null) return null;
    modes.push({ mode: x.mode, plays: p, focus: f, focusBefore: before });
  }
  const checks = Array.isArray(r.checks) ? r.checks : r.checks === undefined ? [] : null;
  if (checks === null || checks.length > 5 || checks.some((c) => int(c, 0, 100) === null)) return null;
  const reaction = Array.isArray(r.molesReactionSec) ? r.molesReactionSec : r.molesReactionSec === undefined ? [] : null;
  if (reaction === null || (reaction.length !== 0 && reaction.length !== 2)) return null;
  if (reaction.some((v) => typeof v !== "number" || !Number.isFinite(v) || v < 0 || v > 5)) return null;
  const bestTime = r.bestTime === undefined || r.bestTime === null ? null : r.bestTime;
  if (bestTime !== null && (typeof bestTime !== "string" || !BANDS.includes(bestTime))) return null;
  if (r.timeReady !== undefined && typeof r.timeReady !== "boolean") return null;
  return {
    language, days, plays, planNextDay, planDaysPlayed, modes,
    checks: checks as number[],
    molesReactionSec: (reaction as number[]).map((v) => Math.round(v * 100) / 100),
    bestTime: bestTime as string | null,
    timeReady: r.timeReady === true,
    timeDaysLeft,
  };
}

/** The app's own names, so the note says what the player sees. */
export const NAMES: Record<string, Record<string, string>> = {
  ru: { moles: "Кроты", fishing: "Рыбалка", meteors: "Метеориты", circles: "Wink Beat",
        morning: "утром", day: "днём", evening: "вечером", language: "Russian" },
  kk: { moles: "Көртышқандар", fishing: "Балық аулау", meteors: "Метеориттер", circles: "Wink Beat",
        morning: "таңертең", day: "күндіз", evening: "кешке", language: "Kazakh" },
  en: { moles: "Moles", fishing: "Fishing", meteors: "Meteors", circles: "Wink Beat",
        morning: "in the morning", day: "in the afternoon", evening: "in the evening", language: "English" },
};

export const SYSTEM = `You write a short weekly note for a parent about their child's play in SPANTHER, a phone game played with the eyes: the player looks at targets (moles, fish, meteors, rhythm notes) to catch them.

The facts come as JSON:
- "days" and "plays": days with play and games played in the last 7 days.
- "modes": each mode played this week, with "plays", "focus" (a game score from 0 to 100: the share of targets caught at the game's standard pace) and "focusBefore" (the same for the 7 days before, if there was play).
- "checks": the weekly control checks, the same short game every week, first to last, as focus 0 to 100.
- "molesReactionSec": the reaction to the moles in the first and the latest check, in seconds.
- "bestTime": the time of day with higher focus, if known; "timeReady" false and "timeDaysLeft": days of play still needed to tell.
- "planNextDay": the next day of the 30-day plan (31 means the plan is complete).

Write in the language you are asked for. Address the parent politely (in Russian «вы», in Kazakh «сіз»). You do not know the child's name: say «ребёнок» in Russian, «бала» in Kazakh, "your child" in English.

Rules:
- 3 to 5 short sentences, under 90 words, one paragraph of plain text. No title, list, emoji, markdown or link.
- Use only the facts. Every number you write must appear in the facts; do not work out percentages, averages or new numbers.
- Speak only of the game: the plays, focus in the game, the weekly check, the time of day and the plan.
- Never mention health, medicine, a diagnosis, ADHD, disorders, symptoms, therapy, treatment, doctors, the brain, development, intelligence, norms, or other children. Do not use the Russian word «здорово». Do not promise results and do not say the game changes anything outside the game.
- If focus went down, say it calmly, without blame, and name a game reason: playing tired, in a hurry or in poor light.
- End with one practical tip from this list: play at the time of day with higher focus; play in good light; hold the phone straight in front of the face; a short game almost every day; a short break between games.

The tone, with X and N standing for numbers from the facts:
Russian: «За неделю ребёнок играл N дней. Лучше всего шёл режим «Кроты»: фокус в игре X из 100. Совет: играйте при хорошем свете.»
Kazakh: «Осы аптада бала N күн ойнады. «Көртышқандар» режимі жақсы өтті: ойындағы фокус 100-ден X. Кеңес: жарық жерде ойнаңыз.»
English: "Your child played on N days this week. Moles went best: focus in the game X out of 100. Tip: play in good light."`;

export function userMessage(f: Facts): string {
  const n = NAMES[f.language];
  return [
    `Facts: ${JSON.stringify(f)}`,
    `Mode names to use: ${MODES.map((m) => `${m} = «${n[m]}»`).join(", ")}.`,
    `Times of day: morning = ${n.morning}, day = ${n.day}, evening = ${n.evening}.`,
    `Write the note in ${n.language}.`,
  ].join("\n");
}

/** Word stems that never belong in the note: the app's ReportGuard has the same list and the full check. */
export const FORBIDDEN = [
  "сдвг", "гиперактив", "диагно", "лечени", "лечит", "лечеб", "вылеч", "исцел", "терап", "симптом", "синдром",
  "расстройств", "болезн", "заболев", "дефицит", "врач", "медиц", "лекарств", "аутиз", "невролог", "психиатр",
  "психолог", "клиник", "пациент", "здоров", "развити", "интеллект", "мозг", "норм", "отклонени", "отстава",
  "гарант", "сверстник", "других детей", "другими детьми", "другие дети",
  "зейін тапшылы", "тапшылы", "емде", "емдік", "ауру", "бұзылыс", "дәрігер", "денсаулы", "даму", "дамыт",
  "басқа балал", "құрдас",
  "adhd", "hyperactiv", "diagnos", "treat", "therap", "symptom", "disorder", "syndrome", "disease", "illness",
  "doctor", "clinic", "medic", "normal", "develop", "intelligen", "brain", "cure", "heal", "autis", "deficit",
  "neuro", "psychiatr", "psycholog", "patient", "guarantee", "other children", "other kids", "peers",
];

export function looksSafe(text: string): boolean {
  const t = text.toLowerCase();
  return text.length >= 60 && text.length <= 900 && !FORBIDDEN.some((w) => t.includes(w)) && !t.includes("http");
}
