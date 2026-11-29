import SpriteKit
import SwiftUI

struct GameView: View {
    @EnvironmentObject var app: AppModel
    @State private var scene: GameScene?
    @State private var paused = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let scene {
                    // Opaque: the scene draws the paper and the garden itself (one renderer for the screen).
                    SpriteView(scene: scene, options: [.ignoresSiblingOrder])
                    HUDView(hud: scene.hud, paused: $paused, musicOn: $app.musicOn, onQuit: { app.route = .menu },
                            onRecalibrate: { app.beginCalibration(then: .game) },
                            canRecalibrate: app.mode == .eyes, touchMode: app.mode == .touch, decoysOn: scene.decoysOn,
                            onEnergyTap: { [weak scene] in scene?.reloadTap() })
                    // The combo counter under the score, past the jar; the banner below the top row.
                    if !paused { CelebrationLayer(fx: scene.hud.fx, comboTop: 66, comboLeading: 104, calloutTop: 84) }
                }
            }
            .onAppear { if scene == nil { scene = makeScene(size: geo.size) } }
            .onChange(of: paused) { p in
                scene?.paused_ = p
                // Hidden behind the pause plate, the scene stops drawing and updating altogether.
                scene?.isPaused = p
                // The music fades out on the pause plate and comes back with the play.
                app.gamePaused = p
            }
            .onChange(of: app.showDebug) { d in scene?.showAim = d }
            // The rest reminder comes up over the play: the play waits on its pause plate behind it.
            .onChange(of: app.restReminder) { r in if r { paused = true } }
        }
        .ignoresSafeArea()
    }

    private func makeScene(size: CGSize) -> GameScene {
        let s = GameScene(size: size)
        s.scaleMode = .resizeFill
        s.config = app.balance
        s.marginPt = app.hitMarginPt
        s.useTouch = app.mode == .touch
        s.showAim = app.showDebug
        // «Мелкие цели» and «Красные знаки», as they are set when the play starts.
        s.targetScale = app.targetScale
        s.zoneFloorPt = app.zoneFloorPt
        s.decoysOn = app.decoysOn
        s.startLevel = app.planMeteorLevel ?? 1
        s.director = app.director(for: .meteors, control: false, bot: app.autoplay != nil)
        let model = app
        #if DEBUG
        s.autoplay = app.autoplay != nil
        if app.autoplay == "eyes" {
            // The Simulator run by eye ends by itself, so that it also shows the summary and saves the play.
            s.botQuitAfter = 120
            s.botQuit = { [weak model] in model?.route = .menu }
        }
        #endif
        s.gazeSource = { [weak model] in model?.gaze ?? .lost }
        s.gazeHeld = { [weak model] in model?.gazeHeld ?? false }
        s.onRecord = { [weak model] r in model?.log(r) }
        s.onDecoy = { [weak model] r, p in model?.log(r, at: p) }
        s.blinkReload = { [weak model] in model?.consumeBlinkReload() ?? false }
        s.pendingBlinks = { [weak model] in model?.pendingBlinks ?? 0 }
        s.onGameEvent = { [weak model] kind, energy, level in model?.logGameEvent(kind: kind, energy: energy, level: level) }
        s.onLevelEnd = { [weak model] level, ratio in model?.meteorLevelEnded(level, ratio: ratio) }
        s.onDirector = { [weak model] d in model?.keepDirector(d, for: .meteors) }
        s.onTempo = { [weak model] tempo in model?.logDirectorTempo(tempo, game: "meteors") }
        s.onLookedAt = { [weak model] p in model?.lookedAtMeteor = p }
        app.playFX = s.hud.fx
        return s
    }
}

