import AVFoundation
import QuartzCore
import SwiftUI

/// A grade that just landed: its word on screen and its burst on the stage, at the object it judged.
struct WinkBeatStamp: Identifiable, Equatable {
    let id: Int
    let index: Int
    let grade: WinkBeatGrade
    let at: Vec2
    /// Track time it landed (s): the burst is drawn from it.
    let time: Double
}

/// What the eyes just did, for the HUD's corner chip. On a level where blinks play, a blink says what it did:
/// `beatBlink` played an object, `blinkOffTarget` missed it (the aim was off it, or off the start disc),
/// `blinkOffBeat` came with no object due.
enum WinkBeatEyesNote: Equatable {
    case open, blink, winkLeft, winkRight, longBlink, beatBlink, blinkOffTarget, blinkOffBeat, noFace

    var shut: Bool { [.blink, .longBlink, .beatBlink, .blinkOffTarget, .blinkOffBeat].contains(self) }
}

/// What the player has opened, kept for the playing profile: the first play is on Easy, the difficulty last played
/// is chosen next time, and Hard (winks only) opens once Normal has been played to the end without the energy
/// running out.
enum WinkBeatProgress {
    static let lastKey = "winkbeat.lastDifficulty"
    static let hardKey = "winkbeat.hardOpen"
    static let trackKey = "winkbeat.lastTrack"
    /// The players on this phone (AppModel sets it at launch); the phone's defaults before that.
    static weak var profiles: ProfilesModel?

    private static func value(_ key: String) -> String? {
        if let p = profiles { return p.progress(key) }
        return UserDefaults.standard.string(forKey: key)
    }

    private static func set(_ key: String, _ value: String) {
        if let p = profiles { p.setProgress(key, value) } else { UserDefaults.standard.set(value, forKey: key) }
    }

    static var last: WinkBeatDifficulty { value(lastKey).flatMap(WinkBeatDifficulty.init(rawValue:)) ?? .easy }

    static var hardOpen: Bool { value(hardKey) == "1" }

    /// The song chosen last, chosen again next time.
    static var lastTrack: String? { value(trackKey) }

    static func chose(track id: String) { set(trackKey, id) }

    static func played(_ play: WinkBeatPlay) {
        let d = play.rules.difficulty
        set(lastKey, d.rawValue)
        if d == .normal, play.finished, !play.failed { set(hardKey, "1") }
    }
}

/// The numbers the HUD shows, pushed a few times a second, not every frame.
struct WinkBeatHud: Equatable {
    var score = 0
    var combo = 0
    var accuracy = 1.0
    var energy = 1.0
    /// Track time (s), for the clock and the progress bar.
    var elapsed = 0.0
    var eyes = WinkBeatEyesNote.open
}

/// The spinner's count in its middle.
struct WinkBeatSpin: Equatable {
    var index: Int
    var hops: Int
    var needed: Int
}

/// One play of Wink Beat (skills `gaze-wink-judging`, `avaudio-rhythm-sync`): the track on the music player, the
/// heard track time from `WinkBeatClock`, the eyes through `WinkBeatEyes` and `GazeLock` into `WinkBeatPlay`. The
/// stage and the HUD read it; the app feeds it the tracking frames (`sample`). In the Simulator smoke test
/// (`-SpantherAutoplay winkbeat`) `WinkBeatBot` plays instead of the eyes. Used on the main thread only, like
/// `AppModel`, which feeds it.
final class WinkBeatSession: ObservableObject {
    enum Phase: Equatable { case select, ready, playing, done }

    @Published private(set) var phase: Phase = .select
    @Published var difficulty: WinkBeatDifficulty = .normal
    /// The 30-day plan sent the player here with its difficulty: the start disc shows at once, with no choice.
    var planned = false
    @Published private(set) var hud = WinkBeatHud()
    @Published private(set) var stamps: [WinkBeatStamp] = []
    /// Circles and slider heads waiting for a wink: their eye marks are drawn over the stage.
    @Published private(set) var marks: [Int] = []
    @Published private(set) var spin: WinkBeatSpin?
    /// The spinner on screen, if one is: its count and hint are drawn over the stage.
    @Published private(set) var spinnerShown: Int?
    /// The music could not be decoded or the phone plays no sound: the play still runs on the planned clock.
    @Published private(set) var silent = false

