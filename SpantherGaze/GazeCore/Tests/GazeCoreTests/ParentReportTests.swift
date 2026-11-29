import XCTest
@testable import GazeCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class ParentReportTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Almaty")!
        return c
    }()
    private lazy var now = cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 19))!
    private func day(_ ago: Int, hour: Int = 18) -> Date {
        cal.date(byAdding: .day, value: -ago, to: cal.date(bySettingHour: hour, minute: 0, second: 0, of: now)!)!
    }

    /// This week: moles 70 and 74 on two days, fishing 60 once; the week before: moles 62.
    private func plan() -> PlanState {
        PlanState(days: [PlanDayRecord(number: 1, date: day(9), blocks: []), PlanDayRecord(number: 2, date: day(2), blocks: [])],
                  entries: [FocusEntry(date: day(9), mode: .moles, focus: 62),
                            FocusEntry(date: day(2), mode: .moles, focus: 70),
                            FocusEntry(date: day(1), mode: .moles, focus: 74),
                            FocusEntry(date: day(1), mode: .fishing, focus: 60)])
    }

    func testTheWeeksFactsComeFromItsPlays() {
        let f = ReportFacts.make(plan: plan(), language: "ru", now: now, calendar: cal)
        XCTAssertEqual(f.days, 2)
        XCTAssertEqual(f.plays, 3)
        XCTAssertEqual(f.modes, [ReportFacts.ModeFact(mode: .moles, plays: 2, focus: 72, focusBefore: 62),
                                 ReportFacts.ModeFact(mode: .fishing, plays: 1, focus: 60)])
        XCTAssertEqual(f.planNextDay, 3)
        XCTAssertEqual(f.planDaysPlayed, 2)
        XCTAssertFalse(f.timeReady)
        XCTAssertEqual(f.timeDaysLeft, FocusByTime.weeks2 - 9, "nine days from the first play to the last")
    }

    func testTheFactsSayNothingOfWhoPlays() throws {
        let f = ReportFacts.make(plan: plan(), language: "kk", now: now, calendar: cal)
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(f), encoding: .utf8))
        for w in ["name", "birth", "date", "202", "email", "id\""] { XCTAssertFalse(json.contains(w), w) }
        XCTAssertEqual(try JSONDecoder().decode(ReportFacts.self, from: Data(json.utf8)), f)
    }

    func testThePhraseBankReportTellsTheBestModeItsRiseAndATip() {
        let s = ReportPlan.sentences(ReportFacts.make(plan: plan(), language: "ru", now: now, calendar: cal))
        XCTAssertEqual(s, [.played(days: 2, plays: 3), .bestMode(.moles, focus: 72), .modeUp(.moles, from: 62, to: 72),
                           .timeWait(days: 5), .planNext(day: 3), .tipMoreDays])
    }

    func testAWeekWithoutPlayAsksForAShortGame() {
        let f = ReportFacts(language: "en", days: 0, plays: 0, planNextDay: 31, planDaysPlayed: 30, modes: [])
        XCTAssertEqual(ReportPlan.sentences(f), [.noPlay, .planDone, .tipMoreDays])
    }

    func testChecksAndTheTimeOfDayAreTold() {
        let f = ReportFacts(language: "ru", days: 5, plays: 9, planNextDay: 20, planDaysPlayed: 19,
                            modes: [.init(mode: .meteors, plays: 5, focus: 80), .init(mode: .circles, plays: 1, focus: 90)],
                            checks: [61, 66, 70], molesReactionSec: [0.82, 0.74], bestTime: .morning, timeReady: true)
        XCTAssertEqual(ReportPlan.sentences(f), [.played(days: 5, plays: 9), .bestMode(.meteors, focus: 80),
                                                 .checks(first: 61, last: 70), .reaction(from: 0.82, to: 0.74),
                                                 .bestTime(.morning), .tipLight])
    }

    // MARK: The guard

    private let facts = ReportFacts(language: "ru", days: 5, plays: 9, planNextDay: 20, planDaysPlayed: 19,
                                    modes: [.init(mode: .moles, plays: 5, focus: 78, focusBefore: 70)],
                                    checks: [61, 70], molesReactionSec: [0.82, 0.74])

    func testAPlainReportPasses() {
        let ru = "На этой неделе ребёнок играл 5 дней. Лучше всего шли «Кроты»: фокус в игре 78 из 100, на прошлой неделе было 70. Недельный замер вырос с 61 до 70, реакция на кротов 0,74 с. Совет: играйте при хорошем свете."
        XCTAssertEqual(ReportGuard.problems(ru, facts: facts), [])
        var en = facts
        en.language = "en"
        let text = "Your child played on 5 days this week. Moles went best: focus in the game 78 out of 100, up 8 points from 70. Tip: play in good light."
        XCTAssertEqual(ReportGuard.problems(text, facts: en), [])
        var kk = facts
        kk.language = "kk"
        let k = "Осы аптада бала 5 күн ойнады. «Кроты» режимі жақсы өтті: ойындағы фокус 100-ден 78. Кеңес: жарық жерде ойнаңыз."
        XCTAssertEqual(ReportGuard.problems(k, facts: kk), [])
    }

    func testHealthWordsInventedNumbersAndTheWrongLanguageDoNot() {
        let base = "На этой неделе ребёнок играл 5 дней, фокус в игре 78 из 100, это хороший результат для игры."
        XCTAssertTrue(ReportGuard.accept(base, facts: facts))
        XCTAssertFalse(ReportGuard.accept(base + " Это помогает при СДВГ.", facts: facts))
        XCTAssertFalse(ReportGuard.accept(base + " Внимание в норме.", facts: facts))
        XCTAssertFalse(ReportGuard.accept(base + " Лучше, чем у сверстников.", facts: facts))
        XCTAssertFalse(ReportGuard.accept(base + " Это 85% детей.", facts: facts))
        XCTAssertFalse(ReportGuard.accept(base + " Подробнее: https://x.kz", facts: facts))
        XCTAssertFalse(ReportGuard.accept(String(repeating: base, count: 12), facts: facts))
        XCTAssertFalse(ReportGuard.accept("Your child played on 5 days and focus in the game was 78 out of 100 this week.",
                                          facts: facts))
        var en = facts
        en.language = "en"
        XCTAssertFalse(ReportGuard.accept("Your child played on 5 days. This helps brain development a lot this week.",
                                          facts: en))
        XCTAssertFalse(ReportGuard.accept("Коротко.", facts: facts))
    }

    func testNumbersAreReadAsWritten() {
        XCTAssertEqual(ReportGuard.numbers(in: "было 0,82 с, стало 0.74 с. Итог 78%, день 20."), ["0.82", "0.74", "78", "20"])
        XCTAssertEqual(ReportGuard.numbers(in: "1.5. Потом 7,"), ["1.5", "7"])
        XCTAssertTrue(ReportGuard.allowedNumbers(facts).isSuperset(of: ["0.82", "0.8", "0.74", "0.08", "8", "9", "100"]))
    }

    /// Every vetted phrase of the app's report, in all three languages, passes the guard's word list.
    func testThePhraseBankHasNoForbiddenWord() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SpantherGaze")
        let source = app.appendingPathComponent("Screens/ParentReportText.swift")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: source.path), "the app's sources are not here")
        let code = try String(contentsOf: source, encoding: .utf8)
        let table = try JSONSerialization.jsonObject(with: Data(contentsOf: app.appendingPathComponent("Resources/strings.json")))
            as? [String: [String: String]] ?? [:]
        let keys = code.components(separatedBy: "L(\"").dropFirst().compactMap { $0.components(separatedBy: "\"").first }
        XCTAssertGreaterThan(keys.count, 12)
        for k in keys {
            let texts = [k, table[k]?["en"], table[k]?["kk"]].compactMap { $0 }
            XCTAssertEqual(texts.count, 3, k)
            for t in texts {
                let lower = t.lowercased()
                for w in ReportGuard.forbidden { XCTAssertFalse(lower.contains(w), "\(w) in \(t)") }
            }
        }
    }

    // MARK: The server

    func testTheReportGoesToTheEdgeFunctionWithTheSignIn() async throws {
        let server = Recorder(answer: BackendResponse(status: 200, body: Data(#"{"text":"Готово."}"#.utf8)))
        let b = Backend(config: BackendConfig(projectURL: "https://abc.supabase.co", apiKey: "public-key")!, transport: server)
        let s = AuthSession(accessToken: "tok", refreshToken: "r", expiresAt: Date().addingTimeInterval(3600),
                            userID: UUID(), email: "a@test")
        let text = try await b.parentReport(facts, s)
        XCTAssertEqual(text, "Готово.")
        let r = try XCTUnwrap(server.last)
        XCTAssertEqual(r.url.absoluteString, "https://abc.supabase.co/functions/v1/parent-report")
        XCTAssertEqual(r.method, "POST")
        XCTAssertEqual(r.headers["Authorization"], "Bearer tok")
        XCTAssertEqual(r.headers["apikey"], "public-key")
        let body = try XCTUnwrap(r.body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        XCTAssertEqual((body["facts"] as? [String: Any])?["language"] as? String, "ru")

        let busy = Recorder(answer: BackendResponse(status: 429, body: Data(#"{"error":"daily_limit"}"#.utf8)))
        do {
            _ = try await Backend(config: b.config, transport: busy).parentReport(facts, s)
            XCTFail("a refused report throws")
        } catch is BackendError {}
        XCTAssertEqual(BackendConfig(authURL: URL(string: "http://localhost:9999")!,
                                     restURL: URL(string: "http://localhost:3000/rest/v1")!, apiKey: "k").functionsURL
                        .absoluteString, "http://localhost:3000/functions/v1")
    }
}

private final class Recorder: BackendTransport, @unchecked Sendable {
    let answer: BackendResponse
    private(set) var last: BackendRequest?
    init(answer: BackendResponse) { self.answer = answer }
    func send(_ request: BackendRequest) async throws -> BackendResponse {
        last = request
        return answer
    }
}
