import Foundation

// The whole game is free now (`FullGame.freeForEveryone`), so nothing below asks for a purchase. With that off,
// the whole game is a subscription (`FullGame`, `PurchaseStore`): the calibration, the warm-up and meteor levels 1 to
// 3 play free; every other play asks for the subscription first. The CI bots and the report shots play without it.
extension AppModel {
    /// The whole game is open: free for everyone, subscribed (or shared by the family), downloaded before it was sold, an admin's,
    /// tester's or premium account signed in, or a test run.
    var fullGame: Bool {
        #if DEBUG
        if demoReport != nil { return true }
        #endif
        return FullGame.freeForEveryone || store.full || account.opensWholeGame || autoplay != nil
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
