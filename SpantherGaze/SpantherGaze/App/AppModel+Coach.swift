import Foundation

// The panther's tips while a game is played by eye (`PantherCoach` in GazeCore, agreed by Aziz 2026-11-29): the
// tracker's own numbers choose the moment, the words are written beforehand (`CoachTipCard`), one tip at a time.
extension AppModel {
    /// The panther watches now: a game played by eye and running, no card over it, not a bot, and not a clinic
    /// child's session (the center's sessions run as the specialist set them).
    var coachWatching: Bool {
        guard coachOn, clinic.playingID == nil, autoplay == nil, !restReminder, !paywallShown else { return false }
        switch route {
        case .game: return mode == .eyes && !gamePaused
        case .winkBeat: return winkBeat.map { $0.byEye && $0.phase == .playing } ?? false
        case .arcade: return arcade.map { $0.byEye && $0.phase == .playing && !$0.paused } ?? false
        default: return false
        }
    }

    /// One tracking frame (host time, s): the coach sees it while a game is played by eye, and the tip on screen
    /// follows it. Out of play the tip goes and the conditions start afresh.
    func coachFrame(time t: Double, faceFound: Bool, light: Double?) {
        guard coachWatching else {
            if coachTip != nil { coachTip = nil }
            coach.idle()
            return
        }
        if let tip = coach.frame(time: t, faceFound: faceFound, distanceCm: faceFound ? faceDistanceCm : nil,
                                 light: light, nightVision: nightVision) {
            coachTip = tip
            logger.arcade(kind: "coach_tip", time: t, game: tip.rawValue)
        } else if coachTip != nil, coach.current(at: t) == nil {
            coachTip = nil
        }
    }
}
