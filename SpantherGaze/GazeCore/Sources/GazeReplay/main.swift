import Foundation
import GazeCore

// Replays a session CSV exported from the app (menu: «Экспорт CSV последней сессии») through the current GazeCore
// code, so tracking changes are compared on the same recordings (CLAUDE.md rule 7):
//
//   cd SpantherGaze/GazeCore && swift run GazeReplay ~/Downloads/spanther-2026-11-05_01-13-16.csv
//
// For each feature set it fits the calibration model the way the app does, replays the check screen and the game
// frames, and prints the check error, how often the aim is off the screen in each level, and how often the player
// counted as looking away. It also replays the blink detector over the game frames and compares it with the blinks
// and reloads the app logged, the wink detector over a wink test, the target lock over a rhythm play and the aim
// adapter over every moment the game knew where the player looked. The app is not in this package, so the replay
// copies two of its rules:
// a calibration dot with fewer than 20 frames is repeated and its frames are dropped, and frames with the gaze held
// for a blink keep the previous point.
//
// Session CSVs are face data: keep them out of the repository (CLAUDE.md rule 5).

struct Row {
    let kind: String
    let time: Double
    let cells: [String: String]
    func d(_ key: String) -> Double? { cells[key].flatMap { $0.isEmpty ? nil : Double($0) } }
}

func readRows(_ path: String) throws -> [Row] {
    let text = try String(contentsOfFile: path, encoding: .utf8)
    var lines = text.split(whereSeparator: \.isNewline).map(String.init)
    guard !lines.isEmpty else { return [] }
    let header = lines.removeFirst().split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    return lines.compactMap { line in
        let parts = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == header.count, let t = Double(parts[1]) else { return nil }
        return Row(kind: parts[0], time: t, cells: Dictionary(uniqueKeysWithValues: zip(header, parts)))
    }
}

/// Screen pt -> features, the inverse of what SessionLogger.sample writes. Pupils were logged as the two eyes'
/// average, which is all the model uses.
func features(_ r: Row) -> GazeFeatures? {
    guard let lx = r.d("lookat_x_m"), let ly = r.d("lookat_y_m"),
          let ex = r.d("eyeaxis_x_m"), let ey = r.d("eyeaxis_y_m") else { return nil }
    var pupils: PupilOffsets?
    if let u = r.d("pupil_u"), let v = r.d("pupil_v") { pupils = PupilOffsets(leftU: u, leftV: v, rightU: u, rightV: v) }
    return GazeFeatures(lookAtHit: Vec2(lx, ly), eyeAxisHit: Vec2(ex, ey), yaw: r.d("yaw_rad") ?? 0,
                        pitch: r.d("pitch_rad") ?? 0, roll: r.d("roll_rad") ?? 0, distance: r.d("distance_m") ?? 0,
                        pupils: pupils)
}

func target(_ r: Row) -> Vec2? {
    guard let x = r.d("target_x_pt"), let y = r.d("target_y_pt") else { return nil }
    return Vec2(x, y)
}

/// Calibration rows grouped into dot attempts. Each attempt collects for 1 s after a 0.7 s settle
/// (CalibrationView), so a gap over 0.65 s or a run over 1.1 s starts a new attempt.
func calibrationAttempts(_ rows: [Row]) -> [(target: Vec2, rows: [Row])] {
    var out: [(target: Vec2, rows: [Row])] = []
    for r in rows where r.kind == "calibration" {
        guard let t = target(r) else { continue }
        if let last = out.last, last.target == t, let prev = last.rows.last,
           r.time - prev.time <= 0.65, r.time - last.rows[0].time <= 1.1 {
            out[out.count - 1].rows.append(r)
        } else {
            out.append((t, [r]))
        }
    }
    return out
}

func pct(_ a: Int, _ b: Int) -> String { b == 0 ? "  -" : String(format: "%3.0f", Double(a) / Double(b) * 100) }

guard CommandLine.arguments.count >= 2 else {
    print("usage: swift run GazeReplay <session.csv>")
    exit(2)
}
let rows = try readRows(CommandLine.arguments[1])

