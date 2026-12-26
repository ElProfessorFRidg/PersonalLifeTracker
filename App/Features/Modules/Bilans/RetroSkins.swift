import SwiftUI

// Les objets de chaque mois. Chacun tient dans une pièce de demi-taille 1 : carré pour le taf, rond pour les cours, pointu pour les courses.

/// Une couche d'un objet, la première étant sa silhouette.
struct RetroLayer {
    let path: Path
    let hex: UInt32
    /// Épaisseur du trait, zéro pour un aplat.
    var line: Double = 0
    var alpha: Double = 1
    /// Un détail qu'on ne voit pas en petit.
    var isFine: Bool = false
}

/// Le visage d'un objet.
enum RetroFace {
    case none
    /// Deux points et un sourire.
    case dots(x: Double, y: Double, scale: Double, hex: UInt32)
    /// Des yeux de charbon et une carotte.
    case snowman
    /// De profil : un seul œil.
    case fish
    /// Taillé dans une citrouille, éclairé de l'intérieur.
    case lantern
    /// L'objet entier est un œil.
    case eyeball
}

// MARK: - Tracés

/// Des formes simples, avec y vers le bas.
enum RetroDraw {
    static func at(_ x: Double, _ y: Double) -> CGPoint { return CGPoint(x: x, y: y) }

    static func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> Path {
        return Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    static func slab(_ x: Double, _ y: Double, _ halfWidth: Double, _ halfHeight: Double, _ corner: Double) -> Path {
        return Path(roundedRect: CGRect(x: x - halfWidth, y: y - halfHeight, width: halfWidth * 2, height: halfHeight * 2), cornerRadius: corner)
    }

    static func shape(_ points: [CGPoint], isClosed: Bool = true) -> Path {
        var path: Path = Path()
        path.addLines(points)
        if isClosed { path.closeSubpath() }
        return path
    }

    static func trait(_ points: CGPoint...) -> Path { return shape(points, isClosed: false) }

    /// Une forme molle qui passe près de chaque point.
    static func soft(_ points: [CGPoint]) -> Path {
        var path: Path = Path()
        guard let first = points.first, let last = points.last else { return path }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: middle(last, first))
        for i in points.indices { path.addQuadCurve(to: middle(points[i], points[(i + 1) % points.count]), control: points[i]) }
        path.closeSubpath()
        return path
    }

    /// Un polygone aux coins ronds.
    static func rounded(_ points: [CGPoint], cut: Double) -> Path {
        var path: Path = Path()
        func toward(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let dx: Double = Double(b.x - a.x)
            let dy: Double = Double(b.y - a.y)
            let length: Double = max(1e-6, (dx * dx + dy * dy).squareRoot())
            let t: Double = min(0.5, cut / length)
            return CGPoint(x: Double(a.x) + dx * t, y: Double(a.y) + dy * t)
        }
        for i in points.indices {
            let before: CGPoint = toward(points[i], points[(i + points.count - 1) % points.count])
            if i == 0 { path.move(to: before) } else { path.addLine(to: before) }
            path.addQuadCurve(to: toward(points[i], points[(i + 1) % points.count]), control: points[i])
        }
        path.closeSubpath()
        return path
    }

    /// Une étoile, un soleil ou un bord dentelé.
    static func star(_ tips: Int, _ outer: Double, _ inner: Double, x: Double = 0, y: Double = 0, turn: Double = 0) -> [CGPoint] {
        return (0..<tips * 2).map { (i: Int) -> CGPoint in
            let angle: Double = Double(i) * Double.pi / Double(tips) - Double.pi / 2 + turn
            let radius: Double = i % 2 == 0 ? outer : inner
            return CGPoint(x: x + cos(angle) * radius, y: y + sin(angle) * radius)
        }
    }

    static func arc(_ x: Double, _ y: Double, _ radius: Double, _ from: Double, _ to: Double) -> Path {
        var path: Path = Path()
        path.move(to: at(x + cos(from) * radius, y + sin(from) * radius))
        path.addArc(center: at(x, y), radius: radius, startAngle: .radians(from), endAngle: .radians(to), clockwise: false)
        return path
    }

    /// Une part de rond.
    static func slice(_ radius: Double, _ from: Double, _ to: Double) -> Path {
        var path: Path = Path()
        path.move(to: at(0, 0))
        path.addArc(center: at(0, 0), radius: radius, startAngle: .radians(from), endAngle: .radians(to), clockwise: false)
        path.closeSubpath()
        return path
    }

    static func curve(_ from: CGPoint, _ control: CGPoint, _ to: CGPoint) -> Path {
        var path: Path = Path()
        path.move(to: from)
        path.addQuadCurve(to: to, control: control)
        return path
    }

    static func many(_ paths: [Path]) -> Path {
        var all: Path = Path()
        for path in paths { all.addPath(path) }
        return all
    }
}

// MARK: - Objets

enum RetroSkins {
    /// Plusieurs couleurs possibles pour un même objet : elles se suivent d'une pièce à l'autre.
    static func layers(_ theme: RetroTheme, _ shape: RetroShape, _ rank: Int) -> [RetroLayer] {
        let list: [[RetroLayer]] = all[theme.rawValue * 3 + shape.rawValue]
        return list.isEmpty ? [] : list[rank % list.count]
    }

