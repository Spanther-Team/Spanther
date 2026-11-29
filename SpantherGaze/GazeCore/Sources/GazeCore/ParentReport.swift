import Foundation

// The parent's report in words (Aziz agreed 2026-11-29): a few sentences about the player's last week in the game,
// made from its numbers only. The app always has the phrase-bank version (`ReportPlan`, its words in strings.json).
// A signed-in adult may ask the AI to word the same facts (backend/supabase/functions/parent-report), and the app
// shows the AI's text only when `ReportGuard` passes it: short, in the asked language, without health, diagnosis or
// comparison words, and without numbers the facts do not have. The facts carry no name, birth year, date or device,
// so nothing in them says who the player is.

extension DayBand: Codable {}

public struct ReportFacts: Codable, Equatable, Sendable {
    public struct ModeFact: Codable, Equatable, Sendable {
        public var mode: PlanMode
        public var plays: Int
        /// The mean focus index (0...100) of the week's plays.
        public var focus: Int
        /// The same over the 7 days before; nil without play then.
        public var focusBefore: Int?

        public init(mode: PlanMode, plays: Int, focus: Int, focusBefore: Int? = nil) {
            self.mode = mode
            self.plays = plays
            self.focus = focus
            self.focusBefore = focusBefore
        }
    }

    /// ru, kk or en: the language the text is written in.
    public var language: String
    /// Days with play and plays over the last 7 days, today included.
    public var days: Int
    public var plays: Int
    /// The plan day the player plays next (1...30), and the plan days played so far.
    public var planNextDay: Int
    public var planDaysPlayed: Int
    /// The week's modes, the most played first.
    public var modes: [ModeFact]
    /// The weekly control checks' focus, first to last (the last five at most).
    public var checks: [Int]
    /// The first and the last check's reaction to the moles (s, two decimals), when both were measured.
    public var molesReactionSec: [Double]
    /// The time of day with the higher focus, once `FocusByTime` can tell and one leads.
    public var bestTime: DayBand?
    /// `FocusByTime` can tell; else the days of the two weeks still to play (0: the times of day still need days).
    public var timeReady: Bool
    public var timeDaysLeft: Int

    public init(language: String, days: Int, plays: Int, planNextDay: Int, planDaysPlayed: Int, modes: [ModeFact],
                checks: [Int] = [], molesReactionSec: [Double] = [], bestTime: DayBand? = nil, timeReady: Bool = false,
                timeDaysLeft: Int = 0) {
        self.language = language
        self.days = days
        self.plays = plays
        self.planNextDay = planNextDay
        self.planDaysPlayed = planDaysPlayed
        self.modes = modes
        self.checks = checks
        self.molesReactionSec = molesReactionSec
        self.bestTime = bestTime
        self.timeReady = timeReady
        self.timeDaysLeft = timeDaysLeft
    }

    /// The week up to `now` from the player's plays and plan.
    public static func make(plan: PlanState, language: String, now: Date, calendar: Calendar = .current) -> ReportFacts {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ d: Date) -> Int { calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: today).day ?? -1 }
        let week = plan.entries.filter { (0...6).contains(daysAgo($0.date)) }
        let before = plan.entries.filter { (7...13).contains(daysAgo($0.date)) }
        func mean(_ e: [FocusEntry]) -> Int? {
            e.isEmpty ? nil : Int((Double(e.reduce(0) { $0 + $1.focus }) / Double(e.count)).rounded())
        }
        var modes: [ModeFact] = []
        for m in PlanMode.allCases {
            let mine = week.filter { $0.mode == m }
            guard let f = mean(mine) else { continue }
            modes.append(ModeFact(mode: m, plays: mine.count, focus: f, focusBefore: mean(before.filter { $0.mode == m })))
        }
        // The most played first; a tie keeps the modes' own order.
        let order = PlanMode.allCases
        modes.sort { a, b in
            a.plays != b.plays ? a.plays > b.plays : order.firstIndex(of: a.mode)! < order.firstIndex(of: b.mode)!
        }
        let controls = DailyPlan.controls(plan)
        var reaction: [Double] = []
        if controls.count >= 2, let a = controls.first?.molesReactionSec, let b = controls.last?.molesReactionSec {
            reaction = [(a * 100).rounded() / 100, (b * 100).rounded() / 100]
        }
        let today2 = DailyPlan.today(plan, now: now, calendar: calendar)
        let time = FocusByTime(plan.entries, calendar: calendar)
        return ReportFacts(language: language, days: Set(week.map { calendar.startOfDay(for: $0.date) }).count,
                           plays: week.count, planNextDay: today2.doneToday ? today2.number + 1 : today2.number,
                           planDaysPlayed: plan.days.count, modes: modes, checks: Array(controls.map(\.focus).suffix(5)),
                           molesReactionSec: reaction, bestTime: time.ready ? time.best : nil, timeReady: time.ready,
                           timeDaysLeft: time.ready ? 0 : time.daysLeft)
    }
}