// Wink test runs (menu: «Тест подмигиваний»): the wink detector replayed over the raw eyelid values at three close
// thresholds, plus each eye's peak around every cue, which does not depend on any threshold.
let winkFrames = rows.filter { $0.kind == "wink_frame" }
if !winkFrames.isEmpty {
    let cueRows = rows.filter { $0.kind == "cue" }
    let cues = cueRows.compactMap { r -> (cue: WinkTestPlan.Cue, time: Double)? in
        guard let side = WinkSide(rawValue: r.cells["side"] ?? "") else { return nil }
        return (WinkTestPlan.Cue(side: side, offset: 0, block: 0), r.time)
    }
    let latency = rows.first { $0.kind == "wink_test" }?.d("audio_latency_s") ?? 0
    print("Wink test: \(rows.filter { $0.kind == "wink_test" }.count) run(s), \(cues.count) cues, "
          + "\(rows.filter { $0.kind == "wink" }.count) closures logged by the app, \(winkFrames.count) frames, "
          + String(format: "audio latency %.0f ms", latency * 1000))
    func median(_ v: [Double]) -> Double { v.isEmpty ? .nan : v.sorted()[v.count / 2] }
    func p90(_ v: [Double]) -> Double { v.isEmpty ? .nan : v.sorted()[min(v.count - 1, Int(Double(v.count) * 0.9))] }
    for side in [WinkSide.left, .right] {
        var asked: [Double] = [], other: [Double] = []
        for c in cues where c.cue.side == side {
            let near = winkFrames.filter { abs($0.time - c.time) <= 0.45 }
            let l = near.compactMap { $0.d("blink_l") }.max() ?? .nan, r = near.compactMap { $0.d("blink_r") }.max() ?? .nan
            asked.append(side == .left ? l : r)
            other.append(side == .left ? r : l)
        }
        print("  \(side.rawValue) cues: " + String(format: "asked eye peak median %.2f (lowest %.2f), other eye peak median %.2f (p90 %.2f)",
                                                    median(asked), asked.min() ?? .nan, median(other), p90(other)))
    }
    print("  close  | left: hits wrong both  mean   sd  ±100/180/250 other | right: hits wrong both  mean   sd  ±100/180/250 other | stray wink blink")
    for threshold in [0.5, 0.6, 0.7] {
        var config = WinkConfig()
        config.closeThreshold = threshold
        var detector = WinkDetector(config)
        var events: [WinkEvent] = []
        var last: Double?
        for r in winkFrames {
            guard let l = r.d("blink_l"), let rr = r.d("blink_r") else { continue }
            if let t = last, r.time - t > 0.2 { detector.faceLost() }
            last = r.time
            if let e = detector.update(time: r.time, left: l, right: rr) { events.append(e) }
        }
        let s = WinkStats.compute(cues: cues.map(\.cue), beats: cues.map(\.time), events: events)
        func eye(_ e: WinkStats.Eye) -> String {
            String(format: "%2d/%-2d %4d %4d %+5.0f %4.0f  %2d/%2d/%2d    %.2f",
                   e.hits, e.cues, e.wrongEye, e.bothEyes, e.meanOffsetMs, e.sdOffsetMs,
                   e.within100, e.within180, e.within250, e.medianOtherPeak)
        }
        print(String(format: "  %.1f    | ", threshold) + eye(s.left) + " | " + eye(s.right)
              + String(format: " | %4d %5d", s.strayOneEye, s.strayBoth))
    }
    print("")
}

