import Foundation

// The parent's report in words (ParentReport.swift in GazeCore, ParentReportCard): the playing player's week, the
// phrase-bank text at once and the AI's wording when a signed-in adult asks for it.
enum AIReportResult: Equatable {
    case text(String)
    /// The server's daily limit of AI reports is used up.
    case limit
    /// The AI answered, but the text did not pass `ReportGuard`.
    case rejected
    /// Not signed in, no network, or the server or the AI failed.
    case failed
}

extension AppModel {
    /// The last 7 days of the playing player, in the app's language.
    func reportFacts(now: Date = Date()) -> ReportFacts {
        ReportFacts.make(plan: plan, language: Loc.language.rawValue, now: now)
    }

    func aiReport(_ facts: ReportFacts) async -> AIReportResult {
        guard account.session != nil else { return .failed }
        do {
            let text = try await account.parentReport(facts).trimmingCharacters(in: .whitespacesAndNewlines)
            return ReportGuard.accept(text, facts: facts) ? .text(text) : .rejected
        } catch let e as BackendError where e.status == 429 {
            return .limit
        } catch {
            return .failed
        }
    }
}