private struct HUDView: View {
    @ObservedObject var hud: GameHUD
    @Binding var paused: Bool
    @Binding var musicOn: Bool
    let onQuit: () -> Void
    let onRecalibrate: () -> Void
    let canRecalibrate: Bool
    let touchMode: Bool
    /// The play has red signs: the top row counts the looks at them.
    let decoysOn: Bool
    let onEnergyTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    pill { Text("\(hud.score)").font(Atlas.display(20)).rolling(hud.score) }
                    pill {
                        HStack(spacing: 4) {
                            ForEach(0..<5, id: \.self) { i in
                                Circle().fill(i < hud.shields ? Atlas.sky : .clear)
                                    .overlay(Circle().stroke(Atlas.ink, lineWidth: 1.5))
                                    .frame(width: 10, height: 10)
                            }
                        }
                        .accessibilityLabel(L("Щиты: {0} из 5", hud.shields))
                    }
                    pill { Text(L("Уровень {0}", hud.level)).font(.system(size: 15, weight: .heavy, design: .rounded)).rolling(hud.level) }
                    if let left = hud.secondsLeft {
                        // Time left in the level: when it runs out, the level is won.
                        pill {
                            Label(String(format: "%d:%02d", left / 60, left % 60), systemImage: "timer")
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(L("До конца уровня {0} с", left))
                    }
                    if decoysOn {
                        // The count of looks at red signs: the sign itself and a number, no word and no alarm.
                        pill {
                            HStack(spacing: 6) {
                                RedSign().frame(width: 14, height: 14)
                                Text("\(hud.decoyErrors)").font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .rolling(hud.decoyErrors)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(touchMode ? L("Касаний красных знаков: {0}", hud.decoyErrors)
                                                      : L("Взглядов на красные знаки: {0}", hud.decoyErrors))
                    }
                    // Landscape: one row, so the meteors keep the height. The energy bar sits in it.
                    if hud.energyMax > 0 {
                        EnergyBar(energy: hud.energy, max: hud.energyMax, reloadProgress: hud.reloadProgress,
                                  needsReload: hud.needsReload, pulse: hud.reloadCount, touchMode: touchMode, onTap: onEnergyTap)
                            .frame(maxWidth: 300)
                    }
                    Spacer(minLength: 0)
                    Button { musicOn.toggle() } label: {
                        pill {
                            Image(systemName: musicOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 22)
                        }
                    }
                    .accessibilityLabel(musicOn ? L("Выключить музыку") : L("Включить музыку"))
                    Button { paused = true } label: {
                        pill { Image(systemName: "pause.fill").font(.system(size: 15, weight: .semibold)) }
                    }
                    .accessibilityLabel(L("Пауза"))
                }
                // The front camera's notch is on the left.
                .padding(.leading, 56)
                .padding(.trailing, 20)
                .padding(.top, 10)
                // The quiet line of the red signs: it fades in and out, nothing flashes.
                if let line = hud.notice, !paused {
                    Text(line)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Atlas.ink)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .atlasChip(border: Atlas.vermilion)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
                Spacer()
                if hud.needsReload && !paused && !hud.lookBack {
                    ReloadHint(touchMode: touchMode, progress: hud.reloadProgress, needed: hud.reloadNeeded)
                        .padding(.bottom, 80)
                }
            }
            .animation(.easeInOut(duration: 0.45), value: hud.notice)
            // The level's banner slams in on the slant from the left and leaves to the right.
            if let b = hud.banner {
                Text(b).font(Atlas.display(26)).foregroundStyle(Atlas.ink)
                    .padding(.horizontal, 28).padding(.vertical, 12)
                    .background(InkSlab(shape: Slant(lean: 16), fill: Atlas.gold, depth: 5))
                    .rotationEffect(.degrees(-3))
                    .transition(reduceMotion ? AnyTransition.opacity
                                : .asymmetric(insertion: .offset(x: -420).combined(with: .opacity),
                                              removal: .offset(x: 420).combined(with: .opacity)))
                    .allowsHitTesting(false)
            }
            if let d = hud.levelDone, !paused {
                LevelDoneCard(done: d, reduceMotion: reduceMotion)
                    .id(d.serial)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
            if hud.lookBack && !paused {
                Text(L("Посмотри на экран")).font(Atlas.display(26)).foregroundStyle(Atlas.ink)
                    .atlasPlate(padding: 16, accent: Atlas.sky)
            }
            if paused {
                VStack(spacing: 12) {
                    Text(L("Пауза")).font(Atlas.display(28)).foregroundStyle(Atlas.ink)
                    if hud.decoys > 0 {
                        Text(touchMode ? L("Касаний красных знаков: {0} из {1}", hud.decoyErrors, hud.decoys)
                                       : L("Взглядов на красные знаки: {0} из {1}", hud.decoyErrors, hud.decoys))
                            .font(Atlas.caption)
                            .foregroundStyle(Atlas.inkSoft)
                    }
                    Button { paused = false } label: { Text(L("Продолжить")) }.buttonStyle(AtlasPrimaryButton())
                    if canRecalibrate {
                        Button(action: onRecalibrate) { Text(L("Калибровка")) }.buttonStyle(AtlasSecondaryButton())
                    }
                    Button(action: onQuit) { Text(L("Главное меню")) }.buttonStyle(AtlasSecondaryButton())
                }
                .frame(maxWidth: 320)
                .atlasPlate(padding: 22, accent: Atlas.sky)
                .padding(16)
                .kineticEntrance()
            }
        }
        .animation(reduceMotion ? nil : Atlas.snap, value: hud.banner)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : Atlas.snap, value: hud.levelDone)
    }

    private func pill<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(minHeight: 36)
            .atlasChip()
            .foregroundStyle(Atlas.ink)
    }
}