/// One sentence of the phrase-bank report; the app words each one in the player's language.
public enum ReportSentence: Equatable, Sendable {
    case noPlay
    case played(days: Int, plays: Int)
    case bestMode(PlanMode, focus: Int)
    case modeUp(PlanMode, from: Int, to: Int)
    case modeDown(PlanMode, from: Int, to: Int)
    case checks(first: Int, last: Int)
    case firstCheck(Int)
    case reaction(from: Double, to: Double)
    case bestTime(DayBand)
    case timeWait(days: Int)
    case timeSpread
    case planNext(day: Int)
    case planDone
    case tipMoreDays
    case tipLight
}

public enum ReportPlan {
    /// A mode's focus must move this much from the week before to be told.
    public static let trendPoints = 5
    /// Sentences before the tip.
    public static let most = 5

    /// The report's sentences, the most telling first and a tip last.
    public static func sentences(_ f: ReportFacts) -> [ReportSentence] {
        let plan: ReportSentence = f.planNextDay > DailyPlan.length ? .planDone : .planNext(day: f.planNextDay)
        guard f.plays > 0 else { return [.noPlay, plan, .tipMoreDays] }
        var s: [ReportSentence] = [.played(days: f.days, plays: f.plays)]
        // A mode played once is chance; it leads only if no mode was played twice.
        let steady = f.modes.filter { $0.plays >= 2 }
        if let best = (steady.isEmpty ? f.modes : steady).max(by: { $0.focus < $1.focus }) {
            s.append(.bestMode(best.mode, focus: best.focus))
        }
        // The mode whose focus moved most from the week before, when it moved enough.
        var moved: (mode: PlanMode, from: Int, to: Int)?
        for m in f.modes {
            guard let before = m.focusBefore else { continue }
            let step = abs(m.focus - before)
            if step >= trendPoints, step > abs((moved?.to ?? 0) - (moved?.from ?? 0)) { moved = (m.mode, before, m.focus) }
        }
        if let m = moved {
            s.append(m.to > m.from ? .modeUp(m.mode, from: m.from, to: m.to) : .modeDown(m.mode, from: m.from, to: m.to))
        }
        if f.checks.count >= 2, let a = f.checks.first, let b = f.checks.last {
            s.append(.checks(first: a, last: b))
        } else if let a = f.checks.first {
            s.append(.firstCheck(a))
        }
        if f.molesReactionSec.count == 2 { s.append(.reaction(from: f.molesReactionSec[0], to: f.molesReactionSec[1])) }
        if let b = f.bestTime {
            s.append(.bestTime(b))
        } else if !f.timeReady {
            s.append(f.timeDaysLeft > 0 ? .timeWait(days: f.timeDaysLeft) : .timeSpread)
        }
        s.append(plan)
        return Array(s.prefix(most)) + [f.days < 4 ? .tipMoreDays : .tipLight]
    }
}