// Rhythm plays: the target lock (GazeLock) replayed over the `rhythm_frame` rows, whose gaze is the aim the app had.
// The notes are rebuilt from the `note_hit` and `note_miss` rows (spot, beat, when each was played), the hit zone
// from the check error as in the app. Scored by how often the note winked at was the locked one, and how often the
// light moved.
if let start = rows.first(where: { $0.kind == "rhythm_start" }),
   let level = start.cells["rhythm_level"].flatMap(RhythmLevel.init(rawValue:)) {
    struct Played { let spot: Vec2; let beat: Double; let judged: Double }
    var notes: [Int: Played] = [:]
    let rules0 = RhythmRules(aimRadiusPt: 0, acceptBlink: false)
    for r in rows where r.kind == "note_hit" || r.kind == "note_miss" {
        guard let i = r.d("note").map({ Int($0) }), let spot = target(r) else { continue }
        if r.kind == "note_hit", let offset = r.d("offset_s") {
            // The row's time is the closure's onset; the app judges the note when the wink is decided, frames later.
            notes[i] = Played(spot: spot, beat: r.time - offset, judged: r.time + 0.1)
        } else if r.kind == "note_miss" {
            // Logged as its window closed: the beat, plus the player's delay, plus the window.
            notes[i] = Played(spot: spot, beat: r.time - rules0.okSec - (start.d("latency_s") ?? 0), judged: r.time)
        }
    }
    let checks = rows.filter { $0.kind == "check" }.compactMap { r -> Double? in
        guard let t = target(r), let x = r.d("gaze_x_pt"), let y = r.d("gaze_y_pt") else { return nil }
        return Vec2(x, y).distance(to: t)
    }
    let error = checks.isEmpty ? 60 : checks.reduce(0, +) / Double(checks.count)
    let reach = RhythmRules.level(level, measuredErrorPt: error).aimRadiusPt
    let order = notes.keys.sorted()
    var lock = GazeLock()
    var history: [(time: Double, id: Int?)] = []
    for r in rows where r.kind == "rhythm_frame" {
        var aim: Vec2?
        if let x = r.d("gaze_x_pt"), let y = r.d("gaze_y_pt") { aim = Vec2(x, y) }
        let targets = order.compactMap { i -> GazeLock.Target? in
            guard let n = notes[i], n.beat - level.leadSec <= r.time, r.time < n.judged else { return nil }
            return GazeLock.Target(id: i, position: n.spot, reach: reach)
        }
        history.append((r.time, lock.update(aim: aim, time: r.time, targets: targets)))
    }
    func locked(at t: Double) -> Int? { history.last(where: { $0.time <= t })?.id }
    let hits = rows.filter { $0.kind == "note_hit" }
    let onLocked = hits.filter { h in h.d("note").map { locked(at: h.time) == Int($0) } ?? false }
    let offTarget = hits.filter { $0.cells["judgement"] == "miss" }
    let saved = offTarget.filter { h in h.d("note").map { locked(at: h.time) == Int($0) } ?? false }
    let changes = zip(history, history.dropFirst()).filter { $0.id != $1.id }.count
    print("Rhythm play, \(level.rawValue) level, \(notes.count) notes, hit zone \(Int(reach)) pt (check error \(Int(error)) pt).")
    print("Target lock: \(onLocked.count) of \(hits.count) winks on the locked note; \(saved.count) of \(offTarget.count) "
          + "winks judged off target were on it. The lock changed \(changes) times; a note was lit on "
          + "\(pct(history.filter { $0.id != nil }.count, history.count))% of the frames.")
    print("")
}

