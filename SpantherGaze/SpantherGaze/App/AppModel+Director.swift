import Foundation
import QuartzCore

// The AI difficulty director (GazeCore FlowDirector, Aziz agreed 2026-11-29): each player's skill per mode, kept with
// their progress so it goes with the account, and the director a round plays with.
extension AppModel {
    private static let directorKey = "director.v1"

    private var directorBook: DirectorBook {
        get {
            DirectorBook(json: profiles.active != nil ? profiles.progress(Self.directorKey)
                                                     : UserDefaults.standard.string(forKey: Self.directorKey))
        }
        set {
            guard let j = newValue.json() else { return }
            if profiles.active != nil { profiles.setProgress(Self.directorKey, j) } else {
                UserDefaults.standard.set(j, forKey: Self.directorKey)
            }
        }
    }

    /// The director for a round of `mode`, nil when it stays out: switched off in the settings, the weekly control
    /// check (same pace every week), a CI bot, a clinic child (the clinic's rules) or the report screenshots.
    func director(for mode: PlanMode, control: Bool, bot: Bool) -> FlowDirector? {
        guard directorOn, !control, !bot, clinic.playingID == nil else { return nil }
        #if DEBUG
        if demoReport != nil { return nil }
        #endif
        return directorBook.director(mode).forNewRound()
    }

    /// The director's tempo after a meteor, in the reaction column of a `director_tempo` row of the session file.
    func logDirectorTempo(_ tempo: Double, game: String) {
        logger.arcade(kind: "director_tempo", time: CACurrentMediaTime(), game: game, reaction: tempo)
    }

    /// What the director learned in a round, kept for the player's next one.
    func keepDirector(_ d: FlowDirector, for mode: PlanMode) {
        guard clinic.playingID == nil else { return }
        var b = directorBook
        b.set(d, for: mode)
        directorBook = b
    }
}