    static func face(_ theme: RetroTheme, _ shape: RetroShape) -> RetroFace {
        switch (theme, shape) {
        case (.janvier, .square): return .dots(x: 0, y: -0.02, scale: 1, hex: 0x14456E)
        case (.janvier, .disc): return .snowman
        case (.janvier, .triangle): return .dots(x: 0, y: 0.18, scale: 0.85, hex: 0x0B2A1E)
        case (.mars, .square), (.mars, .disc): return .dots(x: 0, y: 0, scale: 0.6, hex: 0x4A2500)
        case (.avril, _): return .fish
        case (.juin, .square), (.juin, .disc): return .dots(x: 0, y: -0.05, scale: 1, hex: 0x1C1030)
        case (.juin, .triangle): return .dots(x: 0, y: 0, scale: 0.8, hex: 0x4A2A00)
        case (.juillet, .square): return .dots(x: 0, y: -0.3, scale: 0.85, hex: 0x3A1420)
        case (.juillet, .disc): return .dots(x: 0, y: -0.05, scale: 0.95, hex: 0x3A1420)
        case (.septembre, .disc): return .dots(x: 0, y: 0.16, scale: 0.9, hex: 0x5A0A12)
        case (.octobre, .square): return .lantern
        case (.octobre, .disc): return .eyeball
        default: return .none
        }
    }

    private static let all: [[[RetroLayer]]] = RetroTheme.allCases.flatMap { (theme: RetroTheme) -> [[[RetroLayer]]] in
        RetroShape.allCases.map { objects(theme, $0) }
    }

    private static func objects(_ theme: RetroTheme, _ shape: RetroShape) -> [[RetroLayer]] {
        switch theme {
        case .bocal: return []
        case .janvier: return snow(shape)
        case .fevrier: return sweets(shape)
        case .mars: return flowers(shape)
        case .avril: return fish(shape)
        case .mai: return picnic(shape)
        case .juin: return balloons(shape)
        case .juillet: return ices(shape)
        case .aout: return beach(shape)
        case .septembre: return school(shape)
        case .octobre: return spooky(shape)
        case .novembre: return leaves(shape)
        case .decembre: return gifts(shape)
        case .valise: return luggage(shape)
        }
    }

    private static func at(_ x: Double, _ y: Double) -> CGPoint { return CGPoint(x: x, y: y) }
    private static let wedge: [CGPoint] = [at(0, -1.34), at(1.18, 0.67), at(-1.18, 0.67)]

    // MARK: Fin de contrat