    /// The song to play, one of `maps`; chosen on the select screen.
    @Published private(set) var map: WinkBeatMap?
    /// The songs in the app, in their order on the select screen.
    let maps: [WinkBeatMap]
    let byEye: Bool
    let bot: Bool
    private let measuredErrorPt: Double
    private let zoneFloorPt: Double

    /// Read by the stage every frame, so not published.
    private(set) var play: WinkBeatPlay?
    private(set) var lock = GazeLock()
    private(set) var field = WinkBeatField.reference
    private(set) var aim: Vec2?
    /// The last object of the chart ends here (track s).
    private(set) var endTime = 0.0
    private var eyes = WinkBeatEyes()
    private var clock = WinkBeatClock()
    private var music: AVAudioPCMBuffer?
    private var musicLoading = false
    private var startHost = 0.0
    private var readyHost = 0.0
    private var hadReading = false
    private var touchAim: Vec2?
    private var botPlayer: WinkBeatBot?
    private var botFrame = 0
    /// Two-eye closures the eyes saw in this play (blinks, long blinks, blinks that play): for the results.
    private(set) var blinksSeen = 0
    /// CI: the spinner line is printed once, so the screenshot step can wait for it instead of guessing the time.
    private var spinnerSignalled = false
    private var timer: Timer?
    private var stampCounter = 0
    private var lastHudPush = 0.0
    private var eyesNote = WinkBeatEyesNote.open
    private var eyesNoteUntil = 0.0

    /// The start wink: where the player looked (the start disc, pt) and when (host s). The app recentres the aim on it.
    var onStart: ((Vec2, Double) -> Void)?
    /// The music starts at this host time.
    var onBegin: ((Double, WinkBeatPlay) -> Void)?
    /// A wink played an object: its spot (pt) and the wink's host time. The app teaches the aim with it.
    var onPlayed: ((Vec2, Double) -> Void)?
    /// A final judgement or a slider head: index, spot, grade, offset (s), host time.
    var onJudged: ((Int, Vec2, WinkBeatGrade, Double?, Double) -> Void)?
    /// The play ended (host time).
    var onEnd: ((Double, WinkBeatPlay) -> Void)?

    /// The lock assist's reach on this screen (pt): `WinkBeatRules.assistPt`.
    private let assistPt: Double

    init(maps: [WinkBeatMap], track: String?, byEye: Bool, bot: Bool, measuredErrorPt: Double, zoneFloorPt: Double,
         assistPt: Double) {
        self.maps = maps
        self.map = maps.first { $0.id == track } ?? maps.first
        self.byEye = byEye
        self.bot = bot
        self.measuredErrorPt = measuredErrorPt
        self.zoneFloorPt = zoneFloorPt
        self.assistPt = assistPt
        // The CI bot plays Normal; a player starts where they left off, Easy the first time.
        difficulty = bot ? .normal : WinkBeatProgress.last
        loadMusic()
    }

    /// Whether a difficulty can be chosen: Hard only after Normal has been passed (the bot plays any).
    func opened(_ d: WinkBeatDifficulty) -> Bool { d != .hard || bot || WinkBeatProgress.hardOpen }

    /// Another song on the select screen: its music loads, and it is chosen first next time.
    func choose(_ m: WinkBeatMap) {
        guard phase == .select, m.id != map?.id else { return }
        map = m
        music = nil
        musicLoading = false
        silent = false
        if !bot { WinkBeatProgress.chose(track: m.id) }
        loadMusic()
    }

