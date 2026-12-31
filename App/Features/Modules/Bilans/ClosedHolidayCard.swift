import SwiftUI
import SwiftData

/// Férié tombé sur un jour à toi : le magasin était fermé ? Le rideau tombe, le jour est payé.
struct ClosedHolidayCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let holiday: ClosedHoliday
    private let onWorked: () -> Void
    @State private var isClosed: Bool

    init(holiday: ClosedHoliday, isClosed: Bool = false, onWorked: @escaping () -> Void = {}) {
        self.holiday = holiday
        self.onWorked = onWorked
        _isClosed = State(initialValue: isClosed)
    }

    private var calendar: Calendar { return Calendar.current }
    private var hours: String { return DonneesText.glued(Formatting.duration(minutes: holiday.minutes)) }

    var body: some View {
        PLTCard {
            ShopShutter(isDown: isClosed)
            Text(isClosed ? done : "\(holiday.name), magasin fermé ?")
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .contentTransition(.opacity)
                .fixedSize(horizontal: false, vertical: true)
            CTNote(text: "\(DonneesText.capitalized(DonneesText.day(holiday.day, calendar: calendar))), \(Formatting.clock(holiday.start, calendar: calendar)) à \(Formatting.clock(holiday.end, calendar: calendar))")
            if !isClosed {
                Button("Oui, fermé") { close() }.buttonStyle(.pltPrimary)
                Button("Non, j'ai bossé", action: onWorked).buttonStyle(.pltText).frame(maxWidth: .infinity)
            }
            CTNote(text: law)
            CTSourceLink(source: ClosedHolidays.source)
        }
        .pltAnimation(.snappy, value: isClosed)
        .sensoryFeedback(.impact(weight: .heavy), trigger: isClosed)
    }

    private var done: String { return holiday.isPaid ? "\(hours) payées" : "C'est noté" }

    private var law: String {
        guard let from = holiday.paidFrom else { return "Payé comme prévu, sans rien rattraper. À vérifier" }
        return "Payé seulement après 3 mois de contrat, le \(DonneesText.day(from, calendar: calendar)). Rien à rattraper. À vérifier"
    }

    private func close() {
        PlanningActions.closeHoliday(holiday, context: context, undo: undoCenter)
        isClosed = true
    }
}

/// La devanture. Le rideau de fer descend d'un coup sec, avec sa pancarte.
struct ShopShutter: View {
    @Environment(\.palette) private var palette
    let isDown: Bool

    var body: some View {
        PLTAnimatedShutter(progress: isDown ? 1 : 0.12, wall: palette.fill, inside: palette.errandSoft, light: palette.errand, steel: palette.textTertiary, ink: palette.surface)
            .frame(height: 120)
            .overlay {
                Text("FERMÉ")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .tracking(2)
                    .foregroundStyle(palette.dangerOn)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(palette.danger, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .rotationEffect(.degrees(isDown ? -4 : 14), anchor: .top)
                    .offset(y: isDown ? 6 : -70)
                    .opacity(isDown ? 1 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .pltAnimation(.spring(duration: 0.55, bounce: 0.25), value: isDown)
            .accessibilityHidden(true)
    }
}

private struct PLTAnimatedShutter: View, Animatable {
    var progress: Double
    let wall: Color
    let inside: Color
    let light: Color
    let steel: Color
    let ink: Color

    var animatableData: Double {
        get { return progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(wall))
            let shop: CGRect = CGRect(x: size.width * 0.1, y: 14, width: size.width * 0.8, height: size.height - 14)
            context.fill(Path(shop), with: .color(inside))
            // Les rayons et une lampe, tant que c'est ouvert.
            for row in 1...2 {
                let y: CGFloat = shop.minY + shop.height * (row == 1 ? 0.5 : 0.82)
                context.fill(Path(CGRect(x: shop.minX + 14, y: y, width: shop.width - 28, height: 3)), with: .color(light.opacity(0.55)))
                for item in 0..<9 {
                    let height: CGFloat = item % 3 == 0 ? 18 : (item % 3 == 1 ? 12 : 15)
                    let x: CGFloat = shop.minX + 22 + CGFloat(item) * (shop.width - 52) / 9
                    context.fill(Path(roundedRect: CGRect(x: x, y: y - height, width: 12, height: height), cornerRadius: 2), with: .color(light.opacity(item % 2 == 0 ? 0.8 : 0.45)))
                }
            }
            // Le rideau : des lames, et la barre du bas.
            let bottom: CGFloat = shop.minY + shop.height * CGFloat(min(1, max(0, progress)))
            var steelContext: GraphicsContext = context
            steelContext.clip(to: Path(CGRect(x: shop.minX, y: shop.minY, width: shop.width, height: max(0, bottom - shop.minY))))
            steelContext.fill(Path(shop), with: .color(steel))
            var y: CGFloat = bottom - 14
            while y > shop.minY {
                steelContext.fill(Path(CGRect(x: shop.minX, y: y, width: shop.width, height: 1.5)), with: .color(ink.opacity(0.45)))
                y -= 9
            }
            steelContext.fill(Path(CGRect(x: shop.minX, y: bottom - 6, width: shop.width, height: 6)), with: .color(ink.opacity(0.35)))
            // Le caisson, devant tout.
            context.fill(Path(roundedRect: CGRect(x: shop.minX - 8, y: 4, width: shop.width + 16, height: 14), cornerRadius: 4), with: .color(steel))
        }
    }
}
