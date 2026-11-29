import SwiftUI

/// The parent's report in words, over the plan: the week in a few sentences from the game's numbers. The phrase-bank
/// text shows at once; a signed-in adult may ask the AI to word it, after the parents' question. The AI's text shows
/// only when `ReportGuard` passes it, else the phrase-bank one stays with a line saying why.
struct ParentReportCard: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountModel
    @Binding var shown: Bool
    @State private var facts: ReportFacts?
    @State private var aiText: String?
    @State private var busy = false
    @State private var note: String?
    @State private var gate: (a: Int, b: Int, choices: [Int])?
    @State private var gateSeed = UInt64(Date().timeIntervalSince1970)

    var body: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
                .onTapGesture { shown = false }
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card.padding(.vertical, 12) }
            }
        }
        .onAppear { if facts == nil { facts = app.reportFacts() } }
    }

    private var card: some View {
        let f = facts ?? app.reportFacts()
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "text.quote")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Atlas.sky)
                Text(L("Неделя в игре")).font(Atlas.display(26)).foregroundStyle(Atlas.ink)
            }
            Text(aiText ?? ParentReportText.offline(f))
                .font(Atlas.body)
                .foregroundStyle(Atlas.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text(aiText == nil
                 ? L("Собрано по цифрам игры за 7 дней. Это отчёт об игре, а не оценка здоровья.")
                 : L("Текст написал ИИ по цифрам игры за 7 дней, без имени игрока. Это отчёт об игре, а не оценка здоровья."))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Atlas.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(note)
                    .font(Atlas.caption)
                    .foregroundStyle(Atlas.vermilion)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let g = gate { parentsQuestion(g, f) } else { buttons(f) }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .atlasPlate(padding: 20, accent: Atlas.sky)
        .kineticEntrance()
        .padding(.horizontal, 24)
    }

    private func buttons(_ f: ReportFacts) -> some View {
        HStack(spacing: 12) {
            Button { shown = false } label: { Text(L("Готово")) }
                .buttonStyle(AtlasPrimaryButton())
                .frame(width: 130)
            if aiText == nil, f.plays > 0 {
                if account.session != nil {
                    Button {
                        gateSeed &+= 1
                        gate = FullGame.gateQuestion(seed: gateSeed)
                    } label: {
                        if busy { ProgressView() } else { Label(L("Написать с ИИ"), systemImage: "sparkles") }
                    }
                    .buttonStyle(AtlasSecondaryButton())
                    .disabled(busy)
                } else {
                    Text(L("Текст от ИИ можно получить, когда взрослый вошёл в аккаунт."))
                        .font(Atlas.caption)
                        .foregroundStyle(Atlas.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The same question as before a subscription: the AI is asked by an adult.
    private func parentsQuestion(_ g: (a: Int, b: Int, choices: [Int]), _ f: ReportFacts) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Для взрослых")).font(Atlas.caption.weight(.bold)).foregroundStyle(Atlas.inkSoft)
            Text(L("Сколько будет {0} × {1}?", g.a, g.b))
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(Atlas.ink)
            HStack(spacing: 8) {
                ForEach(g.choices, id: \.self) { c in
                    Button { answer(c, g, f) } label: { Text("\(c)").monospacedDigit() }
                        .buttonStyle(AtlasSecondaryButton())
                }
                Button(L("Назад")) { gate = nil }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Atlas.inkSoft)
                    .frame(minHeight: 44)
            }
        }
    }

    private func answer(_ c: Int, _ g: (a: Int, b: Int, choices: [Int]), _ f: ReportFacts) {
        guard c == g.a * g.b else {
            gateSeed &+= 7
            gate = FullGame.gateQuestion(seed: gateSeed)
            return
        }
        gate = nil
        busy = true
        note = nil
        Task {
            let r = await app.aiReport(f)
            busy = false
            switch r {
            case .text(let t): aiText = t
            case .limit: note = L("Отчётов от ИИ на сегодня больше нет, завтра можно снова.")
            case .rejected: note = L("Текст от ИИ не прошёл проверку, поэтому показан отчёт по шаблону.")
            case .failed: note = L("ИИ сейчас не ответил, показан отчёт по шаблону.")
            }
        }
    }
}
