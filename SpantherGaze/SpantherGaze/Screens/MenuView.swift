import QuartzCore
import StoreKit
import SwiftUI

/// The main menu in the atlas look: the mark, the child's sessions and the settings in the top row, the three games
/// side by side under it, the living garden behind (RootView draws it). The switches live in a sheet behind the
/// gear, so the games keep the whole screen.
struct MenuView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var startGate: StartGate
    /// The report sheet: the summary of the play that just ended, or the child's history.
    @State private var report: ReportPage?
    /// The victory screen of the play that just ended, and the report that follows it.
    @State private var victory: VictoryShown?
    @State private var reportAfterVictory: SessionSummary?
    @State private var showSettings = false
    /// The wink test was asked for in the settings: it opens once their sheet has closed.
    @State private var winkTestAsked = false
    /// The sync check was asked for in the settings: it opens once their sheet has closed.
    @State private var syncCheckAsked = false
    @State private var showProfiles = false
    /// A player picked or added on the players' sheet: their calibration comes once the sheet has closed.
    @State private var pendingPick: UUID?
    @State private var pendingAdd: (name: String, avatar: Int)?

    var body: some View {
        // The smallest screens (iPhone SE, 4.7") cannot fit the whole menu with a warning on it: there it
        // scrolls instead of clipping the title and the footer.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .sheet(item: $report) { page in ReportSheet(page: page).environmentObject(app) }
        .fullScreenCover(item: $victory, onDismiss: {
            guard let s = reportAfterVictory else { return }
            reportAfterVictory = nil
            report = .summary(s)
        }) { v in
            VictoryView(summary: v.summary, award: v.award) { victory = nil }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            if syncCheckAsked {
                syncCheckAsked = false
                app.route = .syncCheck
            }
            guard winkTestAsked else { return }
            winkTestAsked = false
            app.beginWinkTest()
        }) {
            SettingsSheet(onWinkTest: {
                winkTestAsked = true
                showSettings = false
            }, onSyncCheck: {
                syncCheckAsked = true
                showSettings = false
            })
            .environmentObject(app)
        }
        .sheet(isPresented: $showProfiles, onDismiss: {
            if let id = pendingPick {
                pendingPick = nil
                app.pick(profile: id)
            }
            if let new = pendingAdd {
                pendingAdd = nil
                app.addProfile(name: new.name, avatar: new.avatar)
            }
        }) {
            ProfilesSheet(profiles: app.profiles, clinic: app.clinic, account: app.account,
                          onPick: { pendingPick = $0 }, onAdd: { pendingAdd = (name: $0, avatar: $1) })
        }
        .onAppear {
            // After a play ends: the sheet waits for the menu to be on screen.
            DispatchQueue.main.async { showLastSummary() }
            #if DEBUG
            if app.demoReport == "history" { DispatchQueue.main.async { report = .history } }
            if app.demoReport == "settings" { DispatchQueue.main.async { showSettings = true } }
            if AccountModel.debugStep != nil { DispatchQueue.main.async { showProfiles = true } }
            #endif
        }
        .onChange(of: app.lastSummary) { _ in showLastSummary() }
    }

    private func showLastSummary() {
        guard let s = app.lastSummary else { return }
        app.lastSummary = nil
        #if DEBUG
        // The report shots with made-up plays go straight to the report.
        if app.demoReport != nil {
            report = .summary(s)
            return
        }
        #endif
        // After a play: its victory first, then its report.
        reportAfterVictory = s
        victory = VictoryShown(summary: s, award: app.victory(for: s))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if app.planCounts { planBanner }
            // Three plates of one height: the tallest text sets it, and the buttons line up along the bottom.
            HStack(alignment: .top, spacing: 12) {
                meteorPlate
                winkBeatPlate
                arcadePlate
                pursuitPlate
            }
            .fixedSize(horizontal: false, vertical: true)
            warnings
            footer
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(since: app.launchTime)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("SPANTHER")
                    .font(Atlas.wordmark(24))
                    .tracking(6)
                    .foregroundStyle(Atlas.ink)
                // The tagline on an ink banner thrown on the slant.
                Text(L("Игры, в которые играют взглядом"))
                    .font(Atlas.caption.weight(.bold))
                    .foregroundStyle(Atlas.cream)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Slant(lean: 6).fill(Atlas.ink))
            }
            // The name keeps its whole width; the sessions button takes what is left.
            .layoutPriority(1)
            // Who plays, a new calibration, and the child's sessions with the code they are saved under; just the
            // icons where the row is narrow.
            // Before the purchase, «Вся игра» goes last; where the row is too narrow for it (the iPhone SE) it stays
            // off the header, and any mode still opens the purchase.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    profileChip(withName: true)
                    calibrationButton(withTitle: true)
                    sessionsButton(withTitle: true)
                    fullGameChip(withTitle: true)
                }
                HStack(spacing: 12) {
                    profileChip(withName: true)
                    calibrationButton(withTitle: false)
                    sessionsButton(withTitle: true)
                    fullGameChip(withTitle: true)
                }
                HStack(spacing: 12) {
                    profileChip(withName: true)
                    calibrationButton(withTitle: false)
                    sessionsButton(withTitle: false)
                    fullGameChip(withTitle: true)
                }
                HStack(spacing: 12) {
                    profileChip(withName: false)
                    calibrationButton(withTitle: false)
                    sessionsButton(withTitle: false)
                    fullGameChip(withTitle: false)
                }
                HStack(spacing: 12) {
                    profileChip(withName: false)
                    calibrationButton(withTitle: false)
                    sessionsButton(withTitle: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            // The clinic: «Кто играет?», the session's probe, and behind Face ID the profiles and charts.
            Button { app.route = .clinic } label: {
                Image(systemName: "person.crop.square")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Atlas.ink)
                    .frame(width: 44, height: 44)
                    .atlasChip()
            }
            .accessibilityLabel(L("Кто играет"))
            languageChip
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Atlas.ink)
                    .frame(width: 44, height: 44)
                    .atlasChip()
            }
            .accessibilityLabel(L("Настройки"))
        }
    }

    /// Before the purchase: the way to buy the whole game. Nothing once it is bought.
    @ViewBuilder
    private func fullGameChip(withTitle: Bool) -> some View {
        if !app.fullGame {
            Button { app.paywallShown = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "lock.open.fill")
                    if withTitle { Text(L("Вся игра")).lineLimit(1) }
                }
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Atlas.ink)
                .padding(.horizontal, withTitle ? 12 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .atlasChip(fill: Atlas.gold)
                .fixedSize()
            }
            .accessibilityLabel(L("Открыть всю игру"))
        }
    }

    /// The app's language: the short name of the one in use on the chip, the three in their own words behind it.
    /// A new one builds every screen again (`RootView`).
    private var languageChip: some View {
        Menu {
            ForEach(GateLanguage.allCases) { l in
                Button { startGate.language = l } label: {
                    if l == startGate.language {
                        Label(l.name, systemImage: "checkmark")
                    } else {
                        Text(l.name)
                    }
                }
            }
        } label: {
            Text(startGate.language.short)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(Atlas.ink)
                .frame(width: 44, height: 44)
                .atlasChip()
        }
        .accessibilityLabel(L("Язык"))
        .accessibilityValue(startGate.language.name)
    }

    /// Who plays now: the player's badge, or the clinic child's code. Opens the players.
    private func profileChip(withName: Bool) -> some View {
        ProfileChip(profiles: app.profiles, clinic: app.clinic, withName: withName) { showProfiles = true }
    }

    /// Why play offers a new calibration (`AppModel.calibrationAdvice`), for the calibration's intro.
    private var adviceReason: CalibrationPolicy.Reason? {
        app.calibrationAdvice.map { $0 == .otherGrip ? .otherGrip : .poorAccuracy }
    }

    /// A new calibration for the session, when the player sits or holds the phone differently. Every mode plays on
    /// the session's one calibration (`AppModel.calibration`); without one, or when play found it no longer fits,
    /// it says so in vermilion. Hidden where the iPhone cannot track a face.
    @ViewBuilder private func calibrationButton(withTitle: Bool) -> some View {
        if app.eyeTrackingSupported {
            let has = app.calibration != nil
            let fits = has && app.calibrationAdvice == nil
            Button { app.beginCalibration(then: .menu, reason: adviceReason) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "scope")
                    if withTitle { Text(has ? L("Перекалибровать") : L("Откалибровать")).lineLimit(1) }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(fits ? Atlas.ink : Atlas.vermilion)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .atlasChip(border: fits ? Atlas.ink : Atlas.vermilion)
                .fixedSize()
            }
            .accessibilityLabel(has ? L("Перекалибровать") : L("Откалибровать"))
        }
    }

    private func sessionsButton(withTitle: Bool) -> some View {
        let code = app.currentChildCode
        return Button { report = .history } label: {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                if withTitle { Text(code.isEmpty ? L("Занятия") : L("Занятия · {0}", code)).lineLimit(1) }
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Atlas.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .atlasChip()
            .fixedSize()
        }
        .accessibilityLabel(code.isEmpty ? L("Занятия") : L("Занятия ребёнка {0}", code))
    }

    /// One game: its small moving picture and name, what to do in a sentence or two, and its buttons at the bottom.
    private func plate<Art: View, Actions: View>(_ title: String, _ text: String, accent: Color, order: Int,
                                                 @ViewBuilder art: () -> Art,
                                                 @ViewBuilder actions: () -> Actions) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                art()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                Text(title).font(Atlas.title).foregroundStyle(Atlas.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(text)
                .font(Atlas.caption)
                .foregroundStyle(Atlas.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 8) { actions() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .atlasPlate(padding: 12, accent: accent)
        .kineticEntrance(order: order)
    }

    /// A button's words on one line; they shrink a little on a narrow plate instead of breaking.
    private func buttonText(_ s: String) -> some View {
        Text(s).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 12)
    }

    /// The small square button that plays the same game by finger.
    private func fingerButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "hand.point.up.left") }
            .buttonStyle(AtlasSecondaryButton())
            .frame(width: 48)
            .accessibilityLabel(label)
    }

    private var meteorPlate: some View {
        plate(L("Метеориты"),
              app.decoysOn
              ? L("Держи взгляд на метеорите, пока он не сгорит. Красные знаки пропускай. Кончилась энергия? Моргни 3\u{00A0}раза.")
              : L("Держи взгляд на метеорите, пока он не сгорит. Кончилась энергия? Моргни 3\u{00A0}раза."),
              accent: Atlas.gold, order: 1,
              art: { MeteorVignette() },
              actions: {
                  Button { app.playMeteorsByEye() } label: { buttonText(L("Играть глазами")) }
                      .buttonStyle(AtlasPrimaryButton())
                      .disabled(!app.eyeTrackingSupported)
                  fingerButton(L("Играть пальцем")) { app.playMeteorsByFinger() }
              })
    }

    /// Wink Beat took the rhythm game's place (Aziz, 2026-11-26). The old rhythm screens stay in the code for the
    /// CI run and the reports, without a way in from the menu.
    private var winkBeatPlate: some View {
        plate("Wink Beat", L("Круги вспыхивают в такт музыке. Посмотри на круг и моргни, когда кольцо сойдётся с ним."),
              accent: Atlas.sky, order: 2,
              art: { NoteVignette() },
              actions: {
                  Button { app.openWinkBeat() } label: { buttonText(L("Играть глазами")) }
                      .buttonStyle(AtlasPrimaryButton(fill: Atlas.gold))
                      .disabled(!app.eyeTrackingSupported)
                  fingerButton(L("Играть пальцем")) { app.openWinkBeat(byEye: false) }
              })
    }

    /// The blink arcades in 3D (Aziz, 2026-11-27). Played by eye where the phone tracks faces, else by finger.
    private var arcadePlate: some View {
        plate(L("Аркады"), L("Моргни по кроту, когда он вылезет из норы. Или поймай рыбу: смотри, пока не клюнет, и моргни."),
              accent: Atlas.energy, order: 3,
              art: { ArcadeVignette() },
              actions: {
                  Button { app.openArcade(.moles) } label: { buttonText(L("Кроты")) }
                      .buttonStyle(AtlasPrimaryButton(fill: Atlas.energy))
                  Button { app.openArcade(.fishing) } label: { buttonText(L("Рыбалка")) }
                      .buttonStyle(AtlasPrimaryButton(fill: Atlas.sky))
              })
    }

    /// The 30-day plan in one row: today's day and its minutes, or that today is done; opens the plan.
    private var planBanner: some View {
        let today = app.planToday
        let day = app.planDayShown
        let line: String = app.planComplete ? L("Все 30 дней пройдены")
            : today.doneToday ? L("Сегодня готово. Завтра день {0}", min(DailyPlan.length, today.number + 1))
            : day.isControl ? L("День {0} из 30 · около {1} мин · замер недели", day.number, day.minutes)
            : L("День {0} из 30 · около {1} мин", day.number, day.minutes)
        return Button { app.openPlan() } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Atlas.ink)
                Text(L("План на 30 дней")).font(.system(size: 17, weight: .heavy, design: .rounded))
                Text(line).font(Atlas.caption.weight(.semibold)).foregroundStyle(Atlas.inkSoft).lineLimit(1)
                Spacer(minLength: 8)
                Text(today.doneToday ? L("Открыть") : L("Тренировка дня"))
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(InkSlab(shape: Slant(), fill: today.doneToday ? Atlas.paper : Atlas.emerald, depth: 3))
            }
            .foregroundStyle(Atlas.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .atlasChip()
        }
        .buttonStyle(.plain)
        .kineticEntrance(order: 0)
    }

    private var pursuitPlate: some View {
        plate(L("Разминка"), L("Минута для глаз: следи за точкой, пока она плывёт по экрану."),
              accent: Atlas.emerald, order: 4,
              art: { PursuitVignette() },
              actions: {
                  Button { app.openPursuit(byEye: true) } label: { buttonText(L("Начать")) }
                      .buttonStyle(AtlasPrimaryButton())
                      .disabled(!app.eyeTrackingSupported)
                  fingerButton(L("Разминка пальцем")) { app.openPursuit(byEye: false) }
              })
    }

    /// A refused camera never gets this far: the start screen keeps the menu locked until it is allowed.
    @ViewBuilder private var warnings: some View {
        // Play found that the player's calibration no longer fits: the next one is a tap away.
        if app.eyeTrackingSupported, let why = app.calibrationAdvice {
            HStack(spacing: 12) {
                Image(systemName: "scope")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Atlas.vermilion)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Нужна новая калибровка"))
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(Atlas.ink)
                    Text(why == .otherGrip
                         ? L("Телефон держат дальше или ближе, чем при калибровке.")
                         : L("В игре взгляд стал читаться хуже, чем после калибровки."))
                        .font(Atlas.caption)
                        .foregroundStyle(Atlas.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button { app.beginCalibration(then: .menu, reason: adviceReason) } label: { Text(L("Откалибровать")) }
                    .buttonStyle(AtlasPrimaryButton())
                    .frame(width: 190)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(InkSlab(shape: RoundedRectangle(cornerRadius: 14), fill: Atlas.cream, depth: 3))
        }
        if !app.eyeTrackingSupported {
            Text(L("Этот iPhone не поддерживает отслеживание лица (нужен TrueDepth или чип A12 и новее). Доступна игра пальцем."))
                .font(Atlas.caption)
                .foregroundStyle(Atlas.vermilion)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The privacy policy on the SPANTHER website (site/ in this repo), in the interface's language. The Kazakh page
    /// shows the Russian text for now.
    static var privacyPolicyURL: URL {
        let page: String
        switch Loc.language {
        case .ru: page = "privacy/"
        case .kk: page = "kk/privacy/"
        case .en: page = "en/privacy/"
        }
        return URL(string: "https://spanther.vercel.app/" + page)!
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(L("Изображение с камеры остаётся на телефоне."))
                .font(Atlas.caption)
                .foregroundStyle(Atlas.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            // App Review 5.1.1: the privacy policy must be reachable inside the app, not only on the store page.
            Link(L("Политика конфиденциальности"), destination: Self.privacyPolicyURL)
                .font(Atlas.caption.weight(.semibold))
                .foregroundStyle(Atlas.ink)
                .frame(minHeight: 44)
        }
        // A cream sign over the grass, so the line stays readable where the grass reaches it (iPhone SE).
        .padding(.horizontal, 18)
        .background(InkSlab(shape: Slant(lean: 8), fill: Atlas.paper, depth: 3))
    }
}

/// The switches, in a sheet behind the menu's gear: what the games are like on the left, the camera and the gaze
/// on the right, the tools under them.
private struct SettingsSheet: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    /// Asks the menu to open the wink test once this sheet has closed.
    let onWinkTest: () -> Void
    /// The same for Wink Beat's sound sync check.
    let onSyncCheck: () -> Void
    @State private var manageSubscription = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(L("Настройки")).font(Atlas.display(28)).foregroundStyle(Atlas.ink)
                Spacer()
                Button { dismiss() } label: { Text(L("Готово")) }
                    .buttonStyle(AtlasPrimaryButton())
                    .frame(width: 130)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 24) {
                        column(L("Игры")) {
                            setting(L("ИИ-режиссёр"), L("Держит попадания около 75%: спокойнее, если трудно, быстрее, если легко. Недельный замер не меняет."),
                                    $app.directorOn, divider: true)
                            setting(L("Подсказки пантеры"), L("Пантерёнок подскажет, если темно или телефон слишком близко или далеко."),
                                    $app.coachOn, divider: true)
                            setting(L("Мелкие цели"), smallTargetsHint, $app.smallTargets, divider: true)
                            setting(L("Красные знаки"), L("В метеоритах летят знаки, на которые нельзя смотреть. Ошибки считаются."),
                                    $app.decoysOn, divider: true)
                            setting(L("Музыка в метеоритах"), L("Тихий фон без ударных. Кнопка звука есть и в самой игре."),
                                    $app.musicOn, divider: false)
                        }
                        column(L("Камера и взгляд")) {
                            setting(L("Ночное зрение"), L("Для тёмной комнаты: экран подсвечивает лицо на полной яркости."),
                                    $app.nightVision, divider: true)
                            setting(L("Зрачки через Vision"), app.nightVision ? L("Выключены ночным зрением.") : L("Точнее при хорошем свете."),
                                    $app.usePupils, divider: true)
                                .disabled(app.nightVision)
                            setting(L("Подстройка под наклон"), L("Прицел держится, если наклонить телефон."), $app.adaptAim, divider: true)
                            setting(L("Отладка"), L("Цифры трекинга и точка взгляда."), $app.showDebug, divider: false)
                        }
                    }
                    HStack(spacing: 20) {
                        Button(action: onWinkTest) { Label(L("Тест подмигиваний"), systemImage: "eye.slash") }
                            .disabled(!app.eyeTrackingSupported)
                        Button(action: onSyncCheck) { Label(L("Синхронизация звука"), systemImage: "metronome") }
                        ShareLink(item: app.logURL) { Label(L("CSV последней сессии"), systemImage: "square.and.arrow.up") }
                            .accessibilityLabel(L("Экспорт CSV последней сессии"))
                        if app.store.subscribed {
                            // App Store's own sheet: change or cancel the subscription without leaving the game.
                            Button { manageSubscription = true } label: {
                                Label(L("Подписка"), systemImage: "creditcard")
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .font(Atlas.caption.weight(.semibold))
                    .foregroundStyle(Atlas.ink)
                    .frame(minHeight: 44)
                    Text(L("Изображение с камеры остаётся на телефоне. Таблицы и CSV уходят с него только через кнопку «Поделиться»."))
                        .font(Atlas.caption)
                        .foregroundStyle(Atlas.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Atlas.paper.ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .manageSubscriptionsSheet(isPresented: $manageSubscription)
    }

    /// «на 30% меньше», with the share from balance.json, and the floor under the hit zone.
    private var smallTargetsHint: String {
        let percent = Int(((1 - app.balance.smallTargetScale) * 100).rounded())
        let z = app.balance.minZone ?? BalanceConfig.MinZone()
        return L("Метеориты, звёзды и зоны попадания на {0}% меньше. Зона не меньше, чем промах калибровки × {1} + её разброс × {2}.",
                 percent, Loc.number(z.perError, 1), Loc.number(z.perJitter, 1))
    }

    private func column<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Atlas.caption.weight(.semibold))
                .foregroundStyle(Atlas.inkSoft)
                .textCase(.uppercase)
                .padding(.bottom, 4)
            rows()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .atlasPlate(padding: 12)
    }

    private func setting(_ title: String, _ hint: String, _ isOn: Binding<Bool>, divider: Bool) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Atlas.ink)
                Text(hint).font(.system(size: 11)).foregroundStyle(Atlas.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Atlas.vermilion)
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) {
            if divider { Rectangle().fill(Atlas.ink.opacity(0.1)).frame(height: 1) }
        }
    }
}

