import Foundation
import StoreKit

/// The subscription that opens the whole game (`FullGame`), through StoreKit 2: the subscriptions and their prices,
/// the free trial if the App Store offers one, subscribing, restoring, the family's shared subscription, refunds and
/// renewals. The App Store keeps the subscription; this keeps when it runs out, so the game opens at once at launch.
/// Main thread only, like `AppModel`.
final class PurchaseStore: ObservableObject {
    /// The subscriptions App Store Connect has (`FullGame.subscriptionIDs`), monthly first.
    @Published private(set) var products: [Product] = []
    /// The subscriptions whose introductory offer (a free trial week) this Apple ID can still take.
    @Published private(set) var trialEligible: Set<String> = []
    /// When the subscription (own or shared by the family) runs out; nil: none.
    @Published private(set) var expires: Date? = {
        let t = UserDefaults.standard.double(forKey: "sub.expires")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }()
    /// Downloaded before the game was sold (`FullGame.grandfathered`).
    @Published private(set) var grandfathered = UserDefaults.standard.bool(forKey: "full.grandfathered")
    /// A sideloaded test build (`SIDELOAD`, no App Store to buy from) opened without paying.
    @Published private(set) var testerUnlocked = UserDefaults.standard.bool(forKey: "full.tester")
    @Published private(set) var busy = false
    /// What went wrong with the last attempt, for the screen.
    @Published var problem: String?

    var subscribed: Bool {
        FullGame.subscriptionActive(expires: expires?.timeIntervalSince1970, now: Date().timeIntervalSince1970)
    }
    var full: Bool { subscribed || grandfathered || testerUnlocked }

    private var updates: Task<Void, Never>?

    init() {
        // Renewals, cancellations, refunds and Ask to Buy approvals arrive here, also while the app is closed.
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

    /// Reads the subscriptions, the trial this Apple ID may take, what it has now, and when the app was first
    /// downloaded.
    @MainActor
    func refresh() async {
        if products.isEmpty {
            let found = (try? await Product.products(for: FullGame.subscriptionIDs)) ?? []
            products = found.sorted { FullGame.order($0.id) < FullGame.order($1.id) }
        }
        var eligible = Set<String>()
        for p in products where p.subscription?.introductoryOffer != nil {
            if await p.subscription?.isEligibleForIntroOffer == true { eligible.insert(p.id) }
        }
        trialEligible = eligible
        var latest: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, FullGame.subscriptionIDs.contains(t.productID),
                  t.revocationDate == nil, let end = t.expirationDate else { continue }
            latest = max(latest ?? end, end)
        }
        setExpires(latest)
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

    /// «Оформить подписку»: the App Store's own sheet; the parent confirms there.
    @MainActor
    func subscribe(_ product: Product?) async {
        problem = nil
        if products.isEmpty { await refresh() }
        guard let p = product ?? products.first else {
            problem = L("App Store сейчас недоступен. Проверь интернет и попробуй ещё раз.")
            return
        }
        busy = true
        defer { busy = false }
        do {
            switch try await p.purchase() {
            case .success(let result):
                if case .verified(let t) = result {
                    await t.finish()
                    await refresh()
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
            problem = L("Не получилось оформить подписку. Попробуй ещё раз.")
        }
    }

    /// «Восстановить покупки»: asks the App Store again (it may ask for the Apple ID password).
    @MainActor
    func restore() async {
        problem = nil
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refresh()
        if !full { problem = L("Подписка на этом Apple ID не найдена.") }
    }

    #if SIDELOAD
    /// Sideloaded builds have no App Store to subscribe from: the tester opens the game by hand.
    func unlockForTesting() {
        testerUnlocked = true
        UserDefaults.standard.set(true, forKey: "full.tester")
    }
    #endif

    private func setExpires(_ date: Date?) {
        guard date != expires else { return }
        expires = date
        UserDefaults.standard.set(date?.timeIntervalSince1970 ?? 0, forKey: "sub.expires")
    }
}

/// The words for a subscription's period and free trial, from what the App Store says about it.
enum SubscriptionText {
    /// «999 ₸ в месяц».
    static func price(_ p: Product) -> String {
        guard let period = p.subscription?.subscriptionPeriod else { return p.displayPrice }
        return L("{0} {1}", p.displayPrice, per(period))
    }

    static func per(_ period: Product.SubscriptionPeriod) -> String {
        switch (period.unit, period.value) {
        case (.day, 7), (.week, 1): return L("в неделю")
        case (.month, 1): return L("в месяц")
        case (.month, 3): return L("за 3 месяца")
        case (.month, 6): return L("за полгода")
        case (.year, 1): return L("в год")
        default: return ""
        }
    }

    /// «Первая неделя бесплатно» when the App Store offers this Apple ID a free trial of `p`; nil otherwise.
    static func trial(_ p: Product, eligible: Bool) -> String? {
        guard eligible, let offer = p.subscription?.introductoryOffer, offer.paymentMode == .freeTrial else { return nil }
        switch (offer.period.unit, offer.period.value * offer.periodCount) {
        case (.day, 3): return L("Первые 3 дня бесплатно")
        case (.day, 7), (.week, 1): return L("Первая неделя бесплатно")
        case (.day, 14), (.week, 2): return L("Первые 2 недели бесплатно")
        case (.month, 1): return L("Первый месяц бесплатно")
        default: return L("Сначала бесплатный пробный период")
        }
    }
}
