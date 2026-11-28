import SwiftUI

/// «Вся игра»: what the one purchase opens, its price from the App Store, buying behind a parents' question, and
/// restoring. Comes up over any screen when a play needs the purchase (`AppModel.mayPlay`).
struct PaywallView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var store: PurchaseStore
    @State private var gate: (a: Int, b: Int, choices: [Int])?
    @State private var gateSeed = UInt64(Date().timeIntervalSince1970)

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
                .onTapGesture { close() }
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("Вся игра SPANTHER")).font(Atlas.display(28)).foregroundStyle(Atlas.ink)
                    Text(L("Первый день плана ты уже можешь сыграть бесплатно. Дальше всё открывает одна покупка."))
                        .font(Atlas.caption)
                        .foregroundStyle(Atlas.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    feature("square.grid.2x2.fill", L("Все режимы: Метеориты, Кроты, Рыбалка, Wink Beat"))
                    feature("calendar", L("План на 30 дней и замер каждую неделю"))
                    feature("sun.max.fill", L("«Когда фокус выше»: утро, день или вечер"))
                    feature("sparkles", L("Новые режимы в обновлениях без доплаты"))
                    feature("person.3.fill", L("Одна покупка на всю семью через Семейный доступ"))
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
        .task { await store.refresh() }
        .onChange(of: store.full) { _, full in if full { close() } }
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

    private var offer: some View {
        VStack(spacing: 12) {
            Text(store.product?.displayPrice ?? L("Цена из App Store"))
                .font(Atlas.display(34))
                .foregroundStyle(Atlas.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(L("Один раз, без подписки")).font(Atlas.caption.weight(.bold)).foregroundStyle(Atlas.inkSoft)
            Button {
                gateSeed &+= 1
                gate = FullGame.gateQuestion(seed: gateSeed)
            } label: {
                if store.busy { ProgressView() } else { Text(L("Купить")) }
            }
            .buttonStyle(AtlasPrimaryButton(fill: Atlas.gold))
            .disabled(store.busy)
            Button { Task { await store.restore() } } label: {
                Text(L("Восстановить покупку"))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
                .buttonStyle(AtlasSecondaryButton())
                .disabled(store.busy)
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
                            Task { await store.buy() }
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
