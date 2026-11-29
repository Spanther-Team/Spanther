import XCTest
@testable import GazeCore

final class FullGameTests: XCTestCase {
    func testOnlyTheWarmUpAndTheMeteorsPlayFree() {
        XCTAssertTrue(FullGame.allows(.warmUp, full: false))
        XCTAssertTrue(FullGame.allows(.mode(.meteors), full: false))
        for m in PlanMode.allCases where m != .meteors {
            XCTAssertFalse(FullGame.allows(.mode(m), full: false), "\(m)")
        }
        for d in [1, 2, 30] { XCTAssertFalse(FullGame.allows(.planBlock(day: d), full: false)) }
        for m in PlanMode.allCases { XCTAssertTrue(FullGame.allows(.mode(m), full: true)) }
        XCTAssertTrue(FullGame.allows(.planBlock(day: 1), full: true))
        XCTAssertTrue(FullGame.allows(.planBlock(day: 30), full: true))
    }

    func testFamiliesFromTheFreeBuildsKeepTheGame() {
        XCTAssertTrue(FullGame.grandfathered(originalBuild: "12"))
        XCTAssertTrue(FullGame.grandfathered(originalBuild: "1.0"))
        XCTAssertTrue(FullGame.grandfathered(originalBuild: "15"))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: "16"))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: "20"))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: nil))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: "abc"))
    }

    func testThreeMeteorLevelsPlayFree() {
        XCTAssertTrue((1...3).allSatisfy(FullGame.meteorLevelFree))
        XCTAssertFalse(FullGame.meteorLevelFree(4))
        XCTAssertFalse(FullGame.meteorLevelFree(10))
    }

    func testSubscriptionOpensTheGameUntilItRunsOut() {
        XCTAssertTrue(FullGame.subscriptionActive(expires: 1_000, now: 999))
        XCTAssertFalse(FullGame.subscriptionActive(expires: 1_000, now: 1_000))
        XCTAssertFalse(FullGame.subscriptionActive(expires: nil, now: 0))
        XCTAssertFalse(FullGame.subscriptionActive(expires: .nan, now: 0))
    }

    func testMonthlyComesFirst() {
        let ids = ["x", FullGame.yearlyID, FullGame.monthlyID].sorted { FullGame.order($0) < FullGame.order($1) }
        XCTAssertEqual(ids, [FullGame.monthlyID, FullGame.yearlyID, "x"])
    }

    func testParentalGateHasOneRightAnswerAmongFour() {
        for seed in UInt64(0)..<200 {
            let q = FullGame.gateQuestion(seed: seed)
            XCTAssertEqual(q.choices.count, 4, "seed \(seed)")
            XCTAssertEqual(Set(q.choices).count, 4)
            XCTAssertEqual(q.choices.filter { $0 == q.a * q.b }.count, 1)
            XCTAssertTrue(q.choices.allSatisfy { $0 > 0 })
            XCTAssertTrue((3...9).contains(q.a) && (3...9).contains(q.b))
        }
        XCTAssertEqual(FullGame.gateQuestion(seed: 7).choices, FullGame.gateQuestion(seed: 7).choices)
    }
}
