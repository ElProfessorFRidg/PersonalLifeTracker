import SwiftUI

/// L'horloge du prochain rendez-vous : les aiguilles tournent jusqu'à son heure, la part colorée dit combien il dure. Un toucher et elle fait un tour.
/// L'heure est écrite à côté : le dessin reste muet pour VoiceOver.
struct AppointmentClock: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let startMinutes: Int
    let minutes: Int
    let symbol: String
    @State private var isSet: Bool = false
    @State private var turns: Int = 0

    private static let size: CGFloat = 208

    var body: some View {
        let still: Bool = reducesMotion || reducesAnimations
        let isReady: Bool = isSet || still
        // Un demi-tour de cadran avant l'heure, pour que les aiguilles aient du chemin.
        let shown: Double = Double(isReady ? startMinutes : startMinutes - 200) + Double(turns) * 720
        let part: Double = min(1, Double(max(10, minutes)) / 720)
        ZStack {
            Circle().fill(palette.surface)
            Circle().strokeBorder(palette.separator, lineWidth: 1)
            Circle()
                .inset(by: 13)
                .trim(from: 0, to: isReady ? part : 0)
                .stroke(palette.accentSoft, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(Double(startMinutes % 720) / 2 - 90))
            ticks
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .offset(iconPlace)
            hand(length: 52, width: 7, color: palette.textPrimary).rotationEffect(.degrees(shown / 2))
            hand(length: 76, width: 4, color: palette.accent).rotationEffect(.degrees(shown * 6))
            Circle().fill(palette.textPrimary).frame(width: 12, height: 12)
        }
        .frame(width: Self.size, height: Self.size)
        .animation(still ? nil : .spring(response: 1.1, dampingFraction: 0.78), value: isSet)
        .animation(still ? nil : .easeInOut(duration: 1.8), value: turns)
        .animation(still ? nil : .spring(response: 0.9, dampingFraction: 0.8), value: startMinutes)
        .contentShape(Circle())
        .onTapGesture { turns += 1 }
        .onAppear { isSet = true }
        .sensoryFeedback(.impact(weight: .light), trigger: turns)
        .accessibilityHidden(true)
    }

    /// En bas, sinon le côté le plus loin des deux aiguilles.
    private var iconPlace: CGSize {
        let hands: [Double] = [Double(startMinutes % 720) / 2, Double(startMinutes % 60) * 6]
        func gap(_ side: Double) -> Double {
            return hands.map { (hand: Double) -> Double in
                let turn: Double = abs(side - hand).truncatingRemainder(dividingBy: 360)
                return min(turn, 360 - turn)
            }.min() ?? 0
        }
        let sides: [Double] = [180, 0, 90, 270]
        let side: Double = gap(180) >= 45 ? 180 : (sides.max { gap($0) < gap($1) } ?? 180)
        let reach: CGFloat = Self.size * 0.2
        return side == 180 ? CGSize(width: 0, height: reach) : (side == 0 ? CGSize(width: 0, height: -reach) : CGSize(width: side == 90 ? reach : -reach, height: 0))
    }

    private var ticks: some View {
        ForEach(0..<12, id: \.self) { (hour: Int) in
            let isMain: Bool = hour % 3 == 0
            Capsule()
                .fill(isMain ? palette.textPrimary : palette.textTertiary)
                .frame(width: isMain ? 4 : 2, height: isMain ? 12 : 7)
                .offset(y: -Self.size / 2 + 32)
                .rotationEffect(.degrees(Double(hour) * 30))
        }
    }

    private func hand(length: CGFloat, width: CGFloat, color: Color) -> some View {
        Capsule().fill(color).frame(width: width, height: length).offset(y: -length / 2 + 6)
    }
}
