import SwiftUI

/// La pile de copies : la plus pressée dessus. Finie, elle se plie et s'envole.
struct HomeworkPile: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let items: [Homework]
    let now: Date
    let calendar: Calendar
    /// Copies rendues depuis l'ouverture : chacune lance son avion.
    let flights: Int

    private static let tilts: [Double] = [0, 2.4, -1.8, 3.2]

    var body: some View {
        ZStack {
            ForEach(Array(items.prefix(4).enumerated()).reversed(), id: \.element.id) { (index: Int, item: Homework) in
                HomeworkSheetFace(item: item, due: Homeworks.dueText(item.due, now: now, calendar: calendar), isTop: index == 0)
                    .rotationEffect(.degrees(HomeworkPile.tilts[index]))
                    .offset(x: CGFloat(index) * 3, y: CGFloat(index) * 5)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .identity))
                    .accessibilityHidden(index != 0)
            }
        }
        .padding(.bottom, CGFloat(min(3, max(0, items.count - 1))) * 5)
        .overlay {
            if flights > 0 && !reducesMotion && !reducesAnimations { HomeworkPlane().id(flights) }
        }
    }
}

/// Une copie à grands carreaux, écrite au stylo bleu.
private struct HomeworkSheetFace: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: Homework
    let due: String
    let isTop: Bool

    static let paper: Color = Color(hex: 0xFCFBF5)
    private static let ink: Color = Color(hex: 0x1E2F8A)
    private static let red: Color = Color(hex: 0xB3263B)
    private static let step: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(due)
                .font(.custom("Noteworthy-Bold", size: 15, relativeTo: .subheadline))
                .foregroundStyle(HomeworkSheetFace.red)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if !item.subject.isEmpty {
                Text(item.subject)
                    .font(.custom("Noteworthy-Bold", size: 26, relativeTo: .title2))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.6)
            }
            if !item.text.isEmpty {
                Text(item.text)
                    .font(.custom("Noteworthy-Light", size: 20, relativeTo: .body))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(HomeworkSheetFace.ink)
        .opacity(isTop ? 1 : 0)
        .padding(.leading, 62)
        .padding(.trailing, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
        .background { lines }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: isTop ? 9 : 3, y: isTop ? 5 : 2)
        .accessibilityElement(children: .combine)
    }

    /// Les carreaux Seyès et la marge rouge.
    private var lines: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(HomeworkSheetFace.paper))
            var thin: Path = Path()
            var thick: Path = Path()
            for index in 0...Int(size.height / (HomeworkSheetFace.step / 4)) {
                let y: CGFloat = CGFloat(index) * HomeworkSheetFace.step / 4
                if index % 4 == 0 {
                    thick.addLines([CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y)])
                } else {
                    thin.addLines([CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y)])
                }
            }
            for x in stride(from: CGFloat(50), through: size.width, by: HomeworkSheetFace.step) { thick.addLines([CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height)]) }
            context.stroke(thin, with: .color(Color(hex: 0x9BB7E0).opacity(0.28)), lineWidth: 0.5)
            context.stroke(thick, with: .color(Color(hex: 0x8E7CC3).opacity(0.42)), lineWidth: 0.7)
            context.stroke(Path { (p: inout Path) in p.addLines([CGPoint(x: 50, y: 0), CGPoint(x: 50, y: size.height)]) },
                           with: .color(HomeworkSheetFace.red.opacity(0.6)), lineWidth: 1.2)
        }
    }
}

/// La copie se plie en deux, puis file en avion. Un seul passage.
private struct HomeworkPlane: View {
    @State private var folded: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(HomeworkSheetFace.paper)
                .scaleEffect(x: folded ? 0.12 : 1, y: folded ? 0.2 : 1)
                .rotationEffect(.degrees(folded ? -28 : 0))
                .opacity(folded ? 0 : 1)
                .animation(.easeIn(duration: 0.34), value: folded)
            Image(systemName: "paperplane.fill")
                .font(.system(size: 58, weight: .regular))
                .foregroundStyle(HomeworkSheetFace.paper)
                .shadow(color: .black.opacity(0.3), radius: 5, y: 4)
                .scaleEffect(folded ? 0.55 : 1)
                .rotationEffect(.degrees(folded ? -14 : 12))
                .offset(x: folded ? 330 : 0)
                .animation(.easeIn(duration: 0.85).delay(0.3), value: folded)
                // En hauteur sur un autre rythme : la trajectoire se courbe.
                .offset(y: folded ? -300 : 0)
                .animation(.timingCurve(0.6, 0, 0.9, 0.5, duration: 0.85).delay(0.3), value: folded)
                .opacity(folded ? 1 : 0)
                .animation(.easeOut(duration: 0.12).delay(0.22), value: folded)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { folded = true }
    }
}
