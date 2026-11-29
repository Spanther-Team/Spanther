import SwiftUI

/// The panther's tip while a game is played by eye (`PantherCoach`): the cub and one short line, low on the screen.
/// It takes no touches and does not pause the play; it goes by itself after a few seconds.
struct CoachTipCard: View {
    let tip: CoachTip
    @EnvironmentObject var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The cub wears the gifts this player's plays have brought it, as on the victory screen.
    @State private var gifts = 0

    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                PantherCub(gifts: gifts, reduceMotion: reduceMotion)
                    .frame(width: 56, height: 56)
                HStack(spacing: 8) {
                    Image(systemName: Self.icon(tip))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Atlas.gold)
                    Text(Self.text(tip))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Atlas.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .atlasPlate(padding: 12, accent: Atlas.gold)
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .allowsHitTesting(false)
        .onAppear { gifts = ObservatoryStore.load(child: app.currentChildCode).gifts }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    /// The words, written beforehand: the rules only choose the moment.
    static func text(_ tip: CoachTip) -> String {
        switch tip {
        case .dark: return L("Темновато. Включи свет или «Ночное зрение» в настройках.")
        case .tooClose: return L("Отодвинь телефон чуть дальше от лица.")
        case .tooFar: return L("Поднеси телефон чуть ближе к лицу.")
        case .faceLost: return L("Держи телефон прямо перед лицом: так мне видно твои глаза.")
        }
    }

    private static func icon(_ tip: CoachTip) -> String {
        switch tip {
        case .dark: return "lightbulb.fill"
        case .tooClose: return "arrow.down.right.and.arrow.up.left"
        case .tooFar: return "arrow.up.left.and.arrow.down.right"
        case .faceLost: return "eye.fill"
        }
    }
}