/// The SPANTHER mark: its ring draws itself in after launch, like a gaze being held, and the pupil breathes.
/// The menu's small animations run at 30 fps, like the garden behind them.
struct BrandMark: View {
    var since: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let now = CACurrentMediaTime()
            Canvas { g, size in
                let k = min(1, max(0, (now - since - 0.4) / 1.4))
                let ring = 1 - (1 - k) * (1 - k) * (1 - k)
                let slit = 0.85 + 0.15 * sin(now * 1.3)
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                g.fill(Atlas.mark(c, size: min(size.width, size.height), ring: ring, slit: slit),
                       with: .color(Atlas.ink), style: FillStyle(eoFill: true))
            }
        }
    }
}

/// A meteor on the menu: the dial round it fills while it heats up, it bursts, and the next one begins.
private struct MeteorVignette: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let now = CACurrentMediaTime()
            Canvas { g, size in
                let cycle = 3.2, t = now.truncatingRemainder(dividingBy: cycle)
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) * 0.27
                let burn = min(1, t / 2.4)
                if t < 2.4 {
                    var rock = Path()
                    let n = 9
                    for i in 0..<n {
                        let a = Double(i) / Double(n) * 2 * .pi + now * 0.4
                        let rr = r * CGFloat(0.86 + 0.14 * sin(Double(i) * 2.7))
                        let p = Atlas.polar(c, rr, a)
                        if i == 0 { rock.move(to: p) } else { rock.addLine(to: p) }
                    }
                    rock.closeSubpath()
                    g.fill(rock, with: .color(Atlas.vermilion.opacity(0.15 + 0.6 * burn)))
                    g.stroke(rock, with: .color(Atlas.ink), lineWidth: 1.5)
                    let dialR = r + 8
                    g.stroke(Atlas.dial(c, dialR, 1), with: .color(Atlas.ink.opacity(0.12)), lineWidth: 1.5)
                    g.stroke(Atlas.dial(c, dialR, burn), with: .color(Atlas.ink),
                             style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                } else {
                    // The burst: a ring and four small stars flying out.
                    let k = (t - 2.4) / (cycle - 2.4)
                    var gg = g
                    gg.opacity = 1 - k
                    // The ring grows to the edge of the picture, whatever its size.
                    let rr = r + 8 + max(2, min(size.width, size.height) / 2 - r - 9) * CGFloat(k)
                    gg.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)),
                              with: .color(Atlas.vermilion), lineWidth: 2)
                    for s in 0..<4 {
                        let p = Atlas.polar(c, r * CGFloat(0.4 + 1.2 * k), Double(s) * .pi / 2 + .pi / 4)
                        gg.fill(Atlas.star(p, 4), with: .color(Atlas.ink))
                    }
                }
            }
        }
    }
}

