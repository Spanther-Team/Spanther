import XCTest
@testable import GazeCore

final class PantherCoachTests: XCTestCase {
    /// Frames at 60 fps from `from` to `to` with the same conditions; the tips that came, with their times.
    private func run(_ c: inout PantherCoach, from: Double, to: Double, found: Bool = true, cm: Double? = 32,
                     light: Double? = 900, night: Bool = false) -> [(Double, CoachTip)] {
        var out: [(Double, CoachTip)] = []
        var t = from
        while t < to {
            if let tip = c.frame(time: t, faceFound: found, distanceCm: cm, light: light, nightVision: night) {
                out.append((t, tip))
            }
            t += 1.0 / 60
        }
        return out
    }

    func testAGoodRoomAndGripBringNoTips() {
        var c = PantherCoach()
        XCTAssertTrue(run(&c, from: 0, to: 120).isEmpty)
    }

    func testADarkRoomBringsOneTipAfterAFewSecondsAndNotAgainSoon() {
        var c = PantherCoach()
        let tips = run(&c, from: 0, to: 50, light: 60)
        XCTAssertEqual(tips.map(\.1), [.dark])
        XCTAssertEqual(tips[0].0, 3, accuracy: 0.05)
        // After a minute it may come again.
        XCTAssertEqual(run(&c, from: 50, to: 70, light: 60).map(\.1), [.dark])
    }

    func testNightVisionMeansNoDarkTip() {
        var c = PantherCoach()
        XCTAssertTrue(run(&c, from: 0, to: 30, light: 40, night: true).isEmpty)
    }

    func testTooCloseAndTooFar() {
        var c = PantherCoach()
        XCTAssertEqual(run(&c, from: 0, to: 10, cm: 15).map(\.1), [.tooClose])
        var f = PantherCoach()
        XCTAssertEqual(run(&f, from: 0, to: 10, cm: 70).map(\.1), [.tooFar])
        // A short lean does not count.
        var s = PantherCoach()
        XCTAssertTrue(run(&s, from: 0, to: 2, cm: 15).isEmpty)
        XCTAssertTrue(run(&s, from: 2, to: 20, cm: 32).isEmpty)
    }

    func testTheFaceLeavingThreeTimesBringsTheTip() {
        var c = PantherCoach()
        var tips: [(Double, CoachTip)] = []
        for i in 0..<3 {
            let s = Double(i) * 4
            tips += run(&c, from: s, to: s + 3)
            tips += run(&c, from: s + 3, to: s + 4, found: false)
        }
        XCTAssertEqual(tips.map(\.1), [.faceLost])
    }

    func testADroppedFrameIsNoLoss() {
        var c = PantherCoach()
        var tips: [(Double, CoachTip)] = []
        for i in 0..<6 {
            let s = Double(i) * 2
            tips += run(&c, from: s, to: s + 1.9)
            tips += run(&c, from: s + 1.9, to: s + 2, found: false)
        }
        XCTAssertTrue(tips.isEmpty)
    }

    func testAPauseStartsTheConditionsAfresh() {
        var c = PantherCoach()
        XCTAssertTrue(run(&c, from: 0, to: 2.5, light: 60).isEmpty)
        c.idle()
        // Back in play: the dark room must last its few seconds again.
        let tips = run(&c, from: 10, to: 20, light: 60)
        XCTAssertEqual(tips.map(\.1), [.dark])
        XCTAssertEqual(tips.first?.0 ?? 0, 13, accuracy: 0.05)
    }

    func testOneTipAtATimeAndAGapBetweenTips() {
        var c = PantherCoach()
        // Dark and too close at once: one tip, the next only after the gap and once the first is gone.
        let tips = run(&c, from: 0, to: 40, cm: 15, light: 60)
        XCTAssertEqual(tips.count, 2)
        guard tips.count == 2 else { return }
        XCTAssertNotEqual(tips[0].1, tips[1].1)
        XCTAssertGreaterThanOrEqual(tips[1].0 - tips[0].0, CoachConfig().gapSec - 0.05)
        XCTAssertNil(c.current(at: 100))
    }
}
