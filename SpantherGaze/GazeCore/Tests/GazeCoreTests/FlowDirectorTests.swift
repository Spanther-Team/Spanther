import XCTest
@testable import GazeCore

final class FlowDirectorTests: XCTestCase {
    /// A child whose chance of a hit at tempo `t` is σ(logit(p1) + slope·ln t), played for `n` targets.
    private func play(p1: Double, slope: Double = 4, n: Int = 120, seed: UInt64 = 1,
                      start: FlowDirector = FlowDirector()) -> (director: FlowDirector, hits: [Bool], tempos: [Double]) {
        var d = start
        var r = SeededRandom(seed: seed)
        var hits: [Bool] = []
        var tempos: [Double] = []
        for _ in 0..<n {
            let p = FlowDirector.sigmoid(FlowDirector.logit(p1) + slope * log(d.tempo))
            let u = Double(r.next() >> 11) / Double(1 << 53)
            let hit = u < p
            tempos.append(d.tempo)
            hits.append(hit)
            d.record(hit: hit)
        }
        return (d, hits, tempos)
    }

    private func share(_ h: ArraySlice<Bool>) -> Double { Double(h.filter { $0 }.count) / Double(h.count) }

    func testAStrugglingChildGetsACalmerGameAndHitsNearTheTarget() {
        // The child's real sensitivity to the tempo need not be the model's (4).
        for (seed, p1, slope) in [(1, 0.45, 4.0), (2, 0.5, 3.0), (3, 0.45, 5.0)] {
            let (d, hits, _) = play(p1: p1, slope: slope, seed: UInt64(seed))
            XCTAssertGreaterThan(d.tempo, 1.08, "slope \(slope)")
            XCTAssertEqual(share(hits.suffix(60)), FlowDirector.target, accuracy: 0.12, "slope \(slope)")
        }
    }

    func testAStrongChildGetsAQuickerGame() {
        let (d, hits, _) = play(p1: 0.95)
        XCTAssertLessThan(d.tempo, 0.9)
        // At the quickest tempo this child still hits about 86%: the director stops at its range.
        XCTAssertGreaterThan(share(hits.suffix(60)), 0.62)
        XCTAssertLessThan(share(hits.suffix(60)), 0.93)
    }

    func testAChildAtTheTargetKeepsTheLevelAsDesigned() {
        let (d, _, _) = play(p1: 0.75)
        XCTAssertEqual(d.tempo, 1, accuracy: 0.1)
    }

    func testTheTempoMovesInSmallStepsInsideItsRange() {
        for p1 in [0.1, 0.45, 0.75, 0.99] {
            let (_, _, tempos) = play(p1: p1)
            for (a, b) in zip(tempos, tempos.dropFirst()) {
                XCTAssertLessThanOrEqual(abs(b - a), FlowDirector.maxStep + 1e-9)
            }
            XCTAssertTrue(tempos.allSatisfy { FlowDirector.tempoRange.contains($0) })
        }
    }

    func testTheNextRoundStartsFromWhatWasLearnedEasedBackTowardTheLevel() {
        let (d, _, _) = play(p1: 0.4)
        let next = d.forNewRound()
        XCTAssertEqual(next.skill, d.skill)
        XCTAssertGreaterThan(next.tempo, 1)
        XCTAssertLessThan(next.tempo, d.wantedTempo + 1e-9)
        XCTAssertEqual(FlowDirector().forNewRound().tempo, 1, accuracy: 1e-9)
    }

    func testStandardAccuracyUndoesTheTempo() {
        // A child at 50% on the level as designed, played the whole round at tempo 1.3, hits about 74%.
        var round = FlowRound()
        for _ in 0..<40 { round.note(tempo: 1.3) }
        let raw = FlowDirector.sigmoid(FlowDirector.logit(0.5) + FlowDirector.sensitivity * log(1.3))
        XCTAssertEqual(raw, 0.74, accuracy: 0.01)
        XCTAssertEqual(round.standardAccuracy(raw: raw), 0.5, accuracy: 0.001)
        // A round at tempo 1 keeps its own accuracy.
        var plain = FlowRound()
        for _ in 0..<40 { plain.note(tempo: 1) }
        XCTAssertEqual(plain.standardAccuracy(raw: 0.63), 0.63, accuracy: 1e-12)
        XCTAssertEqual(FlowRound().standardAccuracy(raw: 0.4), 0.4, accuracy: 1e-12)
    }

    func testStandardAccuracyIsCloseToTheTruthAfterADirectedRound() {
        for p1 in [0.35, 0.55, 0.9] {
            let (_, hits, tempos) = play(p1: p1, n: 200, seed: 9)
            var round = FlowRound()
            tempos.forEach { round.note(tempo: $0) }
            let raw = share(hits[...])
            XCTAssertEqual(round.standardAccuracy(raw: raw), p1, accuracy: 0.12, "p1 \(p1)")
        }
    }

    func testTheBookKeepsEachModeAndRoundTripsAsJSON() {
        var book = DirectorBook()
        var d = FlowDirector()
        d.record(hit: false)
        book.set(d, for: .moles)
        let back = DirectorBook(json: book.json())
        XCTAssertEqual(back, book)
        XCTAssertEqual(back.director(.moles), d)
        XCTAssertEqual(back.director(.meteors), FlowDirector())
        XCTAssertEqual(DirectorBook(json: "not json"), DirectorBook())
    }

    func testACalmerTempoKeepsMolesUpLonger() {
        func firstUp(tempo: Double) -> Double? {
            var g = MoleGarden(level: 1, screen: Vec2(844, 390), startTime: 0, seed: 4)
            g.tempo = tempo
            var t = 0.0
            while t < 10 {
                for e in g.update(time: t, aim: nil) {
                    if case .popped(let p) = e, p.kind == .mole { return p.hideAt - p.start }
                }
                t += 1.0 / 60
            }
            return nil
        }
        let plain = try? XCTUnwrap(firstUp(tempo: 1))
        let calm = try? XCTUnwrap(firstUp(tempo: 1.25))
        XCTAssertNotNil(plain)
        XCTAssertGreaterThan(calm ?? 0, (plain ?? 0) + 0.3)
    }
}
