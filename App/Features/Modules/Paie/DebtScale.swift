import SwiftUI

/// Une balance à deux plateaux : à gauche ceux qui te doivent, à droite ceux à qui tu dois. Elle penche du côté le plus lourd.
/// La liste dessous dit la même chose : le dessin est muet pour VoiceOver.
struct DebtScale: View {
    @Environment(\.palette) private var palette
    let people: [Debts.Person]
    /// Au premier affichage, la balance part droite.
    @State private var isPosed: Bool = false

    private var tilt: Double {
        let owed: Int = people.filter { $0.isOwed }.reduce(0) { $0 + $1.amount }
        let owing: Int = people.filter { !$0.isOwed }.reduce(0) { $0 + $1.amount }
        if owed + owing == 0 { return 0 }
        return Double(owed - owing) / Double(owed + owing) * 12
    }

    var body: some View {
        let largest: Int = people.map { $0.amount }.max() ?? 1
        ScaleFigure(angle: isPosed ? tilt : 0, ink: palette.heroOn, left: people.filter { $0.isOwed }, right: people.filter { !$0.isOwed }, largest: largest)
            .pltAnimation(.spring(duration: 0.9, bounce: 0.5), value: tilt)
            .pltAnimation(.spring(duration: 0.9, bounce: 0.5), value: isPosed)
            .frame(maxWidth: .infinity)
            .onAppear { isPosed = true }
            .accessibilityHidden(true)
    }
}

private struct ScaleFigure: View, Animatable {
    /// En degrés, positif : la gauche descend.
    var angle: Double
    let ink: Color
    let left: [Debts.Person]
    let right: [Debts.Person]
    let largest: Int

    var animatableData: Double {
        get { return angle }
        set { angle = newValue }
    }

    private static let size: CGSize = CGSize(width: 320, height: 176)
    private static let pivot: CGPoint = CGPoint(x: 160, y: 26)
    private static let arm: CGFloat = 98

    /// Le bout du fléau, à gauche (-1) ou à droite (1).
    private func tip(_ side: CGFloat) -> CGPoint {
        let radians: Double = angle * Double.pi / 180
        let across: CGFloat = CGFloat(cos(radians)) * ScaleFigure.arm * side
        let down: CGFloat = CGFloat(sin(radians)) * ScaleFigure.arm * side
        return CGPoint(x: ScaleFigure.pivot.x + across, y: ScaleFigure.pivot.y - down)
    }

    var body: some View {
        let leftTip: CGPoint = tip(-1)
        let rightTip: CGPoint = tip(1)
        ZStack {
            ScaleStand().stroke(ink.opacity(0.8), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            Path { (path: inout Path) in
                path.move(to: leftTip)
                path.addLine(to: rightTip)
            }
            .stroke(ink.opacity(0.8), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Circle().fill(ink).frame(width: 14, height: 14).position(ScaleFigure.pivot)
            pan(left, at: leftTip)
            pan(right, at: rightTip)
        }
        .frame(width: ScaleFigure.size.width, height: ScaleFigure.size.height)
    }

    private func pan(_ people: [Debts.Person], at tip: CGPoint) -> some View {
        ZStack(alignment: .bottom) {
            ScalePan().stroke(ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            ScaleDish().fill(ink.opacity(0.85)).frame(height: 13)
            HStack(alignment: .bottom, spacing: -5) {
                ForEach(people.prefix(4)) { (person: Debts.Person) in
                    DebtCoin(name: person.name, side: 25 + 11 * CGFloat(person.amount) / CGFloat(max(1, largest)))
                        .transition(.asymmetric(insertion: .offset(y: -90).combined(with: .opacity), removal: .offset(y: -60).combined(with: .opacity)))
                }
            }
            .padding(.bottom, 12)
        }
        .frame(width: 112, height: 92)
        .position(x: tip.x, y: tip.y + 46)
    }
}

/// Une pièce frappée d'une initiale.
struct DebtCoin: View {
    let name: String
    let side: CGFloat

    private var letter: String {
        let words: [String] = name.split(separator: " ").map { String($0) }
        return String((words.last ?? name).prefix(1)).uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE08A), Color(hex: 0xE5A62B)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(Color(hex: 0x9A6410), lineWidth: 1.5)
            Circle().strokeBorder(Color(hex: 0x9A6410).opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2, 2])).padding(3.5)
            Text(letter).font(.system(size: side * 0.46, weight: .heavy, design: .rounded)).foregroundStyle(Color(hex: 0x5C3A05))
        }
        .frame(width: side, height: side)
    }
}

private struct ScaleStand: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.addLines([CGPoint(x: rect.midX, y: 26), CGPoint(x: rect.midX, y: rect.maxY - 6)])
        path.move(to: CGPoint(x: rect.midX - 34, y: rect.maxY - 3))
        path.addQuadCurve(to: CGPoint(x: rect.midX + 34, y: rect.maxY - 3), control: CGPoint(x: rect.midX, y: rect.maxY - 22))
        path.closeSubpath()
        return path
    }
}

/// Les deux chaînes d'un plateau.
private struct ScalePan: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.addLines([CGPoint(x: rect.minX + 5, y: rect.maxY - 12), CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX - 5, y: rect.maxY - 12)])
        return path
    }
}

private struct ScaleDish: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY + rect.height))
        path.closeSubpath()
        return path
    }
}
