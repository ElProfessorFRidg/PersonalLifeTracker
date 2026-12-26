import SwiftUI

/// Le chemin jusqu'à la paie : une pièce par jour, creuse dès que le compte est à sec, et les billets au bout.
/// Le chiffre et la liste disent la même chose : le dessin est muet pour VoiceOver.
struct PaydayPath: View {
    @Environment(\.palette) private var palette
    let days: [UntilPayday.Day]
    let calendar: Calendar
    /// Au premier affichage, les pièces se posent une à une.
    @State private var isPosed: Bool = false

    private static let columns: Int = 7
    private static let step: CGFloat = 44

    /// Quatre rangées au plus : au-delà, seuls les derniers jours avant la paie restent lisibles.
    private var shown: [UntilPayday.Day] { return Array(days.prefix(34)) }

    private static func spot(_ index: Int) -> CGPoint {
        let row: Int = index / columns
        let place: Int = index % columns
        // Une rangée sur deux revient en arrière : le chemin ne saute jamais.
        let column: Int = row % 2 == 0 ? place : columns - 1 - place
        return CGPoint(x: (CGFloat(column) + 0.5) * step, y: (CGFloat(row) + 0.5) * step)
    }

    var body: some View {
        let list: [UntilPayday.Day] = shown
        let rows: Int = list.count / PaydayPath.columns + 1
        ZStack {
            Path { (path: inout Path) in
                // D'un bord à l'autre : le trait ne barre jamais le numéro d'une pièce creuse.
                for index in 0..<list.count {
                    let from: CGPoint = PaydayPath.spot(index)
                    let to: CGPoint = PaydayPath.spot(index + 1)
                    let dx: CGFloat = (to.x - from.x) / PaydayPath.step
                    let dy: CGFloat = (to.y - from.y) / PaydayPath.step
                    let near: CGFloat = index == 0 ? 21 : 17
                    path.move(to: CGPoint(x: from.x + dx * near, y: from.y + dy * near))
                    path.addLine(to: CGPoint(x: to.x - dx * 17, y: to.y - dy * 17))
                }
            }
            .trim(from: 0, to: isPosed ? 1 : 0)
            .stroke(palette.heroOn.opacity(0.25), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            .pltAnimation(.easeInOut(duration: 0.9), value: isPosed)
            ForEach(Array(list.enumerated()), id: \.element.id) { (index: Int, day: UntilPayday.Day) in
                PathCoin(day: day, number: calendar.component(.day, from: day.date), isToday: index == 0, ink: palette.heroOn, under: palette.background)
                    .scaleEffect(isPosed ? 1 : 0.1)
                    .opacity(isPosed ? 1 : 0)
                    .position(PaydayPath.spot(index))
                    .pltAnimation(.spring(duration: 0.45, bounce: 0.45).delay(Double(index) * 0.035), value: isPosed)
            }
            PathBills(ink: palette.heroOn)
                .scaleEffect(isPosed ? 1 : 0.1)
                .rotationEffect(.degrees(isPosed ? -8 : 30))
                .position(PaydayPath.spot(list.count))
                .pltAnimation(.spring(duration: 0.6, bounce: 0.5).delay(Double(list.count) * 0.035), value: isPosed)
        }
        .frame(width: PaydayPath.step * CGFloat(PaydayPath.columns), height: PaydayPath.step * CGFloat(rows))
        .frame(maxWidth: .infinity)
        .pltAnimation(.spring(duration: 0.5, bounce: 0.3), value: list.map { $0.isHeld })
        .onAppear { isPosed = true }
        .accessibilityHidden(true)
    }
}

private struct PathCoin: View {
    let day: UntilPayday.Day
    let number: Int
    let isToday: Bool
    let ink: Color
    let under: Color

    private static let edge: Color = Color(hex: 0x9A6410)

    var body: some View {
        let side: CGFloat = isToday ? 38 : 30
        ZStack {
            if day.isHeld {
                Circle().fill(LinearGradient(colors: LeakyBucket.gold, startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(PathCoin.edge, lineWidth: isToday ? 3 : 1.5)
            } else {
                Circle().strokeBorder(ink.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            Text("\(number)")
                .font(.system(size: isToday ? 16 : 12, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(day.isHeld ? Color(hex: 0x5C3A05) : ink)
        }
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
            if !day.leaving.isEmpty {
                Image(systemName: "repeat")
                    .font(.system(size: 8, weight: .black))
                    .foregroundStyle(under)
                    .frame(width: 15, height: 15)
                    .background(ink, in: Circle())
                    .offset(x: 4, y: -4)
            }
        }
    }
}

/// Deux billets l'un sur l'autre.
private struct PathBills: View {
    let ink: Color

    private var bill: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color(hex: 0x9BD3A8))
            .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(hex: 0x1F5B34), lineWidth: 1.5) }
            .overlay { Circle().strokeBorder(Color(hex: 0x1F5B34), lineWidth: 1.5).frame(width: 10, height: 10) }
            .frame(width: 36, height: 21)
    }

    var body: some View {
        ZStack {
            bill.offset(x: 3, y: 5)
            bill.offset(x: -2, y: -3)
        }
    }
}
