import StoreKit
import SwiftUI

/// «Вся игра»: what the subscription opens, its price and free trial from the App Store, subscribing behind a
/// parents' question, restoring, and the terms App Review asks for (guideline 3.1.2: price and period, auto-renewal,
/// Terms of Use and Privacy Policy links). Comes up over any screen when a play needs it (`AppModel.mayPlay`).
struct PaywallView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var store: PurchaseStore
    @State private var gate: (a: Int, b: Int, choices: [Int])?
    @State private var gateSeed = UInt64(Date().timeIntervalSince1970)
    /// The subscription the parent picked before the question.
    @State private var chosen: Product?

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
                .onTapGesture { close() }
            // In Russian and English the card fits a 6.1-inch screen; in Kazakh, on the iPhone SE or with large text it
            // scrolls, and the links stay in sight next to the buttons.
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card.padding(.vertical, 12) }
            }
        }
        .task { await store.refresh() }
        .onChange(of: app.fullGame) { _, full in if full { close() } }
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Вся игра SPANTHER")).font(Atlas.display(28)).foregroundStyle(Atlas.ink)
                Text(L("Без подписки открыты калибровка, разминка и 3 уровня Метеоритов. Всё остальное открывает подписка."))
                    .font(Atlas.caption)
                    .foregroundStyle(Atlas.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                feature("square.grid.2x2.fill", L("Все режимы: Метеориты, Кроты, Рыбалка, Wink Beat"))
                feature("calendar", L("План на 30 дней и замер каждую неделю"))
                feature("sun.max.fill", L("«Когда фокус выше»: утро, день или вечер"))
                feature("text.quote", L("Отчёт для родителей: неделя игры словами"))
                feature("person.3.fill", L("Одна подписка на всю семью"))
                renewal
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 12) {
                if let g = gate {
                    parentsQuestion(g)
                } else {
                    offer
                }
            }
            .frame(width: 250)
        }
        .frame(maxWidth: 680)
        .atlasPlate(padding: 20, accent: Atlas.gold)
        .kineticEntrance()
        .padding(.horizontal, 24)
    }

    private func feature(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Atlas.emerald)
                .frame(width: 22)
            Text(text).font(.system(size: 15, weight: .semibold)).foregroundStyle(Atlas.ink)
        }
    }

    /// The subscriptions with their prices, the free trial if this Apple ID may take it, restore, not now.
    private var offer: some View {
        VStack(spacing: 10) {
            if store.products.isEmpty {
                // No answer from the App Store yet (or no network): the button asks again when pressed.
                Text(L("Цена из App Store")).font(Atlas.title).foregroundStyle(Atlas.ink)
                subscribeButton(nil, trial: nil)
            } else {
                ForEach(store.products, id: \.id) { p in
                    let trial = SubscriptionText.trial(p, eligible: store.trialEligible.contains(p.id))
                    VStack(spacing: 4) {
                        Text(SubscriptionText.price(p))
                            .font(Atlas.display(p.id == FullGame.monthlyID ? 28 : 22))
                            .foregroundStyle(Atlas.ink)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        if let trial {
                            Text(trial).font(Atlas.caption.weight(.bold)).foregroundStyle(Atlas.emerald)
                        }
                        subscribeButton(p, trial: trial)
                    }
                }
            }
            Button { Task { await store.restore() } } label: {
                Text(L("Восстановить покупки"))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
                .buttonStyle(AtlasSecondaryButton())
                .disabled(store.busy)
            links
            if let p = store.problem {
                Text(p).font(Atlas.caption).foregroundStyle(Atlas.vermilion).fixedSize(horizontal: false, vertical: true)
            }
            #if SIDELOAD
            Button(L("Тестовая сборка: открыть без оплаты")) { store.unlockForTesting() }
                .font(Atlas.caption.weight(.bold))
                .foregroundStyle(Atlas.sky)
                .frame(minHeight: 44)
            #endif
            Button(L("Не сейчас")) { close() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Atlas.inkSoft)
                .frame(minHeight: 44)
        }
    }

    /// «Оформить подписку», or «Попробовать бесплатно» with a trial: first the parents' question, then the App Store.
    private func subscribeButton(_ p: Product?, trial: String?) -> some View {
        Button {
            chosen = p
            gateSeed &+= 1
            gate = FullGame.gateQuestion(seed: gateSeed)
        } label: {
            if store.busy { ProgressView() } else {
                Text(trial == nil ? L("Оформить подписку") : L("Попробовать бесплатно"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
            }
        }
        .buttonStyle(AtlasPrimaryButton(fill: Atlas.gold))
        .disabled(store.busy)
    }

    /// The renewal terms App Review looks for under a subscription.
    private var renewal: some View {
        Text(L("Подписка продлевается сама, если не отменить её хотя бы за 24 часа до конца периода. Оплата списывается с Apple ID. Отменить можно в настройках Apple ID, в разделе «Подписки»."))
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Atlas.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
    }

    /// Terms of Use and the Privacy Policy, under the buttons: App Review looks for them in the purchase screen, and
    /// here they show without scrolling in every language. A yearly subscription, if App Store Connect gets one,
    /// makes this column long enough to scroll on a 6.1-inch screen.
    private var links: some View {
        VStack(spacing: 0) {
            Link(L("Условия использования"), destination: Self.termsURL)
                .frame(minHeight: 30)
            Link(L("Политика конфиденциальности"), destination: MenuView.privacyPolicyURL)
                .frame(minHeight: 30)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Atlas.ink)
        .underline()
        .multilineTextAlignment(.center)
    }

    /// Apple's standard licence agreement (App Store Connect uses it when the app has no EULA of its own).
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    /// A question only an adult answers quickly, before the App Store's sheet: children do not buy by accident.
    private func parentsQuestion(_ g: (a: Int, b: Int, choices: [Int])) -> some View {
        VStack(spacing: 10) {
            Text(L("Для взрослых")).font(Atlas.title).foregroundStyle(Atlas.ink)
            Text(L("Сколько будет {0} × {1}?", g.a, g.b))
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(Atlas.ink)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(g.choices, id: \.self) { c in
                    Button {
                        if c == g.a * g.b {
                            gate = nil
                            Task { await store.subscribe(chosen) }
                        } else {
                            gateSeed &+= 7
                            gate = FullGame.gateQuestion(seed: gateSeed)
                        }
                    } label: { Text("\(c)").monospacedDigit() }
                    .buttonStyle(AtlasSecondaryButton())
                }
            }
            Button(L("Назад")) { gate = nil }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Atlas.inkSoft)
                .frame(minHeight: 44)
        }
    }

    private func close() {
        gate = nil
        store.problem = nil
        app.paywallShown = false
    }
}
