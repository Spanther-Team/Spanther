import Foundation

// The panther's tips (Aziz agreed 2026-11-29): while a game is played by eye, the tracker's own numbers say when the
// grip or the room makes tracking worse, and the panther cub says one short thing to fix it. The tips are written
// beforehand; the rules only choose the moment. One at a time, each condition must last a few seconds, and the same
// tip does not come back for a while, so the tips help without nagging.

public enum CoachTip: String, CaseIterable, Sendable {
    /// The room is too dark for the camera.
    case dark
    /// The face is very close to the screen.
    case tooClose
    /// The face is far from the screen.
    case tooFar
    /// The face keeps leaving the camera's view.
    case faceLost
}

public struct CoachConfig: Equatable, Sendable {
    /// ARKit's ambient light estimate (lumens, about 1000 in a lit room) under which the room counts as dark; the
    /// calibration screen's «темно» uses the same.
    public var darkLight = 120.0
    /// Eyes nearer than this (cm) are too close: at 23 cm the phone lost the face for 13 s (2026-11-16).
    public var nearCm = 22.0
    /// Eyes further than this (cm) are too far.
    public var farCm = 60.0
    /// A condition must last this long (s) before its tip.
    public var holdSec = 3.0
    /// The face lost this many times within `lostWindowSec` brings the tip; a loss counts once the face has been
    /// gone `lostMinSec`, so a dropped frame is no loss.
    public var lostTimes = 3
    public var lostWindowSec = 20.0
    public var lostMinSec = 0.4
    /// The same tip does not come back sooner (s).
    public var repeatSec = 60.0
    /// Two tips are at least this far apart (s).
    public var gapSec = 15.0
    /// A tip stays on the screen this long (s).
    public var showSec = 4.5

    public init() {}
}

public struct PantherCoach: Sendable {
    public let config: CoachConfig
    /// The tip on screen and when it went up.
    public private(set) var shown: (tip: CoachTip, since: Double)?

    private var since: [CoachTip: Double] = [:]
    private var lastShown: [CoachTip: Double] = [:]
    private var lastAny = -Double.infinity
    private var lostSince: Double?
    private var lostCounted = false
    private var losses: [Double] = []

    public init(config: CoachConfig = CoachConfig()) { self.config = config }

    /// One tracking frame of a game played by eye. `distanceCm` and `light` are nil when unknown; `nightVision`: the
    /// screen already lights the face, so the room's darkness is no tip. Returns a tip to show now, if any.
    public mutating func frame(time t: Double, faceFound: Bool, distanceCm: Double?, light: Double?,
                               nightVision: Bool) -> CoachTip? {
        if let s = shown, t - s.since >= config.showSec { shown = nil }
        if faceFound {
            lostSince = nil
            lostCounted = false
        } else {
            let gone = lostSince ?? t
            lostSince = gone
            if !lostCounted, t - gone >= config.lostMinSec {
                losses.append(t)
                lostCounted = true
            }
        }
        losses.removeAll { t - $0 > config.lostWindowSec }

        var now: Set<CoachTip> = []
        if !nightVision, let l = light, l < config.darkLight { now.insert(.dark) }
        if faceFound, let d = distanceCm {
            if d < config.nearCm { now.insert(.tooClose) }
            if d > config.farCm { now.insert(.tooFar) }
        }
        for tip in CoachTip.allCases {
            if now.contains(tip) { since[tip] = since[tip] ?? t } else { since[tip] = nil }
        }

        guard shown == nil, t - lastAny >= config.gapSec else { return nil }
        // The first tip that is due and not said lately: a tip waiting out its repeat does not hold back another.
        func ready(_ tip: CoachTip) -> Bool { t - (lastShown[tip] ?? -Double.infinity) >= config.repeatSec }
        var due: CoachTip?
        if losses.count >= config.lostTimes, ready(.faceLost) { due = .faceLost }
        for tip in [CoachTip.dark, .tooClose, .tooFar] where due == nil {
            if let s = since[tip], t - s >= config.holdSec, ready(tip) { due = tip }
        }
        guard let tip = due else { return nil }
        shown = (tip, t)
        lastShown[tip] = t
        lastAny = t
        if tip == .faceLost { losses.removeAll() }
        return tip
    }

    /// No game is played by eye (a menu, a pause, the results): the tip goes and the conditions start afresh, but
    /// the tips said lately stay remembered.
    public mutating func idle() {
        shown = nil
        since = [:]
        lostSince = nil
        lostCounted = false
        losses = []
    }

    /// The tip on screen at `t`, if it is still up.
    public func current(at t: Double) -> CoachTip? {
        guard let s = shown, t - s.since < config.showSec else { return nil }
        return s.tip
    }
}