// Wink Beat plays: the `winkbeat_frame` rows (the aim the app had, both lids) replayed through WinkBeatEyes, the
// gaze lock and the judge of every difficulty, from each `rhythm_start` (track zero, less the audio latency, as
// WinkBeatClock places it) to its `rhythm_end`. First the closures the eyes found over all the frames: winks,
// blinks, and closures too shallow for the detector (one eye or both past 0.35 but none at its close level).
let wbFrames = rows.filter { $0.kind == "winkbeat_frame" }
if !wbFrames.isEmpty {
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SpantherGaze/Resources")
    func mapFor(_ track: String?) -> WinkBeatMap? {
        let id = track.flatMap { WinkBeatMap.bundled.contains($0) ? $0 : nil } ?? WinkBeatMap.bundled[0]
        return try? WinkBeatMap.load(from: Data(contentsOf: resources.appendingPathComponent("winkbeat-\(id).json")))
    }
    let span = (wbFrames.last!.time - wbFrames.first!.time) / 60
    print("Wink Beat frames: \(wbFrames.count) over \(String(format: "%.1f", span)) min.")
    for (name, config) in [("Hard", WinkBeatEyesConfig(blinksPlay: false).wink),
                           ("where blinks play", WinkBeatEyesConfig(blinksPlay: true).wink)] {
        var detector = WinkDetector(config)
        var found: [WinkSide: Int] = [:]
        var shallow: [(time: Double, peakL: Double, peakR: Double)] = []
        var episode: (start: Double, peakL: Double, peakR: Double, decided: Bool)?
        var lastTime: Double?
        for r in wbFrames {
            guard let l = r.d("blink_l"), let rr = r.d("blink_r") else { continue }
            if let last = lastTime, r.time - last > 0.3 { detector.faceLost(); episode = nil }
            lastTime = r.time
            if max(l, rr) >= 0.35 {
                if episode == nil { episode = (r.time, l, rr, false) }
                episode!.peakL = max(episode!.peakL, l)
                episode!.peakR = max(episode!.peakR, rr)
            } else if let e = episode {
                if !e.decided { shallow.append((e.start, e.peakL, e.peakR)) }
                episode = nil
            }
            if let e = detector.update(time: r.time, left: l, right: rr) {
                found[e.side, default: 0] += 1
                episode?.decided = true
            }
        }
        print("Close level \(config.closeThreshold) (\(name)): \(found[.both] ?? 0) blinks, \(found[.left] ?? 0) left and "
              + "\(found[.right] ?? 0) right winks; \(shallow.count) closures past 0.35 stayed under it"
              + (shallow.isEmpty ? "." : ":"))
        for s in shallow.prefix(10) {
            print(String(format: "  %.2f s: peak left %.2f, right %.2f", s.time - wbFrames.first!.time, s.peakL, s.peakR))
        }
    }
    let checks = rows.filter { $0.kind == "check" }.compactMap { r -> Double? in
        guard let t = target(r), let x = r.d("gaze_x_pt"), let y = r.d("gaze_y_pt") else { return nil }
        return Vec2(x, y).distance(to: t)
    }
    let error = checks.isEmpty ? 0 : checks.reduce(0, +) / Double(checks.count)
    let floor = rows.compactMap { $0.d("zone_floor_pt") }.last ?? 0
    do {
        let starts = rows.filter { $0.kind == "rhythm_start" && ($0.cells["rhythm_level"] ?? "").hasPrefix("winkbeat-") }
        for (n, start) in starts.enumerated() {
            // The song the run played; a run of a song no longer in the app replays on the first one.
            guard let map = mapFor(start.cells["track"]) else { continue }
            let end = rows.first { $0.kind == "rhythm_end" && $0.time > start.time }?.time ?? wbFrames.last!.time
            let zero = start.time + (start.d("audio_latency_s") ?? 0)
            let frames = wbFrames.filter { $0.time >= start.time - 3 && $0.time <= end }
            print("Run \(n + 1) (\(start.cells["rhythm_level"] ?? ""), \(String(format: "%.1f", end - start.time)) s played), "
                  + "check error \(Int(error)) pt, zone floor \(Int(floor)) pt, iPhone 13 field 844 x 390 pt:")
            for d in WinkBeatDifficulty.allCases {
                var play = WinkBeatPlay(map: map, difficulty: d, field: WinkBeatField(width: 844, height: 390),
                                        measuredErrorPt: error, zoneFloorPt: floor, assistPt: 2.8 * 60.4)
                var eyes = WinkBeatEyes(config: WinkBeatEyesConfig(blinksPlay: d.blinksPlay))
                var lock = GazeLock()
                var reasons: [String: Int] = [:]
                var closures = 0
                func count(_ events: [WinkBeatEvent]) {
                    for e in events { if case let .rejected(_, reason) = e { reasons["\(reason)", default: 0] += 1 } }
                }
                for r in frames {
                    var aim: Vec2?
                    if let x = r.d("gaze_x_pt"), let y = r.d("gaze_y_pt") { aim = Vec2(x, y) }
                    guard let l = r.d("blink_l"), let rr = r.d("blink_r") else { eyes.faceLost(); continue }
                    let seen = eyes.update(time: r.time, aim: aim, left: l, right: rr)
                    let t = r.time - zero
                    guard t > -2 else { continue }
                    let locked = lock.update(aim: play.onField(seen.aim), time: r.time, targets: play.lockTargets(at: t))
                    for c in seen.closures {
                        guard var j = c.forJudge else { continue }
                        closures += 1
                        j.time -= zero
                        count(play.closure(j, prefer: locked))
                    }
                    count(play.frame(time: t, aim: seen.aim))
                }
                let judged = play.results.compactMap { $0 }
                let hits = judged.filter { $0 != .miss }.count
                let why = reasons.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
                print("  \(d.rawValue): \(hits) of \(judged.count) objects hit, \(closures) closures sent to the judge"
                      + (why.isEmpty ? "" : ", rejected: \(why)") + (play.failed ? ", failed" : ""))
            }
        }
    }
    print("")
}

