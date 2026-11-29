import Foundation

// The AI difficulty director (Aziz agreed 2026-11-29). It keeps a child's hits near 75%, where a game is neither
// boring nor too hard, by turning one knob of the round: its tempo. Tempo 1 is the level as designed; above 1 the
// targets stay longer and come slower (moles up longer, meteors fly slower, fish swim slower), below 1 they are
// quicker. It learns the child's skill as they play (a logistic model of a hit, updated after every target, like an
// Elo rating), keeps it per child and per mode, and starts the next round from it.
//
// Two things stay fixed so the numbers keep meaning the same: the weekly control check plays at tempo 1, and the
// focus a round logs is its accuracy at the standard pace, worked back from the tempo it played at
// (`FlowRound.standardAccuracy`), so the focus by time of day and the plan's levels do not flatten at 75%.

public struct FlowDirector: Codable, Equatable, Sendable {
    /// The share of hits the director aims for.
    public static let target = 0.75
    /// How far it may slow down or speed up a level.
    public static let tempoRange = 0.75...1.4
    /// How much the log-odds of a hit change per unit of log tempo: tempo 1.25 turns 75% into about 87%.
    public static let sensitivity = 4.0
    /// The most the tempo moves after one target, so a level never jumps.
    public static let maxStep = 0.04

    /// The child's skill: the log-odds of a hit at tempo 1.
    public var skill: Double
    /// Targets seen, for the learning rate.
    public var seen: Int
    /// The tempo now.
    public var tempo: Double

    public init(skill: Double = FlowDirector.logit(FlowDirector.target), seen: Int = 0, tempo: Double = 1) {
        self.skill = skill
        self.seen = seen
        self.tempo = min(max(tempo, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
    }

    /// The chance of a hit at tempo `t`, by the model.
    public func chance(atTempo t: Double) -> Double {
        Self.sigmoid(skill + Self.sensitivity * log(max(t, 0.01)))
    }

    /// The tempo at which the model expects `target` hits, within the range.
    public var wantedTempo: Double {
        let t = exp((Self.logit(Self.target) - skill) / Self.sensitivity)
        return min(max(t, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
    }

    /// One target's outcome: 1 hit, 0 miss (a share in between counts as that much of a hit). Returns the new tempo.
    @discardableResult
    public mutating func record(_ outcome: Double) -> Double {
        let y = min(max(outcome, 0), 1)
        let p = chance(atTempo: tempo)
        // Quick at first, steadier later; never so slow that a better week goes unseen.
        let rate = max(0.12, 0.6 / (Double(seen) + 1).squareRoot())
        skill = min(max(skill + rate * (y - p), -4), 6)
        seen += 1
        tempo += min(max(wantedTempo - tempo, -Self.maxStep), Self.maxStep)
        return tempo
    }

    @discardableResult
    public mutating func record(hit: Bool) -> Double { record(hit ? 1 : 0) }

    /// The tempo the next round starts at: the learned one, eased a third of the way back to 1, so one bad day
    /// does not stick.
    public var startTempo: Double {
        let t = wantedTempo
        return min(max(t + (1 - t) / 3, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
    }

    /// The director at the start of a round: the learned skill, the start tempo.
    public func forNewRound() -> FlowDirector {
        var d = self
        d.tempo = startTempo
        return d
    }

    public static func sigmoid(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
    public static func logit(_ p: Double) -> Double {
        let q = min(max(p, 0.02), 0.98)
        return log(q / (1 - q))
    }
}

/// The tempos one round played at, to work its accuracy back to the standard pace.
public struct FlowRound: Equatable, Sendable {
    private var logTempoSum = 0.0
    public private(set) var outcomes = 0

    public init() {}

    /// A target's outcome came at tempo `t`.
    public mutating func note(tempo t: Double) {
        logTempoSum += log(max(t, 0.01))
        outcomes += 1
    }

    /// The mean log tempo of the round's targets; 0 when it played at tempo 1 or saw none.
    public var meanLogTempo: Double { outcomes > 0 ? logTempoSum / Double(outcomes) : 0 }

    /// The round's accuracy as it would have been at tempo 1, by the director's model. A round at tempo 1 keeps its
    /// own accuracy.
    public func standardAccuracy(raw: Double) -> Double {
        let m = meanLogTempo
        guard abs(m) > 1e-6, raw.isFinite else { return min(max(raw, 0), 1) }
        return FlowDirector.sigmoid(FlowDirector.logit(raw) - FlowDirector.sensitivity * m)
    }
}

/// Each mode's director for one player, kept with their progress (JSON, so it goes with the account).
public struct DirectorBook: Codable, Equatable, Sendable {
    public var modes: [String: FlowDirector] = [:]

    public init() {}

    public func director(_ m: PlanMode) -> FlowDirector { modes[m.rawValue] ?? FlowDirector() }
    public mutating func set(_ d: FlowDirector, for m: PlanMode) { modes[m.rawValue] = d }

    public func json() -> String? {
        guard let d = try? JSONEncoder().encode(self) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    public init(json: String?) {
        guard let j = json, let d = j.data(using: .utf8), let b = try? JSONDecoder().decode(Self.self, from: d) else {
            return
        }
        self = b
    }
}