/// The red sign as the HUD and the report draw it: a vermilion disc with a bar of paper across, like the one that
/// flies in the game (SignNode).
struct RedSign: View {
    var body: some View {
        Canvas { g, size in
            let d = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            g.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(Atlas.vermilion))
            let w = d * 0.58, h = d * 0.16
            g.fill(Path(roundedRect: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h), cornerRadius: h * 0.25),
                   with: .color(Atlas.paper))
        }
        .accessibilityHidden(true)
    }
}

/// Energy pool as segments. In touch mode the whole bar is the reload button (3 taps).
private struct EnergyBar: View {
    let energy: Int
    let max: Int
    let reloadProgress: Int
    let needsReload: Bool
    let pulse: Int
    let touchMode: Bool
    let onTap: () -> Void
    @State private var glow = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.fill")
                .foregroundStyle(energy > 0 ? Atlas.ink : Atlas.vermilion)
            HStack(spacing: 3) {
                ForEach(0..<max, id: \.self) { i in
                    Slant(lean: 3)
                        .fill(i < energy ? Atlas.energy : Atlas.ink.opacity(0.1))
                        .overlay(Slant(lean: 3).strokeBorder(Atlas.ink, lineWidth: 1.5))
                        .frame(height: 12)
                }
            }
            Text("\(energy)").font(.system(size: 15, weight: .heavy, design: .rounded)).rolling(energy)
                .foregroundStyle(Atlas.ink)
                .frame(minWidth: 22, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .atlasChip(fill: glow ? Atlas.gold : Atlas.paper, border: needsReload ? Atlas.vermilion : Atlas.ink)
        .scaleEffect(glow ? 1.06 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if touchMode { onTap() } }
        .accessibilityLabel(L("Энергия {0} из {1}", energy, max))
        .onChange(of: pulse) { _ in
            withAnimation(.easeOut(duration: 0.15)) { glow = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.easeIn(duration: 0.3)) { glow = false } }
        }
    }
}

/// "Blink 3 times" with one icon per blink (or tap) that fills as they are counted.
private struct ReloadHint: View {
    let touchMode: Bool
    let progress: Int
    let needed: Int

    /// 1 раз, 2 раза, 5 раз.
    private var times: String { "\(needed)\u{00A0}" + plural(needed, "раз", "раза", "раз") }

    var body: some View {
        VStack(spacing: 8) {
            Text(touchMode ? L("Нажми на энергию {0}", times) : L("Моргни {0}", times))
                .font(Atlas.title)
                .foregroundStyle(Atlas.ink)
            HStack(spacing: 10) {
                ForEach(0..<needed, id: \.self) { i in
                    Image(systemName: touchMode ? "hand.tap.fill" : (i < progress ? "eye.slash.fill" : "eye"))
                        .foregroundStyle(i < progress ? Atlas.vermilion : Atlas.ink.opacity(0.5))
                }
            }
            .font(.title2)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .atlasPlate(padding: 0, accent: Atlas.energy)
        .allowsHitTesting(false)
    }
}

/// A won level's card (Aziz, 2026-11-28): «Уровень N пройден!», its stars popping in one by one, the share burnt and
/// the next level. Fireworks, chimes and taps come from the scene's `StreakFX` at the same moment.
private struct LevelDoneCard: View {
    let done: LevelDone
    let reduceMotion: Bool
    @State private var shown = 0

    var body: some View {
        VStack(spacing: 10) {
            Text(L("Уровень {0} пройден!", done.level))
                .font(Atlas.display(30))
                .foregroundStyle(Atlas.ink)
            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < done.stars ? "star.fill" : "star")
                        .font(.system(size: 40, weight: .black))
                        .foregroundStyle(i < done.stars ? Atlas.gold : Atlas.inkSoft.opacity(0.5))
                        .shadow(color: Atlas.ink.opacity(i < done.stars ? 1 : 0), radius: 0, x: 2, y: 2)
                        .scaleEffect(i < shown ? 1 : 0.2)
                        .opacity(i < shown ? 1 : 0)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Звёзд: {0}", done.stars))
            Text(String(format: L("Сбито %.0f%%"), done.ratio * 100))
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundStyle(Atlas.inkSoft)
            if done.next > done.level {
                Text(L("Дальше: уровень {0}", done.next))
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(Atlas.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(InkSlab(shape: Slant(lean: 8), fill: Atlas.gold, depth: 3))
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 20)
        .atlasPlate(padding: 0, accent: Atlas.gold)
        .rotationEffect(.degrees(reduceMotion ? 0 : -2))
        .onAppear {
            for i in 0..<3 {
                let delay = reduceMotion ? 0 : 0.35 + 0.28 * Double(i)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.5)) { shown = i + 1 }
                }
            }
        }
    }
}
