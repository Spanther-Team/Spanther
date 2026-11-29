import Foundation

// The game is bought once (`FullGame`, `PurchaseStore`): the calibration, the warm-up and the plan's first day play
// free; every other play asks for the purchase first. The CI bots and the report shots play without it.
extension AppModel {
    /// The whole game is open: bought, shared by the family, downloaded before it was sold, or a test run.
    var fullGame: Bool {
        #if DEBUG
        if demoReport != nil { return true }
        #endif
        return store.full || autoplay != nil
    }

    /// What opening `mode` asks for: a block of today's plan when the plan opened it, else the mode from the menu.
    func playRequest(_ mode: PlanMode) -> PlayRequest {
        if planBlockOpen, let r = planRun, planBlock?.mode == mode { return .planBlock(day: r.day.number) }
        return .mode(mode)
    }

    /// Whether `request` may play now; when it may not, the purchase screen comes up instead.
    func mayPlay(_ request: PlayRequest) -> Bool {
        if FullGame.allows(request, full: fullGame) { return true }
        planBlockOpen = false
        paywallShown = true
        return false
    }

    /// «Играть пальцем» on the meteors.
    func playMeteorsByFinger() {
        guard mayPlay(playRequest(.meteors)) else { return }
        mode = .touch
        route = .game
    }
}
