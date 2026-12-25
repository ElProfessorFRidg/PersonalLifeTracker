import SwiftUI

/// Le verre à pourboires : chaque pièce touchée tombe dedans et rebondit sur le tas.
struct TipGlass: View {
    struct Drop: Identifiable, Equatable {
        let id: Int
        let piece: Int
    }

    @Environment(\.palette) private var palette
    let drops: [Drop]

    private static let size: CGSize = CGSize(width: 190, height: 210)
    private static let floor: CGFloat = 12

    var body: some View {
        let places: [Tips.Place] = Tips.pile(drops.map { $0.piece })
        return ZStack {
            GlassShape().fill(palette.fill.opacity(0.35))
            ForEach(Array(drops.enumerated()), id: \.element.id) { (index: Int, drop: Drop) in
                TipPiece(piece: drop.piece)
                    .modifier(TipFall(angle: places[index].angle, spin: index % 2 == 0 ? 200 : -160))
                    .position(x: TipGlass.size.width / 2 + CGFloat(places[index].x) * 46,
                              y: TipGlass.size.height - TipGlass.floor - CGFloat(places[index].y) - (Tips.isNote(drop.piece) ? 34 : 0))
                    .zIndex(Tips.isNote(drop.piece) ? 0 : 1)
                    .transition(.asymmetric(insertion: .identity, removal: .offset(y: -260).combined(with: .opacity)))
            }
            GlassShape().stroke(palette.textPrimary.opacity(0.35), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).zIndex(2)
            GlassShine().stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 5, lineCap: .round)).zIndex(2)
        }
        .frame(width: TipGlass.size.width, height: TipGlass.size.height)
    }
}

/// Un verre droit, un peu évasé, fond arrondi.
private struct GlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        let top: CGFloat = rect.minY + 34
        let lean: CGFloat = 16
        let round: CGFloat = 18
        let bottom: CGFloat = rect.maxY - 4
        return Path { (path: inout Path) in
            path.move(to: CGPoint(x: rect.minX + 6, y: top))
            path.addLine(to: CGPoint(x: rect.minX + 6 + lean, y: bottom - round))
            path.addQuadCurve(to: CGPoint(x: rect.minX + 6 + lean + round, y: bottom), control: CGPoint(x: rect.minX + 7 + lean, y: bottom))
            path.addLine(to: CGPoint(x: rect.maxX - 6 - lean - round, y: bottom))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - 6 - lean, y: bottom - round), control: CGPoint(x: rect.maxX - 7 - lean, y: bottom))
            path.addLine(to: CGPoint(x: rect.maxX - 6, y: top))
        }
    }
}

private struct GlassShine: Shape {
    func path(in rect: CGRect) -> Path {
        return Path { (path: inout Path) in
            path.move(to: CGPoint(x: rect.minX + 19, y: rect.minY + 52))
            path.addLine(to: CGPoint(x: rect.minX + 27, y: rect.minY + 128))
        }
    }
}

/// La chute, une fois, à l'arrivée. Mouvement réduit : la pièce est déjà posée.
private struct TipFall: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isDown: Bool = false
    let angle: Double
    let spin: Double

    func body(content: Content) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let isPlaced: Bool = isDown || isStill
        return content
            .rotationEffect(.degrees(isPlaced ? angle : angle + spin))
            .offset(y: isPlaced ? 0 : -240)
            .animation(isStill ? nil : .spring(duration: 0.6, bounce: 0.38), value: isDown)
            .onAppear { isDown = true }
    }
}

/// Une pièce ou un billet, dessiné : la valeur se lit, rien n'imite le vrai.
struct TipPiece: View {
    let piece: Int

    var body: some View {
        if Tips.isNote(piece) { note } else { coin }
    }

    private var coin: some View {
        let gold: Color = Color(hex: 0xE8B84A)
        let silver: Color = Color(hex: 0xD5DAE2)
        let rim: Color = piece == 200 ? silver : gold
        let heart: Color = piece == 100 ? silver : gold
        let radius: CGFloat = CGFloat(Tips.radius(piece))
        return ZStack {
            Circle().fill(rim)
            Circle().fill(heart).padding(piece >= 100 ? 5 : 2.5)
            Circle().strokeBorder(Color.black.opacity(0.22), lineWidth: 1)
            Text(piece < 100 ? "\(piece)" : "\(piece / 100)")
                .font(.system(size: piece < 100 ? 11 : 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(hex: 0x4A3711))
        }
        .frame(width: radius * 2, height: radius * 2)
    }

    private var note: some View {
        let color: Color = piece == 500 ? Color(hex: 0x8FA3A0) : (piece == 1000 ? Color(hex: 0xD9705F) : Color(hex: 0x5B8FD0))
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(color)
            .overlay { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 1.2).padding(4) }
            .overlay { Circle().fill(Color.white.opacity(0.28)).frame(width: 26, height: 26) }
            .overlay {
                Text("\(piece / 100)").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1)
            }
            .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.black.opacity(0.18), lineWidth: 1) }
            .frame(width: 46, height: 88)
    }
}
