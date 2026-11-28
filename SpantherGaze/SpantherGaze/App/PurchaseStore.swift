import Foundation
import StoreKit

/// The one purchase that opens the whole game (`FullGame`), through StoreKit 2: the product and its price, buying,
/// restoring, the family's shared purchase, refunds. The App Store keeps the purchase; this keeps a copy so the game
/// opens offline at once. Main thread only, like `AppModel`.
final class PurchaseStore: ObservableObject {
    @Published private(set) var product: Product?
    /// Bought on this Apple ID or shared by the family (Family Sharing).
    @Published private(set) var owned = UserDefaults.standard.bool(forKey: "full.owned")
    /// Downloaded before the game was sold (`FullGame.grandfathered`).
    @Published private(set) var grandfathered = UserDefaults.standard.bool(forKey: "full.grandfathered")
    /// A sideloaded test build (`SIDELOAD`, no App Store to buy from) opened without paying.
    @Published private(set) var testerUnlocked = UserDefaults.standard.bool(forKey: "full.tester")
    @Published private(set) var busy = false
    /// What went wrong with the last purchase, for the screen.
    @Published var problem: String?

    var full: Bool { owned || grandfathered || testerUnlocked }

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { @MainActor [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let t) = result {
                    await t.finish()
                }
                await self.refresh()
            }
        }
        Task { @MainActor [weak self] in await self?.refresh() }
    }

    deinit { updates?.cancel() }

    /// Reads the product, what this Apple ID owns, and when the app was first downloaded.
    @MainActor
    func refresh() async {
        if product == nil { product = try? await Product.products(for: [FullGame.productID]).first }
        var has = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == FullGame.productID, t.revocationDate == nil { has = true }
        }
        setOwned(has)
        await checkFirstDownload()
    }

    /// Whether this Apple ID first downloaded the game before it was sold, read once: the first download never
    /// changes. A sideloaded build or the Simulator has no App Store download, and asking for one there brings up
    /// the Apple Account sign-in at every launch, so they skip it.
    @MainActor
    private func checkFirstDownload() async {
        #if !SIDELOAD && !targetEnvironment(simulator)
        guard !grandfathered, !UserDefaults.standard.bool(forKey: "full.originChecked") else { return }
        guard let shared = try? await AppTransaction.shared, case .verified(let a) = shared,
              a.environment == .production else { return }
        UserDefaults.standard.set(true, forKey: "full.originChecked")
        if FullGame.grandfathered(originalBuild: a.originalAppVersion) {
            grandfathered = true
            UserDefaults.standard.set(true, forKey: "full.grandfathered")
        }
        #endif
    }

    /// «Купить»: the App Store's own sheet; the parent confirms there.
    @MainActor
    func buy() async {
        problem = nil
        if product == nil { await refresh() }
        guard let p = product else {
            problem = L("App Store сейчас недоступен. Проверь интернет и попробуй ещё раз.")
            return
        }
        busy = true
        defer { busy = false }
        do {
            switch try await p.purchase() {
            case .success(let result):
                if case .verified(let t) = result {
                    setOwned(true)
                    await t.finish()
                } else {
                    problem = L("App Store не подтвердил покупку. Попробуй ещё раз.")
                }
            case .pending:
                problem = L("Покупка ждёт подтверждения, например от родителя в Семейном доступе.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            problem = L("Не получилось купить. Попробуй ещё раз.")
        }
    }

    /// «Восстановить покупку»: asks the App Store again (it may ask for the Apple ID password).
    @MainActor
    func restore() async {
        problem = nil
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refresh()
        if !full { problem = L("Покупка на этом Apple ID не найдена.") }
    }

    #if SIDELOAD
    /// Sideloaded builds have no App Store purchase: the tester opens the game by hand.
    func unlockForTesting() {
        testerUnlocked = true
        UserDefaults.standard.set(true, forKey: "full.tester")
    }
    #endif

    private func setOwned(_ on: Bool) {
        guard on != owned else { return }
        owned = on
        UserDefaults.standard.set(on, forKey: "full.owned")
    }
}
