import Foundation

// The game is bought once (Aziz, 2026-11-28: «игра покупается один раз и все»). It downloads free; the calibration,
// the warm-up and the plan's first day play without it, so a family sees the phone follow the eyes and gets its
// first focus number before paying. Everything else opens with one in-app purchase, shared with the family.

/// What a play asks to open.
public enum PlayRequest: Equatable, Sendable {
    /// A block of the 30-day plan on this plan day.
    case planBlock(day: Int)
    /// A mode from the menu, outside the plan.
    case mode(PlanMode)
    /// The one-minute warm-up.
    case warmUp
}

public enum FullGame {
    /// The non-consumable in-app purchase (App Store Connect: In-App Purchases, type Non-Consumable, Family Sharing on).
    public static let productID = "com.spanther.SpantherGaze.full"
    /// The first build sold with the purchase: whoever downloaded an earlier, free build keeps the whole game.
    public static let firstPaidBuild = 14
    /// The plan days that play free.
    public static let freePlanDays = 1

    /// Whether `request` plays without the purchase.
    public static func isFree(_ request: PlayRequest) -> Bool {
        switch request {
        case .planBlock(let day): return day <= freePlanDays
        case .warmUp: return true
        case .mode: return false
        }
    }

    /// Whether `request` plays for a player who has (`full`) or has not bought the game.
    public static func allows(_ request: PlayRequest, full: Bool) -> Bool { full || isFree(request) }

    /// Whether the App Store's first download of this app (`originalAppVersion`, the build number on iOS) came before
    /// the game was sold. Nil or unreadable: no.
    public static func grandfathered(originalBuild: String?) -> Bool {
        guard let s = originalBuild?.trimmingCharacters(in: .whitespaces),
              let first = s.split(separator: ".").first, let n = Int(first) else { return false }
        return n < firstPaidBuild
    }

    /// The parental gate's question: two one-digit factors from a seed, and three wrong answers near the right one.
    public static func gateQuestion(seed: UInt64) -> (a: Int, b: Int, choices: [Int]) {
        var r = SeededRandom(seed: seed &+ 0x9E37_79B9)
        let a = 3 + Int(r.next() % 7), b = 3 + Int(r.next() % 7)
        let right = a * b
        var wrong: [Int] = []
        for d in [a, b, 1, 2, 10] where wrong.count < 3 {
            let w = d % 2 == 0 ? right + d : right - d
            if w > 0, w != right, !wrong.contains(w) { wrong.append(w) }
        }
        var all = wrong + [right]
        // A fixed shuffle from the seed, so the right answer is not always last.
        for i in stride(from: all.count - 1, to: 0, by: -1) {
            let j = Int(r.next() % UInt64(i + 1))
            all.swapAt(i, j)
        }
        return (a, b, all)
    }
}