let attempts = calibrationAttempts(rows)
let used = attempts.filter { $0.rows.count >= 20 }
let checkRows = rows.filter { $0.kind == "check" }
let frameRows = rows.filter { $0.kind == "frame" }
let targets = used.map(\.target)
guard let minX = targets.map(\.x).min(), let maxX = targets.map(\.x).max(),
      let minY = targets.map(\.y).min(), let maxY = targets.map(\.y).max(), maxX > minX, maxY > minY else {
    print("no usable calibration in this file")
    exit(winkFrames.isEmpty ? 1 : 0)
}
// Calibration dots sit at 10% and 90% of the screen.
let screen = Vec2((maxX - minX) / 0.8, (maxY - minY) / 0.8)
let levelStarts = rows.filter { $0.kind == "level" }.compactMap { r in r.d("level").map { (r.time, Int($0)) } }
func level(at t: Double) -> Int { levelStarts.last(where: { $0.0 <= t })?.1 ?? 1 }
let levels = Array(Set(frameRows.map { level(at: $0.time) })).sorted()
let distances = checkRows.compactMap { $0.d("distance_m") }
let distanceCm = distances.isEmpty ? 30 : distances.reduce(0, +) / Double(distances.count) * 100
let tracked = rows.filter { ["calibration", "check", "frame"].contains($0.kind) }.map(\.time)
let gaps = zip(tracked, tracked.dropFirst()).map { $1 - $0 }.filter { $0 > 0 && $0 < 0.2 }.sorted()

print("\(rows.count) rows: \(used.count) calibration dots (\(attempts.count - used.count) repeated), "
      + "\(checkRows.count) check frames, \(frameRows.count) game frames in levels \(levels.map(String.init).joined(separator: ", ")).")
print(String(format: "Screen %.0f x %.0f pt, tracking at %.0f fps, check distance %.1f cm.",
             screen.x, screen.y, gaps.isEmpty ? 0 : 1 / gaps[gaps.count / 2], distanceCm))
// Camera format and device state (`tracking` rows) and frame processing time; files from before they were
// logged have neither.
for r in rows where r.kind == "tracking" {
    let lowPower = r.cells["low_power"] == "1" ? ", Low Power Mode on" : ""
    // Screen and Vision orientation: files from before landscape (2026-11-05) are portrait and leftMirrored.
    let screen = r.cells["screen_orientation"].map { $0.isEmpty ? "" : ", screen " + $0 } ?? ""
    let vision = r.cells["vision_orientation"].map { $0.isEmpty ? "" : ", Vision " + $0 } ?? ""
    print(String(format: "At %.1f s: camera ", r.time) + (r.cells["video_format"] ?? "?")
          + ", offered " + (r.cells["formats_offered"] ?? "?") + ", thermal " + (r.cells["thermal"] ?? "?") + lowPower
          + screen + vision + ".")
}
let processing = rows.compactMap { $0.d("proc_ms") }.sorted()
if !processing.isEmpty {
    print(String(format: "Frame processing: median %.2f ms, 95th percentile %.2f ms.",
                 processing[processing.count / 2], processing[(processing.count - 1) * 95 / 100]))
}
print("")
print("Off screen = aim more than 1 cm (60 pt) outside the screen while the player was not blinking.")
print("feature set     check cm  jitter cm | off screen % by level: " + levels.map { String(format: "%3d", $0) }.joined(separator: " ")
      + "  all | looking away %")