/// A rhythm note on the menu: the hand goes round once a beat and the star answers when it reaches the mark.
private struct NoteVignette: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let now = CACurrentMediaTime()
            Canvas { g, size in
                let beat = 1.2
                let a = now.truncatingRemainder(dividingBy: beat) / beat
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r: CGFloat = min(size.width, size.height) * 0.2, dialR = r + 9
                let hit = a < 0.18 ? 1 - a / 0.18 : 0
                if hit > 0 {
                    let rr = dialR + max(2, min(size.width, size.height) / 2 - dialR - 1) * CGFloat(1 - hit)
                    g.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)),
                             with: .color(Atlas.vermilion.opacity(hit)), lineWidth: 2)
                }
                g.stroke(Atlas.dial(c, dialR, 1), with: .color(Atlas.ink.opacity(0.12)), lineWidth: 1.5)
                g.stroke(Atlas.dial(c, dialR, a), with: .color(Atlas.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                let tip = Atlas.polar(c, dialR, -Double.pi / 2 + 2 * .pi * a)
                g.fill(Path(ellipseIn: CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6)), with: .color(Atlas.ink))
                var mark = Path()
                mark.move(to: CGPoint(x: c.x, y: c.y - dialR - 5))
                mark.addLine(to: CGPoint(x: c.x, y: c.y - dialR + 5))
                g.stroke(mark, with: .color(Atlas.vermilion), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                g.fill(Atlas.star(c, r * CGFloat(1 + 0.18 * hit)), with: .color(Atlas.ink))
            }
        }
    }
}