/// Whether the AI's text may be shown instead of the phrase-bank one.
public enum ReportGuard {
    /// Word stems that never belong in a game report (lowercased; RU, KK, EN): health, diagnosis, treatment,
    /// development and comparisons with other children. A text with one is not shown.
    public static let forbidden: [String] = [
        // ru
        "сдвг", "гиперактив", "диагно", "лечени", "лечит", "лечеб", "вылеч", "исцел", "терап", "симптом", "синдром",
        "расстройств", "болезн", "заболев", "дефицит", "врач", "медиц", "лекарств", "аутиз", "невролог", "психиатр",
        "психолог", "клиник", "пациент", "здоров", "развити", "интеллект", "мозг", "норм", "отклонени", "отстава",
        "гарант", "сверстник", "других детей", "другими детьми", "другие дети",
        // kk
        "зейін тапшылы", "тапшылы", "емде", "емдік", "ауру", "бұзылыс", "дәрігер", "денсаулы", "даму", "дамыт",
        "басқа балал", "құрдас",
        // en
        "adhd", "hyperactiv", "diagnos", "treat", "therap", "symptom", "disorder", "syndrome", "disease", "illness",
        "doctor", "clinic", "medic", "normal", "develop", "intelligen", "brain", "cure", "heal", "autis", "deficit",
        "neuro", "psychiatr", "psycholog", "patient", "guarantee", "other children", "other kids", "peers",
    ]
    /// Words for small counts and the report's own scales ("из 100", "30 дней", "7 дней") may stand without a fact.
    static let plainNumbers: Set<String> = Set((0...10).map(String.init) + ["14", "30", "100"])

    public static func accept(_ text: String, facts: ReportFacts) -> Bool { problems(text, facts: facts).isEmpty }

    /// What is wrong with the text, empty when it may be shown.
    public static func problems(_ text: String, facts: ReportFacts) -> [String] {
        var out: [String] = []
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count < 60 { out.append("too short") }
        if t.count > 900 { out.append("too long") }
        let lower = t.lowercased()
        for w in forbidden where lower.contains(w) { out.append("word \(w)") }
        if lower.contains(" iq") || lower.hasPrefix("iq") { out.append("word iq") }
        for mark in ["http", "www.", "@", "#", "**", "\n\n\n"] where lower.contains(mark) { out.append("mark \(mark)") }
        let allowed = allowedNumbers(facts)
        for n in numbers(in: t) where !allowed.contains(n) { out.append("number \(n)") }
        let ends = t.filter { ".!?".contains($0) }.count
        if ends > 8 { out.append("too many sentences") }
        var cyrillic = 0, latin = 0
        for u in t.unicodeScalars where CharacterSet.letters.contains(u) {
            if (0x400...0x4FF).contains(u.value) { cyrillic += 1 } else if u.isASCII { latin += 1 }
        }
        let letters = max(1, cyrillic + latin)
        if facts.language == "en" {
            if Double(latin) / Double(letters) < 0.9 { out.append("not English") }
        } else if Double(cyrillic) / Double(letters) < 0.8 {
            out.append("not Cyrillic")
        }
        return out
    }

    /// The facts' own numbers as they may be written, and the gaps between the pairs the report compares.
    public static func allowedNumbers(_ f: ReportFacts) -> Set<String> {
        var ints = [f.days, f.plays, f.planNextDay, f.planDaysPlayed, f.timeDaysLeft] + f.checks
        for m in f.modes {
            ints += [m.plays, m.focus]
            if let b = m.focusBefore { ints += [b, abs(m.focus - b)] }
        }
        if let a = f.checks.first, let b = f.checks.last { ints.append(abs(b - a)) }
        var out = plainNumbers.union(ints.map(String.init))
        for r in f.molesReactionSec {
            out.insert(String(format: "%.2f", r))
            out.insert(String(format: "%.1f", r))
            out.insert(trimmed(r))
        }
        if f.molesReactionSec.count == 2 {
            let d = abs(f.molesReactionSec[1] - f.molesReactionSec[0])
            out.insert(String(format: "%.2f", d))
            out.insert(trimmed(d))
        }
        return out
    }

    /// The numbers written in a text: digits with at most one decimal point or comma inside, comma read as a point.
    public static func numbers(in text: String) -> [String] {
        var out: [String] = [], cur = ""
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            if c.isASCII, c.isNumber {
                cur.append(c)
            } else if (c == "." || c == ","), !cur.isEmpty, !cur.contains("."), i + 1 < chars.count,
                      chars[i + 1].isASCII, chars[i + 1].isNumber {
                cur.append(".")
            } else if !cur.isEmpty {
                out.append(cur)
                cur = ""
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    static func trimmed(_ v: Double) -> String {
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}