for set in GazeFeatures.FeatureSet.allCases {
    var X: [[Double]] = [], Y: [Vec2] = []
    for a in used { for r in a.rows { if let f = features(r) { X.append(f.vector(set)); Y.append(a.target) } } }
    guard let model = RidgeModel.fit(features: X, targets: Y, lambda: 0.01, featureSet: set.rawValue) else {
        print("\(set.rawValue): fit failed"); continue
    }
    func step(_ f: GazeFeatures, _ t: Double, _ filter: inout OneEuroFilter2D) -> Vec2? {
        let v = f.vector(set)
        if model.outOfRange(v, features: 0..<2, margin: RidgeModel.lookingAwayMargin) { filter.reset(); return nil }
        return filter.filter(model.predict(v), t: t)
    }

    var filter = OneEuroFilter2D()
    var byTarget: [(target: Vec2, predictions: [Vec2])] = []
    for r in checkRows {
        guard let f = features(r), let t = target(r) else { continue }
        if byTarget.last?.target != t { byTarget.append((t, [])) }
        if let p = step(f, r.time, &filter) { byTarget[byTarget.count - 1].predictions.append(p) }
    }
    let report = Metrics.report(samples: byTarget, ptPerCm: 60, viewingDistanceCm: distanceCm)

    filter = OneEuroFilter2D()
    var total: [Int: Int] = [:], off: [Int: Int] = [:], away: [Int: Int] = [:]
    for r in frameRows where r.cells["hold"] != "1" {
        guard let f = features(r) else { continue }
        let l = level(at: r.time)
        total[l, default: 0] += 1
        guard let p = step(f, r.time, &filter) else { away[l, default: 0] += 1; continue }
        if p.x < -60 || p.x > screen.x + 60 || p.y < -60 || p.y > screen.y + 60 { off[l, default: 0] += 1 }
    }
    let all = total.values.reduce(0, +)
    print(set.rawValue.padding(toLength: 15, withPad: " ", startingAt: 0)
          + String(format: " %8.2f %10.2f", report.meanErrorCm, report.jitterCm) + " |                        "
          + levels.map { pct(off[$0] ?? 0, total[$0] ?? 0) }.joined(separator: " ")
          + "  " + pct(off.values.reduce(0, +), all) + " | " + pct(away.values.reduce(0, +), all))
}

// Blink detector over the game frames, with the energy settings from balance.json next to this package.
let balanceURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SpantherGaze/Resources/balance.json")
let energy = (try? BalanceConfig.load(from: Data(contentsOf: balanceURL)))?.energy ?? EnergyConfig()
var detector = BlinkDetector(energy)
var blinks = 0, reloads = 0, held = 0
var lastTime: Double?
for r in frameRows {
    guard let l = r.d("blink_l"), let rr = r.d("blink_r") else { continue }
    // A gap in the frames is a lost face for the app as well.
    if let last = lastTime, r.time - last > 0.2 { detector.faceLost() }
    lastTime = r.time
    let u = detector.update(time: r.time, left: l, right: rr)
    if u.blinkEnded != nil { blinks += 1 }
    if u.reload { reloads += 1 }
    if u.freezeGaze { held += 1 }
}
let loggedBlinks = rows.filter { $0.kind == "blink" }.count
let loggedReloads = rows.filter { $0.kind == "reload" }.count
print("")
print("Blinks: replay \(blinks), app logged \(loggedBlinks). Reloads: replay \(reloads), app logged \(loggedReloads) "
      + "(the app also counts taps in touch mode). Gaze held on \(pct(held, frameRows.count))% of game frames.")