/// The warm-up on the menu: a dot gliding along a figure of eight, as it does in the last part of the minute.
/// A mole peeking out of its hole and ducking back, on a loop.
private struct ArcadeVignette: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let now = CACurrentMediaTime()
            Canvas { g, size in
                let cycle = 2.4, t = now.truncatingRemainder(dividingBy: cycle)
                let up: Double = t < 0.25 ? t / 0.25 : (t < 1.6 ? 1 : (t < 1.85 ? 1 - (t - 1.6) / 0.25 : 0))
                let w = size.width, h = size.height
                let hole = CGRect(x: w * 0.12, y: h * 0.66, width: w * 0.76, height: h * 0.26)
                g.fill(Path(ellipseIn: hole.insetBy(dx: -3, dy: -2)), with: .color(Color(red: 0.6, green: 0.42, blue: 0.24)))
                g.stroke(Path(ellipseIn: hole.insetBy(dx: -3, dy: -2)), with: .color(Atlas.ink), lineWidth: 2)
                g.fill(Path(ellipseIn: hole), with: .color(Color(red: 0.23, green: 0.15, blue: 0.09)))
                var mole = g
                mole.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: hole.midY)))
                let r = w * 0.27, cy = hole.midY + r * 0.2 - CGFloat(up) * r * 1.25
                let body = CGRect(x: w / 2 - r, y: cy - r, width: 2 * r, height: 2.4 * r)
                mole.fill(Path(ellipseIn: body), with: .color(Color(red: 0.54, green: 0.35, blue: 0.24)))
                mole.stroke(Path(ellipseIn: body), with: .color(Atlas.ink), lineWidth: 2)
                for sx in [-1.0, 1.0] {
                    let e = CGRect(x: w / 2 + CGFloat(sx) * r * 0.38 - 2.5, y: cy - r * 0.35, width: 5, height: 6)
                    mole.fill(Path(ellipseIn: e), with: .color(Atlas.ink))
                }
                let nose = CGRect(x: w / 2 - r * 0.3, y: cy - r * 0.05, width: r * 0.6, height: r * 0.4)
                mole.fill(Path(ellipseIn: nose), with: .color(Color(red: 0.92, green: 0.65, blue: 0.6)))
                mole.stroke(Path(ellipseIn: nose), with: .color(Atlas.ink), lineWidth: 1.5)
            }
        }
    }
}

