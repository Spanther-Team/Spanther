import XCTest
@testable import GazeCore

final class FullGameTests: XCTestCase {
    func testOnlyTheFirstPlanDayAndTheWarmUpPlayFree() {
        XCTAssertTrue(FullGame.allows(.planBlock(day: 1), full: false))
        XCTAssertFalse(FullGame.allows(.planBlock(day: 2), full: false))
        XCTAssertTrue(FullGame.allows(.warmUp, full: false))
        for m in PlanMode.allCases {
            XCTAssertFalse(FullGame.allows(.mode(m), full: false))
            XCTAssertTrue(FullGame.allows(.mode(m), full: true))
        }
        XCTAssertTrue(FullGame.allows(.planBlock(day: 30), full: true))
    }

    func testFamiliesFromTheFreeBuildsKeepTheGame() {
        XCTAssertTrue(FullGame.grandfathered(originalBuild: "12"))
        XCTAssertTrue(FullGame.grandfathered(originalBuild: "1.0"))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: "14"))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: "20"))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: nil))
        XCTAssertFalse(FullGame.grandfathered(originalBuild: "abc"))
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