    /// The chosen song decoded into memory, off the main thread.
    private func loadMusic() {
        guard let map, music == nil, !musicLoading else { return }
        let name = (map.audio as NSString).deletingPathExtension, ext = (map.audio as NSString).pathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            silent = true
            return
        }
        musicLoading = true
        let id = map.id
        DispatchQueue.global(qos: .userInitiated).async {
            let buffer = SoundEngine.musicBuffer(contentsOf: url)
            DispatchQueue.main.async { [weak self] in
                // Another song was chosen while this one loaded: its own load is on the way.
                guard let self, self.map?.id == id else { return }
                self.music = buffer
                self.musicLoading = false
                if buffer == nil { self.silent = true }
            }
        }
    }

    /// Objects in the chart of a difficulty, for the select screen.
    func count(_ d: WinkBeatDifficulty) -> Int { map?.chart(d).count ?? 0 }

    // MARK: - Phases

    /// The player chose a difficulty: the chart is laid out on a screen this size (pt) and the start disc shows.
    func prepare(screen: CGSize) {
        guard let map else { return }
        field = WinkBeatField(width: Double(max(screen.width, 100)), height: Double(max(screen.height, 100)))
        if !opened(difficulty) { difficulty = .normal }
        let p = WinkBeatPlay(map: map, difficulty: difficulty, field: field, measuredErrorPt: measuredErrorPt,
                             zoneFloorPt: zoneFloorPt, assistPt: assistPt)
        play = p
        endTime = p.objects.map(\.endTime).max() ?? map.durationSec
        eyes = WinkBeatEyes(config: WinkBeatEyesConfig(blinksPlay: difficulty.blinksPlay))
        blinksSeen = 0
        lock = GazeLock()
        stamps = []
        marks = []
        spin = nil
        spinnerShown = nil
        spinnerSignalled = false
        hud = WinkBeatHud()
        aim = nil
        readyHost = CACurrentMediaTime()
        phase = .ready
        startTimer()
    }

    /// The start disc in the middle of the screen (pt).
    var startPoint: Vec2 { Vec2(field.width / 2, field.height / 2) }

    private func begin(host: Double) {
        guard phase == .ready, let play else { return }
        onStart?(startPoint, host)
        let audio = AVAudioSession.sharedInstance()
        clock = WinkBeatClock(outputLatency: audio.outputLatency, ioBuffer: audio.ioBufferDuration,
                              userOffset: WinkBeatOffsets.seconds(for: .current))
        hadReading = false
        startHost = CACurrentMediaTime() + 0.6
        SoundEngine.shared.hold("music", true)
        if let music { SoundEngine.shared.playMusic(music, startHost: startHost) } else { silent = true }
        botPlayer = bot ? WinkBeatBot(play: play) : nil
        botFrame = 0
        lock = GazeLock()
        phase = .playing
        onBegin?(startHost, play)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.phase == .playing, self.music != nil else { return }
            if !SoundEngine.shared.isRunning, !self.bot { self.silent = true }
        }
    }

    private func finish() {
        guard phase == .playing, let play else { return }
        stopSound()
        timer?.invalidate()
        timer = nil
        pushHud(force: true)
        marks = []
        spin = nil
        spinnerShown = nil
        phase = .done
        if !bot { WinkBeatProgress.played(play) }
        onEnd?(CACurrentMediaTime(), play)
        if bot {
            // For the Simulator smoke test's check.
            let acc = (play.accuracy * 1000).rounded() / 10
            print("WINKBEAT_RESULT \(acc) \(play.rank.label) \(play.score) maxCombo=\(play.maxCombo) "
                  + "misses=\(play.count(.miss)) blinks=\(blinksSeen)")
            fflush(stdout)
        }
    }

    /// Back to the difficulty choice, after the results or from play.
    func toSelect() {
        stopSound()
        timer?.invalidate()
        timer = nil
        play = nil
        stamps = []
        marks = []
        spin = nil
        spinnerShown = nil
        phase = .select
    }

    /// The screen is left.
    func leave() {
        stopSound()
        timer?.invalidate()
        timer = nil
    }

    private func stopSound() {
        SoundEngine.shared.stopMusic()
        SoundEngine.shared.hold("music", false)
    }

    // MARK: - Time

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The heard track time at `host` for drawing (no hold, no new reading), nil before play.
    func drawTime(host: Double) -> Double? {
        guard phase == .playing else { return nil }
        return clock.trackTime(host: host)
    }

    private func heardTime(host: Double) -> Double? {
        var reading = SoundEngine.shared.musicReading()
        if reading != nil { hadReading = true }
        // Before the first render, or with no sound at all, time runs from the planned start.
        if reading == nil, !hadReading { reading = .init(renderedSec: 0, host: startHost) }
        return clock.heard(reading: reading, hostNow: host)
    }

    private func tick() {
        let host = CACurrentMediaTime()
        switch phase {
        case .ready:
            // The bot starts once the start disc has been on screen for the screenshot.
            if bot, host > readyHost + 3.0 { begin(host: host) }
            // The chip's word for a blink off the start disc goes away on its own.
            if hud.eyes == .blinkOffTarget, host >= eyesNoteUntil { pushHud(force: true, host: host) }
        case .playing:
            guard let t = heardTime(host: host) else { return }
            if let b = botPlayer {
                let f = b.frame(at: t, index: botFrame)
                botFrame += 1
                feedEyes(host: host, aim: f.aim, left: f.left, right: f.right)
            } else if !byEye {
                aim = touchAim
                if let play { _ = lock.update(aim: aim, time: host, targets: play.lockTargets(at: t)) }
            }
            let events = play?.frame(time: t, aim: aim) ?? []
            apply(events, host: host, t: t)
            // Only when one is old: every write to a published value redraws the HUD.
            if stamps.contains(where: { t - $0.time > 0.8 || $0.time - t > 1 }) {
                stamps.removeAll { t - $0.time > 0.8 || $0.time - t > 1 }
            }
            if let play {
                let waiting = play.lockTargets(at: t).map(\.id)
                if waiting != marks { marks = waiting }
                if let s = spin, play.results[s.index] != nil { spin = nil }
                let shown = play.visible(at: t).first { play.objects[$0].kind == .spinner }
                if shown != spinnerShown { spinnerShown = shown }
                // A CI screenshot lands about 3 s after this line and the spinner lasts under 3 s, so it goes early.
                if bot, !spinnerSignalled, let first = play.objects.first(where: { $0.kind == .spinner }),
                   t >= first.time - 2.5 {
                    spinnerSignalled = true
                    print("WINKBEAT_SPINNER \(String(format: "%.2f", t))")
                    fflush(stdout)
                }
            }
            pushHud(force: false, t: t, host: host)
            if play?.failed == true || t > endTime + 1.2 { finish() }
        case .select, .done:
            break
        }
    }

    private func pushHud(force: Bool, t: Double? = nil, host: Double = CACurrentMediaTime()) {
        guard force || host - lastHudPush >= 1.0 / 15 else { return }
        lastHudPush = host
        guard let play else { return }
        var h = hud
        h.score = play.score
        h.combo = play.combo
        h.accuracy = play.accuracy
        h.energy = play.energy
        if let t { h.elapsed = max(0, t) }
        h.eyes = host < eyesNoteUntil ? eyesNote : (aim == nil && byEye ? .noFace : .open)
        if h != hud { hud = h }
    }

    // MARK: - Input

    /// One tracking frame (eye mode): host time, the calibrated aim (pt), the lids (0 open ... 1 closed), nil
    /// when no face is seen.
    func sample(host: Double, aim raw: Vec2?, lids: (left: Double, right: Double)?) {
        guard byEye, !bot, phase == .ready || phase == .playing else { return }
        guard let lids else {
            eyes.faceLost()
            aim = nil
            return
        }
        feedEyes(host: host, aim: raw, left: lids.left, right: lids.right)
    }

    private func feedEyes(host: Double, aim raw: Vec2?, left: Double, right: Double) {
        let r = eyes.update(time: host, aim: raw, left: left, right: right)
        aim = r.aim
        switch phase {
        case .ready:
            for c in r.closures {
                switch c {
                case let .wink(_, onset, _): begin(host: onset)
                case let .longBlink(onset, _) where difficulty.acceptsLongBlink: begin(host: onset)
                case let .beatBlink(onset, aim):
                    // A blink is not deliberate like a wink: it starts the play only with the aim on the start disc.
                    if let a = aim, a.distance(to: startPoint) <= assistPt {
                        begin(host: onset)
                    } else {
                        show(.blinkOffTarget, host: host)
                    }
                default: break
                }
            }
        case .playing:
            guard let play, let t = clock.trackTime(host: host) else { return }
            // A look past the screen edge counts as on the edge: the tracked aim overshoots objects near it.
            let locked = lock.update(aim: play.onField(r.aim), time: host, targets: play.lockTargets(at: t))
            for c in r.closures {
                guard var j = c.forJudge, let onsetTrack = clock.trackTime(host: j.time) else {
                    note(c, host: host)
                    continue
                }
                let onsetHost = j.time
                j.time = onsetTrack
                let events = self.play?.closure(j, prefer: locked) ?? []
                note(c, host: host, played: events)
                apply(events, host: onsetHost, t: t)
            }
        case .select, .done:
            break
        }
    }

    /// The chip for a closure, with what the judge made of it (`played`).
    private func note(_ c: WinkBeatEyes.Closure, host: Double, played events: [WinkBeatEvent] = []) {
        switch c {
        case let .wink(side, _, _): show(side == .left ? .winkLeft : .winkRight, host: host)
        case .longBlink:
            blinksSeen += 1
            show(.longBlink, host: host)
        case .beatBlink:
            blinksSeen += 1
            show(Self.blinkNote(events), host: host)
        case .blink:
            blinksSeen += 1
            show(.blink, host: host)
        }
    }

    private func show(_ n: WinkBeatEyesNote, host: Double) {
        eyesNote = n
        eyesNoteUntil = host + 0.9
        pushHud(force: true)
    }

    /// What a blink did where blinks play: played an object, missed the one due, or found none due.
    static func blinkNote(_ events: [WinkBeatEvent]) -> WinkBeatEyesNote {
        for e in events {
            switch e {
            case let .judged(_, grade, _) where grade != .miss: return .beatBlink
            case .head: return .beatBlink
            case .rejected: return .blinkOffTarget
            default: continue
            }
        }
        return .blinkOffBeat
    }

    /// A finger on the screen (touch mode, and the start disc in every mode): host time (`UITouch.timestamp`) and
    /// the spot (pt).
    func touchBegan(host: Double, at p: Vec2) {
        switch phase {
        case .ready:
            begin(host: host)
        case .playing:
            guard !byEye, let play, let t = clock.trackTime(host: host) else { return }
            touchAim = p
            aim = p
            // The finger plays the object under it, with the eye that object asks for.
            let under = play.lockTargets(at: t)
                .filter { $0.position.distance(to: p) <= $0.reach }
                .min { abs(play.expected($0.id) - t) < abs(play.expected($1.id) - t) }
            let side = under.flatMap { WinkSide(rawValue: play.side($0.id).rawValue) } ?? .left
            let events = self.play?.closure(WinkBeatClosure(side: side, time: t, aim: p), prefer: under?.id) ?? []
            apply(events, host: host, t: t)
        case .select, .done:
            break
        }
    }

    func touchMoved(to p: Vec2) { if !byEye { touchAim = p } }
    func touchEnded() { touchAim = nil }

    // MARK: - Events

    private func apply(_ events: [WinkBeatEvent], host: Double, t: Double) {
        guard let play else { return }
        for e in events {
            switch e {
            case let .judged(i, g, offset):
                let o = play.objects[i]
                let at = o.kind == .slider ? WinkBeatPlay.tail(of: o, field: field) : play.positions[i]
                addStamp(i, g, at: at, t: t)
                onJudged?(i, at, g, offset, host)
                if o.kind == .circle, offset != nil { onPlayed?(play.positions[i], host) }
            case let .head(i, g, offset):
                if g != .miss { addStamp(i, g, at: play.positions[i], t: t) }
                onJudged?(i, play.positions[i], g, offset, host)
                if offset != nil { onPlayed?(play.positions[i], host) }
            case let .spinnerHop(i, _, hops, needed):
                spin = WinkBeatSpin(index: i, hops: hops, needed: needed)
            case .sliderTick, .rejected:
                break
            case .failed:
                finish()
            }
        }
        if !events.isEmpty { pushHud(force: true, t: t, host: host) }
    }

    private func addStamp(_ i: Int, _ g: WinkBeatGrade, at: Vec2, t: Double) {
        stampCounter += 1
        stamps.append(WinkBeatStamp(id: stampCounter, index: i, grade: g, at: at, time: t))
        if stamps.count > 8 { stamps.removeFirst(stamps.count - 8) }
    }
}