private struct PursuitVignette: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let now = CACurrentMediaTime()
            Canvas { g, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let rx = size.width * 0.4, ry = size.height * 0.24
                // The eight: once across while twice up and down.
                func at(_ a: Double) -> CGPoint {
                    let dx: Double = sin(a), dy: Double = sin(2 * a)
                    return CGPoint(x: c.x + rx * CGFloat(dx), y: c.y + ry * CGFloat(dy))
                }
                var eight = Path()
                for k in 0...48 {
                    let p = at(2 * Double.pi * Double(k) / 48)
                    if k == 0 { eight.move(to: p) } else { eight.addLine(to: p) }
                }
                g.stroke(eight, with: .color(Atlas.ink.opacity(0.25)), lineWidth: 1.5)
                let p = at(2 * Double.pi * now.truncatingRemainder(dividingBy: 6) / 6)
                g.stroke(Atlas.dial(p, 8, 1), with: .color(Atlas.ink.opacity(0.14)), lineWidth: 1.5)
                g.fill(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(Atlas.vermilion))
            }
        }
    }
}

// The dark buttons of the wink test (the one screen left in the old dark look).

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 16)
            .background(Palette.gaze.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(Color(red: 0.02, green: 0.13, blue: 0.11))
    }
}

struct SecondaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 16)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.dim.opacity(0.4)))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 1))
    }
}

/// A victory screen to show: the play and what it won.
struct VictoryShown: Identifiable {
    let summary: SessionSummary
    let award: VictoryAward
    var id: String { summary.id }
}
