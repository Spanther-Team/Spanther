import Foundation

// The game is a subscription (Aziz, 2026-11-29: «у нас платная подписка по 999 тенге будет в итоге»). It downloads
// free as a very limited game (Aziz, the same day: «супер ограниченную версию игры, ток с калибровкой разминкой и
// астероидами», «давай 3 уровня макс»): the calibration, the warm-up and the first three meteor levels play without
// it, so a family sees the phone follow the eyes before paying. Everything else (the plan, the arcades, Wink Beat) opens with an auto-renewable subscription
// (999 ₸ a month), shared with the family. A free trial week, if any, is an introductory offer set in App Store
// Connect: the app shows whatever offer the App Store gives it.
// Besides the subscription, only an account Aziz opens by email opens the game (Aziz, 2026-12-01: «только по почте
// доступ к функционалу давался, типа я сам решаю кому давать подписку»): role admin or tester, or premium until a date,
// set in the database (AccountRow.opensWholeGame). An earlier download no longer opens it (1.0.6 (16) did).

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
    /// The whole game is free for everyone, with no purchase screen (Aziz, 2026-12-25: «Вообще всё бесплатно»).
    /// false brings the subscription described above back.
    public static let freeForEveryone = true
    /// The monthly subscription (App Store Connect: Subscriptions, group «SPANTHER», auto-renewable, 1 month,
    /// 999 ₸, Family Sharing on).
    public static let monthlyID = "com.spanther.SpantherGaze.monthly"
    /// A yearly subscription in the same group, shown only if App Store Connect has one.
    public static let yearlyID = "com.spanther.SpantherGaze.yearly"
    /// Every subscription the paywall offers, in the order it shows them.
    public static let subscriptionIDs = [monthlyID, yearlyID]
    /// The modes that play without the subscription.
    public static let freeModes: Set<PlanMode> = [.meteors]
    /// The meteor levels that play without it (Aziz, 2026-11-29: «давай 3 уровня макс»).
    public static let freeMeteorLevels = 3

    /// Whether meteor level `n` plays without the subscription.
    public static func meteorLevelFree(_ n: Int) -> Bool { n <= freeMeteorLevels }

    /// Whether `request` plays without the subscription: the warm-up and the meteors from the menu. The plan, even
    /// its meteor blocks, is part of the subscription.
    public static func isFree(_ request: PlayRequest) -> Bool {
        switch request {
        case .planBlock: return false
        case .warmUp: return true
        case .mode(let m): return freeModes.contains(m)
        }
    }

    /// Whether `request` plays for a player who has (`full`) or has not bought the game.
    public static func allows(_ request: PlayRequest, full: Bool) -> Bool { full || isFree(request) }

    /// Whether a subscription that runs until `expires` (seconds since 1970, nil: none) still opens the game at `now`.
    public static func subscriptionActive(expires: Double?, now: Double) -> Bool {
        guard let e = expires, e.isFinite else { return false }
        return now < e
    }

    /// The paywall's order of the subscriptions the App Store returned: monthly first, unknown ids last.
    public static func order(_ id: String) -> Int { subscriptionIDs.firstIndex(of: id) ?? subscriptionIDs.count }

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