    private static func luggage(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let shirt: Path = RetroDraw.rounded([at(-0.34, -0.92), at(0.34, -0.92), at(1.06, -0.62), at(1.02, 0.02), at(0.7, 0.0), at(0.72, 0.96), at(-0.72, 0.96), at(-0.7, 0.0), at(-1.02, 0.02), at(-1.06, -0.62)], cut: 0.12)
            return [(0xE4572E, 0xFFE3B8, 0x8E2A10), (0x2E8C87, 0xFFF1D2, 0x12504C), (0xF2B632, 0x7A3A10, 0x9A6508)].map { (hex: UInt32, band: UInt32, dark: UInt32) -> [RetroLayer] in
                [RetroLayer(path: shirt, hex: hex), RetroLayer(path: RetroDraw.many([RetroDraw.slab(0, 0.2, 0.7, 0.1, 0.01), RetroDraw.slab(0, 0.52, 0.7, 0.1, 0.01)]), hex: band),
                 RetroLayer(path: RetroDraw.arc(0, -0.98, 0.32, 0.2, Double.pi - 0.2), hex: dark, line: 0.13), RetroLayer(path: shirt, hex: dark, line: 0.07)]
            }
        case .disc:
            return [(0xF7F0DF, 0xE4572E, 0xA08E6C), (0x3E6FB0, 0xFFE3B8, 0x1C3D6B), (0xD98FA8, 0xFFF4F0, 0x8A3E58)].map { (hex: UInt32, band: UInt32, dark: UInt32) -> [RetroLayer] in
                [RetroLayer(path: RetroDraw.oval(0, 0, 0.96, 0.96), hex: hex), RetroLayer(path: RetroDraw.arc(0, 0, 0.74, 0.3, 5.2), hex: band, line: 0.17),
                 RetroLayer(path: RetroDraw.arc(0.04, 0.02, 0.38, 1.4, 6.6), hex: dark, line: 0.1), RetroLayer(path: RetroDraw.oval(0, 0, 0.96, 0.96), hex: dark, line: 0.07)]
            }
        case .triangle:
            // Un cintre.
            return [[RetroLayer(path: RetroDraw.arc(0.04, -1.5, 0.24, 2.6, 7.6), hex: 0x6E7F8C, line: 0.12), RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.4), hex: 0xC98A45),
                     RetroLayer(path: RetroDraw.rounded([at(0, -0.62), at(0.62, 0.36), at(-0.62, 0.36)], cut: 0.18), hex: 0x7A4A1E), RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.4), hex: 0x7A4A1E, line: 0.07)]]
        }
    }

    // MARK: Janvier

    private static func snow(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let body: Path = RetroDraw.slab(0, 0, 0.98, 0.98, 0.34)
            return [[RetroLayer(path: body, hex: 0xA6DBF7), RetroLayer(path: RetroDraw.slab(-0.05, -0.05, 0.76, 0.76, 0.24), hex: 0xD6F1FD),
                     RetroLayer(path: RetroDraw.shape([at(-0.62, -0.1), at(-0.1, -0.62), at(0.12, -0.62), at(-0.62, 0.12)]), hex: 0xFFFFFF, isFine: true),
                     RetroLayer(path: body, hex: 0x4E93C6, line: 0.08)]]
        case .disc:
            let body: Path = RetroDraw.oval(0, 0, 0.98, 0.98)
            return [[RetroLayer(path: body, hex: 0xC3DCEC), RetroLayer(path: RetroDraw.oval(-0.08, -0.1, 0.84, 0.82), hex: 0xFFFFFF),
                     RetroLayer(path: body, hex: 0x6FA3C6, line: 0.07)]]
        case .triangle:
            return [[RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.4), hex: 0x23845A),
                     RetroLayer(path: RetroDraw.soft([at(0, -1.3), at(0.5, -0.42), at(0.24, -0.5), at(0, -0.3), at(-0.24, -0.5), at(-0.5, -0.42)]), hex: 0xFFFFFF),
                     RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.4), hex: 0x0E4A31, line: 0.07)]]
        }
    }

    // MARK: Février

    private static func sweets(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            return [(0x5B2817, 0x7A3A23, 0xFFD9BE), (0x8C4A26, 0xAD6536, 0x4A1D10), (0xF3DDBE, 0xFFF1DB, 0xB3123F)].map { (dark: UInt32, light: UInt32, sauce: UInt32) -> [RetroLayer] in
                [RetroLayer(path: RetroDraw.slab(0, 0, 0.97, 0.97, 0.22), hex: dark), RetroLayer(path: RetroDraw.slab(0, -0.04, 0.72, 0.7, 0.16), hex: light),
                 RetroLayer(path: RetroDraw.trait(at(-0.62, 0.2), at(-0.36, -0.4), at(-0.12, 0.26), at(0.14, -0.4), at(0.38, 0.26), at(0.62, -0.3)), hex: sauce, line: 0.13)]
            }
        case .disc:
            return [(0xD8315F, 0xFF8FAB), (0xF6E3C8, 0xFFFFFF), (0x6B2C1A, 0xA45A3A)].map { (dark: UInt32, light: UInt32) -> [RetroLayer] in
                [RetroLayer(path: RetroDraw.soft(RetroDraw.star(12, 1.06, 0.84)), hex: 0xE9B44C), RetroLayer(path: RetroDraw.oval(0, 0, 0.74, 0.74), hex: dark),
                 RetroLayer(path: RetroDraw.arc(0, 0, 0.46, 3.3, 5.4), hex: light, line: 0.14), RetroLayer(path: RetroDraw.oval(0.18, 0.2, 0.13, 0.13), hex: light, isFine: true)]
            }
        case .triangle:
            let body: Path = RetroDraw.soft([at(0, -1.7), at(0.2, -0.72), at(1.06, 0.05), at(1.12, 0.72), at(0, 0.7), at(-1.12, 0.72), at(-1.06, 0.05), at(-0.2, -0.72)])
            return [[RetroLayer(path: body, hex: 0xE9B44C), RetroLayer(path: RetroDraw.curve(at(-0.1, -0.7), at(-0.7, -0.1), at(-0.62, 0.4)), hex: 0xFFF0B8, line: 0.15),
                     RetroLayer(path: RetroDraw.curve(at(0.16, -0.5), at(0.5, 0), at(0.4, 0.5)), hex: 0xB9822A, line: 0.09, isFine: true)]]
        }
    }

    // MARK: Mars

    private static func flowers(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let petals: Path = RetroDraw.many([(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { RetroDraw.oval($0.0 * 0.46, $0.1 * 0.46, 0.53, 0.53) })
            return [(0xF0442E, 0xA81E14), (0x7A4FD6, 0x47249A), (0xFF6FA8, 0xB82663)].map { (hex: UInt32, dark: UInt32) -> [RetroLayer] in
                [RetroLayer(path: petals, hex: hex), RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(-0.72, -0.72), at(-0.4, -0.4)), RetroDraw.trait(at(0.72, -0.72), at(0.4, -0.4)),
                                                                                     RetroDraw.trait(at(0.72, 0.72), at(0.4, 0.4)), RetroDraw.trait(at(-0.72, 0.72), at(-0.4, 0.4))]),
                                                               hex: dark, line: 0.09, isFine: true),
                 RetroLayer(path: RetroDraw.oval(0, 0, 0.42, 0.42), hex: 0xFFD84A)]
            }
        case .disc:
            let petals: Path = RetroDraw.many((0..<9).map { (i: Int) -> Path in
                let turn: CGAffineTransform = CGAffineTransform(translationX: 0, y: 0).rotated(by: Double(i) * Double.pi * 2 / 9)
                return RetroDraw.oval(0, -0.66, 0.27, 0.35).applying(turn)
            })
            return [[RetroLayer(path: petals, hex: 0xFFFFFF), RetroLayer(path: petals, hex: 0x9DB4C6, line: 0.045, isFine: true), RetroLayer(path: RetroDraw.oval(0, 0, 0.45, 0.45), hex: 0xFFB81F)]]
        case .triangle:
            let leaf: Path = RetroDraw.soft([at(0, -1.7), at(0.7, -0.5), at(0.98, 0.3), at(0.4, 0.72), at(0, 0.68), at(-0.4, 0.72), at(-0.98, 0.3), at(-0.7, -0.5)])
            return [[RetroLayer(path: leaf, hex: 0x2E9A4B), RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(0, -1), at(0, 0.62)), RetroDraw.trait(at(0, 0.3), at(0.42, -0.05)),
                                                                                                RetroDraw.trait(at(0, 0.3), at(-0.42, -0.05))]), hex: 0x14602B, line: 0.09)]]
        }
    }

    // MARK: Avril

    private static func fish(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let body: Path = RetroDraw.soft([at(-0.7, -0.5), at(-0.1, -0.86), at(0.62, -0.78), at(1.08, -0.1), at(0.98, 0.42), at(0.3, 0.86), at(-0.4, 0.74), at(-0.72, 0.36)])
            let fins: Path = RetroDraw.many([RetroDraw.soft([at(-0.44, 0), at(-1.02, -0.72), at(-1.06, -0.1), at(-0.86, 0), at(-1.06, 0.12), at(-1.02, 0.74)]),
                                             RetroDraw.soft([at(-0.42, -0.5), at(-0.2, -1.08), at(0.36, -1.02), at(0.4, -0.6)]), RetroDraw.soft([at(-0.2, 0.6), at(-0.06, 1.06), at(0.3, 0.98), at(0.26, 0.6)])])
            return [(0xFF7A2E, 0xFFFFFF, 0xD9490F), (0xFFD23F, 0x2B5FD9, 0xE09A00), (0xF2557B, 0xFFE0E8, 0xB81E48)].map { (hex: UInt32, band: UInt32, fin: UInt32) -> [RetroLayer] in
                [RetroLayer(path: fins, hex: fin), RetroLayer(path: body, hex: hex),
                 RetroLayer(path: RetroDraw.curve(at(-0.18, -0.62), at(0.12, 0), at(-0.18, 0.6)), hex: band, line: 0.24)]
            }
        case .disc:
            return [[RetroLayer(path: RetroDraw.shape(RetroDraw.star(14, 1.02, 0.78)), hex: 0xE58A00), RetroLayer(path: RetroDraw.oval(0, 0, 0.82, 0.8), hex: 0xFFC53D),
                     RetroLayer(path: RetroDraw.soft([at(-0.7, 0.2), at(0.7, 0.2), at(0.5, 0.78), at(-0.5, 0.78)]), hex: 0xFFF3CF),
                     RetroLayer(path: RetroDraw.many([RetroDraw.oval(-0.4, -0.34, 0.09, 0.09), RetroDraw.oval(-0.12, -0.54, 0.07, 0.07), RetroDraw.oval(-0.56, -0.02, 0.06, 0.06)]), hex: 0xC46A00, isFine: true)]]
        case .triangle:
            return [[RetroLayer(path: RetroDraw.rounded([at(-0.1, -1.36), at(1.16, 0.5), at(-1.1, 0.68)], cut: 0.34), hex: 0x8E4FE0),
                     RetroLayer(path: RetroDraw.many([RetroDraw.curve(at(-0.2, -0.86), at(0.1, 0), at(-0.1, 0.56)), RetroDraw.curve(at(-0.62, -0.1), at(-0.46, 0.2), at(-0.6, 0.6))]), hex: 0xFFE27A, line: 0.17)]]
        }
    }

    // MARK: Mai

    private static func picnic(_ shape: RetroShape) -> [[RetroLayer]] {
        let ink: UInt32 = 0x2A1710
        switch shape {
        case .square:
            let crust: Path = RetroDraw.soft([at(-1.02, -0.98), at(0, -0.86), at(1.02, -0.98), at(1.12, -0.36), at(0.84, 0), at(1, 1.02), at(0, 0.94), at(-1, 1.02), at(-0.84, 0), at(-1.12, -0.36)])
            let slice: Path = RetroDraw.slab(0, 0.04, 0.68, 0.68, 0.24)
            let jam: Path = RetroDraw.soft([at(-0.62, -0.5), at(0.1, -0.66), at(0.66, -0.42), at(0.5, 0.1), at(0.6, 0.52), at(0.1, 0.4), at(-0.2, 0.64), at(-0.62, 0.34), at(-0.44, 0)])
            return [0xD9303F, 0x7FB53A, 0xF7B21E].map { (hex: UInt32) -> [RetroLayer] in
                [RetroLayer(path: crust, hex: 0xC27A35), RetroLayer(path: slice, hex: 0xFBE3B0), RetroLayer(path: jam, hex: hex),
                 RetroLayer(path: RetroDraw.oval(-0.2, -0.24, 0.13, 0.08), hex: 0xFFFFFF, alpha: 0.7, isFine: true), RetroLayer(path: crust, hex: ink, line: 0.1)]
            }
        case .disc:
            let body: Path = RetroDraw.oval(0, 0.03, 0.96, 0.92)
            return [[RetroLayer(path: body, hex: 0xE63A2C), RetroLayer(path: RetroDraw.arc(0, 0.03, 0.66, 3.5, 4.4), hex: 0xFFB4A2, line: 0.13),
                     RetroLayer(path: body, hex: ink, line: 0.1), RetroLayer(path: RetroDraw.shape(RetroDraw.star(5, 0.56, 0.2, y: -0.56, turn: 0.3)), hex: 0x3F8F3A)]]
        case .triangle:
            let body: Path = RetroDraw.rounded(wedge, cut: 0.22)
            return [[RetroLayer(path: body, hex: 0xFFCB3D), RetroLayer(path: RetroDraw.many([RetroDraw.oval(-0.36, 0.28, 0.2, 0.18), RetroDraw.oval(0.3, 0.12, 0.15, 0.14), RetroDraw.oval(0, -0.44, 0.13, 0.13)]), hex: 0xD98E12),
                     RetroLayer(path: body, hex: ink, line: 0.1)]]
        }
    }

    // MARK: Juin

    private static func balloons(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let body: Path = RetroDraw.soft([at(-1.12, -1.12), at(0, -0.78), at(1.12, -1.12), at(0.82, 0), at(1.12, 1.12), at(0, 0.78), at(-1.12, 1.12), at(-0.82, 0)])
            return [(0xFF4F6D, 0xFFA3B3), (0x3F6BFF, 0xA5BBFF), (0xFFB300, 0xFFE59A), (0x18B887, 0x95EACB)].map { (hex: UInt32, shine: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: RetroDraw.curve(at(-0.66, -0.3), at(-0.6, -0.62), at(-0.26, -0.64)), hex: shine, line: 0.16),
                 RetroLayer(path: RetroDraw.curve(at(0, 0.86), at(0.3, 1.3), at(0, 1.8)), hex: 0x4A3A5C, line: 0.05, alpha: 0.6, isFine: true)]
            }
        case .disc:
            let body: Path = RetroDraw.soft([at(-0.66, -0.9), at(0.66, -0.9), at(1.14, -0.24), at(0.86, 0.6), at(0.2, 1.02), at(-0.2, 1.02), at(-0.86, 0.6), at(-1.14, -0.24)])
            return [(0xC24BE8, 0xEAB2FA), (0x12B5D6, 0x9DEBF7), (0xFF7A1A, 0xFFC79A)].map { (hex: UInt32, shine: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: RetroDraw.oval(-0.44, -0.46, 0.15, 0.22), hex: shine),
                 RetroLayer(path: RetroDraw.shape([at(-0.14, 1.04), at(0.14, 1.04), at(0, 0.84)]), hex: hex),
                 RetroLayer(path: RetroDraw.curve(at(0, 1), at(-0.3, 1.4), at(0, 1.9)), hex: 0x4A3A5C, line: 0.05, alpha: 0.6, isFine: true)]
            }
        case .triangle:
            return [[RetroLayer(path: RetroDraw.rounded(RetroDraw.star(5, 1.24, 0.66, y: -0.06), cut: 0.22), hex: 0xFFD02E),
                     RetroLayer(path: RetroDraw.trait(at(-0.3, -0.44), at(0, -0.9)), hex: 0xFFF2BC, line: 0.13)]]
        }
    }

    // MARK: Juillet

    private static func ices(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let body: Path = RetroDraw.slab(0, -0.2, 0.8, 0.78, 0.5)
            return [(0xFF5C8A, 0xFFD0DE), (0x6B3A22, 0xC98B5E), (0x8AD94E, 0xDDF7BF), (0xFF9A2E, 0xFFE0B0)].map { (hex: UInt32, light: UInt32) -> [RetroLayer] in
                [RetroLayer(path: RetroDraw.many([RetroDraw.slab(0, 0.76, 0.17, 0.24, 0.14)]), hex: 0xDDAE6B), RetroLayer(path: body, hex: hex),
                 RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(-0.36, 0.1), at(-0.36, 0.34)), RetroDraw.trait(at(0, 0.1), at(0, 0.34)), RetroDraw.trait(at(0.36, 0.1), at(0.36, 0.34))]), hex: light, line: 0.13),
                 RetroLayer(path: RetroDraw.curve(at(-0.56, -0.36), at(-0.5, -0.74), at(-0.2, -0.78)), hex: 0xFFFFFF, line: 0.11, alpha: 0.7, isFine: true)]
            }
        case .disc:
            let body: Path = RetroDraw.soft([at(-0.7, -0.88), at(0.7, -0.88), at(1.12, -0.1), at(1.02, 0.66), at(0.72, 0.5), at(0.5, 1.02), at(0.18, 0.62), at(-0.12, 1), at(-0.4, 0.62), at(-0.74, 0.98), at(-1.02, 0.6), at(-1.12, -0.1)])
            return [(0xFFFFFF, 0xF3D9A4), (0xFFB7C9, 0xE4648A), (0xB9F0D6, 0x2FA67A), (0xC7A6FF, 0x7446C7)].map { (hex: UInt32, dot: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(-0.5, -0.5), at(-0.36, -0.62)), RetroDraw.trait(at(0.1, -0.74), at(0.26, -0.66)),
                                                                                       RetroDraw.trait(at(0.56, -0.34), at(0.6, -0.16)), RetroDraw.trait(at(-0.66, 0.16), at(-0.56, 0.3)), RetroDraw.trait(at(0.6, 0.24), at(0.46, 0.34))]), hex: dot, line: 0.11),
                 RetroLayer(path: body, hex: dot, line: 0.06, alpha: 0.6)]
            }
        case .triangle:
            return [[RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.24), hex: 0x1F9A4C), RetroLayer(path: RetroDraw.rounded([at(0, -1.26), at(0.98, 0.42), at(-0.98, 0.42)], cut: 0.18), hex: 0xF4FFE8),
                     RetroLayer(path: RetroDraw.rounded([at(0, -1.18), at(0.84, 0.28), at(-0.84, 0.28)], cut: 0.16), hex: 0xFF3B4E),
                     RetroLayer(path: RetroDraw.many([RetroDraw.oval(-0.34, 0.02, 0.07, 0.11), RetroDraw.oval(0.32, 0.04, 0.07, 0.11), RetroDraw.oval(0, -0.4, 0.07, 0.11)]), hex: 0x2A0A10)]]
        }
    }

    // MARK: Août

    private static func beach(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let body: Path = RetroDraw.shape([at(-0.94, 0.96), at(-0.86, -0.94), at(-0.5, -0.94), at(-0.5, -0.56), at(-0.18, -0.56), at(-0.18, -0.94), at(0.18, -0.94), at(0.18, -0.56), at(0.5, -0.56),
                                              at(0.5, -0.94), at(0.86, -0.94), at(0.94, 0.96)])
            return [[RetroLayer(path: body, hex: 0xE7B45C), RetroLayer(path: RetroDraw.shape([at(0.42, 0.94), at(0.4, -0.5), at(0.86, -0.5), at(0.92, 0.94)]), hex: 0xCB9239, alpha: 0.7),
                     RetroLayer(path: RetroDraw.many([RetroDraw.oval(0, 0.36, 0.26, 0.26), RetroDraw.slab(0, 0.66, 0.26, 0.3, 0.01)]), hex: 0x8C5A1C),
                     RetroLayer(path: RetroDraw.many([RetroDraw.slab(-0.56, -0.12, 0.08, 0.15, 0.08), RetroDraw.slab(0.56, -0.12, 0.08, 0.15, 0.08)]), hex: 0x8C5A1C, isFine: true),
                     RetroLayer(path: body, hex: 0x8C5A1C, line: 0.07)]]
        case .disc:
            let third: Double = Double.pi / 3
            return [(0xF23D4F, 0xFFD23F), (0x1F78E0, 0xFF8A3D)].map { (one: UInt32, two: UInt32) -> [RetroLayer] in
                [RetroLayer(path: RetroDraw.oval(0, 0, 0.98, 0.98), hex: 0xFFFFFF), RetroLayer(path: RetroDraw.many([RetroDraw.slice(0.98, 0, third), RetroDraw.slice(0.98, 3 * third, 4 * third)]), hex: one),
                 RetroLayer(path: RetroDraw.many([RetroDraw.slice(0.98, 2 * third, 3 * third), RetroDraw.slice(0.98, 5 * third, 6 * third)]), hex: two),
                 RetroLayer(path: RetroDraw.oval(0, 0, 0.2, 0.2), hex: 0xFFFFFF, isFine: true), RetroLayer(path: RetroDraw.oval(0, 0, 0.96, 0.96), hex: 0x173A5E, line: 0.06, alpha: 0.55)]
            }
        case .triangle:
            let body: Path = RetroDraw.soft([at(-0.3, -1.12), at(0.3, -1.12), at(0.98, -0.5), at(1.2, 0.2), at(0.5, 0.42), at(0.34, 0.76), at(-0.34, 0.76), at(-0.5, 0.42), at(-1.2, 0.2), at(-0.98, -0.5)])
            return [[RetroLayer(path: body, hex: 0xFF7F6B), RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(0, 0.5), at(0, -0.86)), RetroDraw.trait(at(-0.08, 0.5), at(-0.54, -0.6)), RetroDraw.trait(at(0.08, 0.5), at(0.54, -0.6)),
                                                                                            RetroDraw.trait(at(-0.14, 0.5), at(-0.86, -0.08)), RetroDraw.trait(at(0.14, 0.5), at(0.86, -0.08))]), hex: 0xFFD9CC, line: 0.09)]]
        }
    }

    // MARK: Septembre

    private static func school(_ shape: RetroShape) -> [[RetroLayer]] {
        let ink: UInt32 = 0x16235E
        switch shape {
        case .square:
            let body: Path = RetroDraw.slab(0, 0, 0.94, 0.96, 0.16)
            return [(0xE8463A, 0xB02A22), (0x3B7BE8, 0x2355B0), (0x35A86B, 0x1F7547)].map { (hex: UInt32, spine: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: RetroDraw.slab(-0.72, 0, 0.2, 0.94, 0.14), hex: spine), RetroLayer(path: RetroDraw.slab(0.2, -0.26, 0.5, 0.34, 0.07), hex: 0xFFFFFF),
                 RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(-0.12, -0.36), at(0.5, -0.36)), RetroDraw.trait(at(-0.12, -0.14), at(0.3, -0.14))]), hex: ink, line: 0.07, isFine: true),
                 RetroLayer(path: body, hex: ink, line: 0.09)]
            }
        case .disc:
            let body: Path = RetroDraw.soft([at(0, -0.56), at(0.56, -0.92), at(1.12, -0.34), at(0.94, 0.56), at(0.42, 1.04), at(0, 0.84), at(-0.42, 1.04), at(-0.94, 0.56), at(-1.12, -0.34), at(-0.56, -0.92)])
            return [[RetroLayer(path: body, hex: 0xF2503F), RetroLayer(path: RetroDraw.curve(at(-0.74, -0.06), at(-0.74, -0.44), at(-0.46, -0.54)), hex: 0xFFC4B8, line: 0.12), RetroLayer(path: body, hex: ink, line: 0.09),
                     RetroLayer(path: RetroDraw.soft([at(0.02, -0.62), at(0.12, -1.08), at(0.62, -1.12), at(0.5, -0.7)]), hex: 0x35A86B), RetroLayer(path: RetroDraw.trait(at(0, -0.56), at(-0.08, -0.98)), hex: ink, line: 0.1)]]
        case .triangle:
            let body: Path = RetroDraw.rounded(wedge, cut: 0.12)
            let hole: Path = RetroDraw.rounded([at(0, -0.62), at(0.56, 0.32), at(-0.56, 0.32)], cut: 0.08)
            return [[RetroLayer(path: body, hex: 0xFFC629), RetroLayer(path: hole, hex: 0xFFFBEA), RetroLayer(path: hole, hex: ink, line: 0.07), RetroLayer(path: body, hex: ink, line: 0.09),
                     RetroLayer(path: RetroDraw.many([-0.66, -0.33, 0, 0.33, 0.66].map { RetroDraw.trait(at($0, 0.64), at($0, 0.48)) }), hex: ink, line: 0.05, isFine: true)]]
        }
    }

    // MARK: Octobre

    private static func spooky(_ shape: RetroShape) -> [[RetroLayer]] {
        let ink: UInt32 = 0x1D0C2B
        switch shape {
        case .square:
            let body: Path = RetroDraw.soft([at(-0.5, -0.92), at(0, -0.76), at(0.5, -0.92), at(1.1, -0.56), at(1.12, 0.52), at(0.52, 1.04), at(0, 0.92), at(-0.52, 1.04), at(-1.12, 0.52), at(-1.1, -0.56)])
            return [[RetroLayer(path: body, hex: 0xF5781A), RetroLayer(path: RetroDraw.many([RetroDraw.curve(at(-0.42, -0.74), at(-0.86, 0.1), at(-0.42, 0.88)), RetroDraw.curve(at(0.42, -0.74), at(0.86, 0.1), at(0.42, 0.88))]), hex: 0xC4500A, line: 0.09),
                     RetroLayer(path: body, hex: ink, line: 0.1), RetroLayer(path: RetroDraw.shape([at(-0.14, -0.72), at(-0.06, -1.06), at(0.26, -1.08), at(0.14, -0.72)]), hex: 0x4F9A3C)]]
        case .disc:
            let body: Path = RetroDraw.oval(0, 0, 0.96, 0.96)
            return [[RetroLayer(path: body, hex: 0xF7F3E6), RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(-0.86, 0.16), at(-0.62, 0.1), at(-0.54, 0.24)), RetroDraw.trait(at(0.84, -0.24), at(0.64, -0.12), at(0.52, -0.26)),
                                                                                            RetroDraw.trait(at(0.2, 0.86), at(0.16, 0.64))]), hex: 0xE0364A, line: 0.06, isFine: true), RetroLayer(path: body, hex: ink, line: 0.09)]]
        case .triangle:
            return [[RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.36), hex: 0xFFD23F), RetroLayer(path: RetroDraw.shape([at(-0.44, -0.6), at(0.44, -0.6), at(0.84, 0.1), at(-0.84, 0.1)]), hex: 0xFF7A1A),
                     RetroLayer(path: RetroDraw.soft([at(0, -1.7), at(0.5, -0.6), at(0.3, -0.52), at(-0.3, -0.52), at(-0.5, -0.6)]), hex: 0xFFFFFF), RetroLayer(path: RetroDraw.rounded(wedge, cut: 0.36), hex: ink, line: 0.09)]]
        }
    }

    // MARK: Novembre

    private static func leaves(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            // Une feuille d'érable, tige en bas.
            let body: Path = RetroDraw.shape([at(0, -1.02), at(0.24, -0.6), at(0.52, -0.78), at(0.44, -0.26), at(0.98, -0.5), at(0.86, -0.12), at(1.02, 0.06), at(0.6, 0.36), at(0.66, 0.58), at(0.1, 0.52),
                                              at(-0.1, 0.52), at(-0.66, 0.58), at(-0.6, 0.36), at(-1.02, 0.06), at(-0.86, -0.12), at(-0.98, -0.5), at(-0.44, -0.26), at(-0.52, -0.78), at(-0.24, -0.6)])
            return [(0xD2491E, 0x7A220A), (0xE7A126, 0x8E5706), (0x9C2F3A, 0x561018)].map { (hex: UInt32, vein: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: body, hex: hex, line: 0.16),
                 RetroLayer(path: RetroDraw.many([RetroDraw.trait(at(0, -0.7), at(0, 1)), RetroDraw.trait(at(0, 0.36), at(0.62, -0.1)), RetroDraw.trait(at(0, 0.36), at(-0.62, -0.1))]), hex: vein, line: 0.08)]
            }
        case .disc:
            let body: Path = RetroDraw.soft([at(0, -1.3), at(0.7, -0.72), at(1.1, 0.1), at(0.8, 0.86), at(0, 1), at(-0.8, 0.86), at(-1.1, 0.1), at(-0.7, -0.72)])
            return [[RetroLayer(path: body, hex: 0x6B2F14), RetroLayer(path: RetroDraw.soft([at(-0.84, 0.36), at(0, 0.2), at(0.84, 0.36), at(0.72, 0.84), at(0, 0.98), at(-0.72, 0.84)]), hex: 0xDDB37A),
                     RetroLayer(path: RetroDraw.curve(at(-0.58, 0.06), at(-0.6, -0.36), at(-0.24, -0.66)), hex: 0xC07A4A, line: 0.13)]]
        case .triangle:
            return [[RetroLayer(path: RetroDraw.many([RetroDraw.slab(0, 0.36, 0.34, 0.36, 0.2)]), hex: 0xF7E7CB),
                     RetroLayer(path: RetroDraw.soft([at(0, -1.62), at(0.86, -0.62), at(1.34, 0.28), at(0, 0.12), at(-1.34, 0.28), at(-0.86, -0.62)]), hex: 0xC0361F),
                     RetroLayer(path: RetroDraw.many([RetroDraw.oval(-0.38, -0.32, 0.16, 0.13), RetroDraw.oval(0.36, -0.2, 0.18, 0.14), RetroDraw.oval(0.06, -0.72, 0.12, 0.1)]), hex: 0xFFF3DD)]]
        }
    }

    // MARK: Décembre

    private static func gifts(_ shape: RetroShape) -> [[RetroLayer]] {
        switch shape {
        case .square:
            let body: Path = RetroDraw.slab(0, 0.08, 0.92, 0.88, 0.12)
            let bow: Path = RetroDraw.many([RetroDraw.soft([at(0, -0.7), at(-0.56, -1.2), at(-0.72, -0.76)]), RetroDraw.soft([at(0, -0.7), at(0.56, -1.2), at(0.72, -0.76)])])
            return [(0xFFF1D6, 0xD8283B), (0xF2B632, 0x0F5C3C), (0x3FA7D6, 0xFFF1D6)].map { (hex: UInt32, ribbon: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: RetroDraw.many([RetroDraw.slab(0, 0.08, 0.15, 0.88, 0.01), RetroDraw.slab(0, 0.06, 0.92, 0.14, 0.01)]), hex: ribbon), RetroLayer(path: bow, hex: ribbon)]
            }
        case .disc:
            let body: Path = RetroDraw.oval(0, 0.08, 0.9, 0.9)
            return [(0xF04A5A, 0xFFF1D6), (0xF2B632, 0xFFFFFF), (0x8FD6F2, 0x14507A)].map { (hex: UInt32, band: UInt32) -> [RetroLayer] in
                [RetroLayer(path: body, hex: hex), RetroLayer(path: RetroDraw.trait(at(-0.82, 0.16), at(-0.5, -0.06), at(-0.18, 0.2), at(0.16, -0.06), at(0.5, 0.2), at(0.82, 0)), hex: band, line: 0.14),
                 RetroLayer(path: RetroDraw.slab(0, -0.88, 0.2, 0.13, 0.05), hex: 0xE3C173), RetroLayer(path: RetroDraw.oval(-0.36, -0.36, 0.13, 0.16), hex: 0xFFFFFF, alpha: 0.7, isFine: true)]
            }
        case .triangle:
            return [[RetroLayer(path: RetroDraw.soft([at(0.1, -1.5), at(0.62, -0.7), at(1.06, 0.4), at(0, 0.3), at(-1.06, 0.4), at(-0.56, -0.7)]), hex: 0xE23A48), RetroLayer(path: RetroDraw.slab(0, 0.42, 1.06, 0.24, 0.24), hex: 0xFFFFFF),
                     RetroLayer(path: RetroDraw.oval(0.06, -1.1, 0.24, 0.24), hex: 0xFFFFFF)]]
        }
    }
}
