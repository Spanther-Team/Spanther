import Foundation

/// The phrase bank of the parent's report (`ReportPlan` in GazeCore): every sentence written beforehand, in RU, KK
/// and EN through strings.json. Game words only: `testThePhraseBankHasNoForbiddenWord` reads this file against the
/// guard's list, so the card's own texts live in ParentReportCard.swift.
enum ParentReportText {
    static func offline(_ f: ReportFacts) -> String {
        ReportPlan.sentences(f).map(sentence).joined(separator: " ")
    }

    static func sentence(_ s: ReportSentence) -> String {
        switch s {
        case .noPlay: return L("На этой неделе игры не было.")
        case .played(let d, let p): return L("За неделю: дней с игрой {0}, игр {1}.", d, p)
        case .bestMode(let m, let f): return L("Лучше всего шёл режим «{0}»: фокус в игре {1} из 100.", PlanLook.name(m), f)
        case .modeUp(let m, let a, let b):
            return L("В режиме «{0}» фокус вырос: было {1}, стало {2}.", PlanLook.name(m), a, b)
        case .modeDown(let m, let a, let b):
            return L("В режиме «{0}» фокус ниже прошлой недели: было {1}, стало {2}. Так бывает, если играть уставшим или в спешке.",
                     PlanLook.name(m), a, b)
        case .checks(let a, let b): return L("Недельный замер: первый {0}, последний {1}.", a, b)
        case .firstCheck(let a): return L("Первый недельный замер: {0}. Следующий покажет, что изменилось.", a)
        case .reaction(let a, let b): return L("Реакция на кротов: было {0} с, стало {1} с.", sec(a), sec(b))
        case .bestTime(.morning): return L("Утром фокус выше: ставьте игру на утро.")
        case .bestTime(.day): return L("Днём фокус выше: ставьте игру на день.")
        case .bestTime(.evening): return L("Вечером фокус выше: ставьте игру на вечер.")
        case .timeWait(let d): return L("Когда фокус выше, станет видно через {0} дн., если играть в разное время дня.", d)
        case .timeSpread: return L("Чтобы увидеть, когда фокус выше, играйте в разное время: утром, днём и вечером.")
        case .planNext(let d): return L("Дальше по плану день {0} из 30.", d)
        case .planDone: return L("План на 30 дней пройден.")
        case .tipMoreDays: return L("Совет: короткая игра почти каждый день лучше одной длинной.")
        case .tipLight: return L("Совет: играйте при хорошем свете и держите телефон прямо перед лицом.")
        }
    }

    private static func sec(_ v: Double) -> String { String(format: "%.2f", v) }
}