// Aim adapter (GazeAdapter), replayed online over the moments the game knew where the player looked: `label` rows
// (check dots, start stars and rhythm notes; their gaze is the model's raw prediction) and eye-game `frame` rows with
// a target (the meteor being burned; the raw prediction is refitted here, at the app's weight of 1/20 a frame).
// Each label is scored with what was learned before it, so the columns compare the aim without and with the
// correction on the same moments, split by how far the head's pitch was from the calibration's.
let poseRows = used.flatMap(\.rows).compactMap(features)
if let reference = HeadPose.mean(poseRows) {
    let set: GazeFeatures.FeatureSet = poseRows.contains { $0.pupils != nil } ? .eyesAndPupils : .eyes
    var X: [[Double]] = [], Y: [Vec2] = []
    for a in used { for r in a.rows { if let f = features(r) { X.append(f.vector(set)); Y.append(a.target) } } }
    let model = RidgeModel.fit(features: X, targets: Y, lambda: 0.01, featureSet: set.rawValue)
    struct Label { let time: Double; let source: String; let raw: Vec2; let target: Vec2; let pose: HeadPose; let weight: Double }
    var labels: [Label] = []
    for r in rows {
        guard let t = target(r) else { continue }
        if r.kind == "label", let x = r.d("gaze_x_pt"), let y = r.d("gaze_y_pt") {
            labels.append(Label(time: r.time, source: r.cells["label_src"] ?? "?", raw: Vec2(x, y), target: t,
                                pose: HeadPose(pitch: r.d("pitch_rad") ?? 0, yaw: r.d("yaw_rad") ?? 0), weight: 1))
        } else if r.kind == "frame", r.cells["hold"] != "1", let m = model, let f = features(r) {
            let v = f.vector(set)
            guard !m.outOfRange(v, features: 0..<2, margin: RidgeModel.lookingAwayMargin) else { continue }
            labels.append(Label(time: r.time, source: "meteor", raw: m.predict(v), target: t, pose: HeadPose(f), weight: 1.0 / 20))
        }
    }
    if !labels.isEmpty {
        let calibrationDistance = poseRows.map(\.distance).reduce(0, +) / Double(poseRows.count)
        typealias Sums = [String: (Double, Double, Double)]
        // [source or pitch bin: (weight, error without, error with)]
        func replay(_ config: GazeAdapterConfig, sides: Bool = false) -> (bySource: Sums, byPitch: Sums, adapter: GazeAdapter) {
            var adapter = GazeAdapter(reference: reference, distanceM: calibrationDistance, config: config,
                                      center: sides ? Vec2(screen.x / 2, screen.y / 2) : nil)
            var bySource: Sums = [:], byPitch: Sums = [:]
            for l in labels.sorted(by: { $0.time < $1.time }) {
                let without = l.raw.distance(to: l.target), with = adapter.correct(l.raw, pose: l.pose).distance(to: l.target)
                let deg = abs(l.pose.pitch - reference.pitch) * 180 / Double.pi
                let bin = deg < 3 ? "pitch within 3°" : deg < 6 ? "pitch 3-6° off" : "pitch over 6° off"
                let s = bySource[l.source] ?? (0, 0, 0)
                bySource[l.source] = (s.0 + l.weight, s.1 + l.weight * without, s.2 + l.weight * with)
                let p = byPitch[bin] ?? (0, 0, 0)
                byPitch[bin] = (p.0 + l.weight, p.1 + l.weight * without, p.2 + l.weight * with)
                adapter.learn(raw: l.raw, target: l.target, pose: l.pose, time: l.time, weight: l.weight)
            }
            return (bySource, byPitch, adapter)
        }
        let base = replay(GazeAdapterConfig())
        print("")
        print("Aim adapter, each label scored before it is learned: mean distance to the target (cm), without -> with.")
        for (name, s) in base.bySource.sorted(by: { $0.key < $1.key }) + base.byPitch.sorted(by: { $0.key < $1.key }) {
            print(name.padding(toLength: 18, withPad: " ", startingAt: 0)
                  + String(format: " %6.1f labels  %5.2f -> %5.2f cm", s.0, s.1 / s.0 / 60, s.2 / s.0 / 60))
        }
        print("Learned \(base.adapter.learned), left out \(base.adapter.rejected) as too far from the aim.")
        // The side terms (GazeAdapterConfig.priorGain) as the app plays the head-frame model: no follow of the head.
        var headConfig = GazeAdapterConfig()
        headConfig.followPitch = 0
        headConfig.followYaw = 0
        let plain = replay(headConfig), sided = replay(headConfig, sides: true)
        print("As the head-frame model plays (no head follow): with the adapter, side terms off -> on (cm).")
        for (name, a) in plain.bySource.sorted(by: { $0.key < $1.key }) {
            guard let b = sided.bySource[name] else { continue }
            print(name.padding(toLength: 18, withPad: " ", startingAt: 0)
                  + String(format: " %6.1f labels  %5.2f -> %5.2f cm", a.0, a.2 / a.0 / 60, b.2 / b.0 / 60))
        }
        // How the starting tilt terms (GazeAdapterConfig.followPitch / followYaw) change the result on this session:
        // the error with the adapter on every label but the check dots, which only warm it up.
        print("Tilt follow sweep, error with the adapter on the game's labels (cm); rows pitch, columns yaw:")
        let yaws = [0.0, 0.5, 1.0]
        print("         " + yaws.map { String(format: "yaw %.1f", $0) }.joined(separator: "  "))
        for pitchFollow in [0.0, 0.5, 1.0, 1.5] {
            let cells = yaws.map { yawFollow -> String in
                var c = GazeAdapterConfig()
                c.followPitch = pitchFollow
                c.followYaw = yawFollow
                let game = replay(c).bySource.filter { $0.key != "check" }.values
                let w = game.map(\.0).reduce(0, +), e = game.map(\.2).reduce(0, +)
                return w > 0 ? String(format: "  %5.2f", e / w / 60) : "      -"
            }
            print(String(format: "pitch %.1f", pitchFollow) + cells.joined(separator: "   "))
        }
    }
}
