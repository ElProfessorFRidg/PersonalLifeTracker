import SwiftUI

// Ce qu'on remplit à la dernière page : un récipient par mois, puis l'étiquette avec le total.

/// Un pinceau à l'échelle du récipient : l'intérieur va de 0 à 1 en largeur, et de 0 à sa hauteur vers le bas.
struct RetroPen<Brush: RetroBrush> {
    let brush: Brush
    let place: CGAffineTransform
    let unit: Double
    let alpha: Double

    init(_ brush: Brush, x: Double, y: Double, unit: Double, angle: Double = 0, alpha: Double = 1) {
        self.brush = brush
        self.unit = unit
        self.alpha = alpha
        place = CGAffineTransform(translationX: x, y: y).rotated(by: angle).scaledBy(x: unit, y: unit)
    }

    func fill(_ path: Path, _ hex: UInt32, _ a: Double = 1) { brush.fill(path.applying(place), hex, a * alpha) }
    func line(_ path: Path, _ hex: UInt32, _ width: Double, _ a: Double = 1) { brush.stroke(path.applying(place), hex, width: width * unit, a * alpha) }
}

enum RetroVessels {
    private static func at(_ x: Double, _ y: Double) -> CGPoint { return CGPoint(x: x, y: y) }

    /// Le contour de l'intérieur, le même que celui qui retient les pièces.
    static func outline(_ theme: RetroTheme) -> Path {
        let v: RetroVessel = theme.vessel
        if theme.isRising {
            // Retourné : l'arrondi du fond est en haut.
            return Path(roundedRect: CGRect(x: 0, y: 0, width: 1, height: v.height),
                        cornerRadii: RectangleCornerRadii(topLeading: v.corner, bottomLeading: v.dome, bottomTrailing: v.dome, topTrailing: v.corner), style: .circular)
        }
        if v.taper > 0 {
            var path: Path = Path()
            let slope: Double = v.taper / v.height
            path.move(to: at(0, 0))
            path.addLine(to: at(1, 0))
            path.addLine(to: at(1 - v.taper + slope * v.corner, v.height - v.corner))
            path.addQuadCurve(to: at(1 - v.taper - v.corner, v.height), control: at(1 - v.taper, v.height))
            path.addLine(to: at(v.taper + v.corner, v.height))
            path.addQuadCurve(to: at(v.taper - slope * v.corner, v.height - v.corner), control: at(v.taper, v.height))
            path.closeSubpath()
            return path
        }
        let up: Double = theme == .bocal ? v.corner * 0.45 : v.dome
        return Path(roundedRect: CGRect(x: 0, y: 0, width: 1, height: v.height),
                    cornerRadii: RectangleCornerRadii(topLeading: up, bottomLeading: v.corner, bottomTrailing: v.corner, topTrailing: up), style: .circular)
    }

    // MARK: Derrière les pièces

    static func back<Brush: RetroBrush>(_ theme: RetroTheme, _ pen: RetroPen<Brush>, _ look: RetroLook, time: Double) {
        let h: Double = theme.vessel.height
        let inside: Path = outline(theme)
        switch theme {
        case .bocal, .fevrier:
            pen.fill(inside, look.soft)
        case .janvier:
            pen.fill(RetroDraw.shape([at(0.2, 0.9), at(0.8, 0.9), at(0.9, 1.3), at(0.1, 1.3)]), 0x7A1F2B)
            pen.fill(inside, look.soft)
            pen.fill(RetroDraw.soft([at(0.02, 0.62), at(0.3, 0.52), at(0.6, 0.6), at(0.98, 0.5), at(0.86, 0.9), at(0.5, 1.08), at(0.14, 0.9)]), 0x5C95C6)
        case .mars:
            pen.fill(inside, look.soft)
            for i in 0..<18 { pen.fill(RetroDraw.oval(0.2 + 0.6 * RetroPlan.spread(i, 0.7549), h * (0.08 + 0.84 * RetroPlan.spread(i, 0.5698)), 0.012, 0.009), 0x8B5237) }
        case .avril:
            pen.fill(inside, 0xD6F3F7)
            var water: Path = Path()
            water.move(to: at(0, h))
            for i in 0...16 { water.addLine(to: at(Double(i) / 16, 0.07 + sin(Double(i) * 0.9 + time * 1.6) * 0.008)) }
            water.addLine(to: at(1, h))
            water.closeSubpath()
            pen.fill(water, look.soft)
            pen.fill(RetroDraw.soft([at(0, h - 0.08), at(0.3, h - 0.13), at(0.7, h - 0.07), at(1, h - 0.12), at(1, h), at(0, h)]), 0xF3D9A0)
            for (x, tall) in [(0.1, 0.5), (0.18, 0.34), (0.86, 0.56), (0.93, 0.36)] {
                pen.line(RetroDraw.curve(at(x, h - 0.05), at(x + 0.07 + sin(time * 1.3 + x * 9) * 0.03, h - tall * 0.5), at(x + sin(time * 1.3 + x * 9) * 0.04, h - tall)), 0x1C7F66, 0.028)
            }
        case .mai:
            handle(pen, 0x8A5426)
            pen.fill(inside, look.soft)
        case .juin:
            pen.fill(inside, 0xFFF4DC)
            for (i, x) in [0.0, 0.4, 0.8].enumerated() { pen.fill(RetroDraw.soft([at(0.5, 0), at(x + 0.02, h * 0.3), at(x + 0.04, h * 0.66), at(0.5, h), at(x + 0.16, h * 0.66), at(x + 0.18, h * 0.3)]), [0xFFD0DA, 0xCFE3FF, 0xFFD0DA][i]) }
        case .juillet:
            pen.line(RetroDraw.trait(at(0.5, h), at(0.5, h + 0.3)), 0xF7B9C9, 0.07)
            pen.fill(RetroDraw.oval(0.5, h + 0.33, 0.25, 0.045), 0xF7B9C9)
            pen.fill(inside, look.soft)
        case .aout:
            pen.line(RetroDraw.curve(at(0.03, 0.03), at(0.5, -0.78), at(0.97, 0.03)), 0xFFFFFF, 0.035)
            pen.fill(inside, look.soft)
        case .septembre:
            pen.line(RetroDraw.many([RetroDraw.curve(at(0.36, 0.02), at(0.36, -0.17), at(0.5, -0.17)), RetroDraw.curve(at(0.5, -0.17), at(0.64, -0.17), at(0.64, 0.02))]), 0xB4532A, 0.06)
            pen.fill(inside, look.soft)
        case .octobre:
            fire(pen, h, time)
            pen.fill(inside, look.soft)
        case .novembre:
            // Les bras, la roue et le pied.
            pen.line(RetroDraw.trait(at(0.3, h + 0.02), at(1.17, h * 0.18)), 0x7A4A26, 0.05)
            pen.line(RetroDraw.trait(at(0.76, h), at(0.84, h + 0.26)), 0x7A4A26, 0.05)
            pen.fill(inside, look.soft)
        case .decembre:
            fir(pen, h)
        case .valise:
            pen.fill(RetroDraw.many([RetroDraw.slab(0.16, h + 0.05, 0.055, 0.04, 0.03), RetroDraw.slab(0.84, h + 0.05, 0.055, 0.04, 0.03)]), 0x2B2320)
            pen.line(RetroDraw.slab(0.5, -0.06, 0.16, 0.13, 0.07), 0x5A2413, 0.055)
            pen.fill(RetroDraw.slab(0.5, -0.19, 0.1, 0.036, 0.03), 0x8A4A24)
            pen.fill(inside, look.soft)
            // La doublure.
            for i in 0..<30 { pen.fill(RetroDraw.oval(0.07 + 0.86 * RetroPlan.spread(i, 0.7549), h * (0.08 + 0.84 * RetroPlan.spread(i, 0.5698)), 0.008, 0.008), 0xDDBE86) }
        }
    }

    private static func handle<Brush: RetroBrush>(_ pen: RetroPen<Brush>, _ hex: UInt32) {
        let arch: Path = RetroDraw.arc(0.5, 0.06, 0.45, Double.pi, 2 * Double.pi)
        pen.line(arch, hex, 0.075)
        for i in 0..<13 {
            let a: Double = Double.pi + (Double(i) + 0.5) * Double.pi / 13
            pen.line(RetroDraw.trait(at(0.5 + cos(a) * 0.42, 0.06 + sin(a) * 0.42), at(0.5 + cos(a + 0.09) * 0.48, 0.06 + sin(a + 0.09) * 0.48)), 0xD9A566, 0.02)
        }
    }

    private static func fire<Brush: RetroBrush>(_ pen: RetroPen<Brush>, _ h: Double, _ time: Double) {
        for i in 0..<7 {
            let x: Double = 0.2 + Double(i) * 0.1
            let tall: Double = 0.2 + 0.07 * sin(time * 7 + Double(i) * 1.9)
            for (size, hex) in [(1.0, 0xF0531C), (0.58, 0xFFC62E)] as [(Double, UInt32)] {
                pen.fill(RetroDraw.soft([at(x, h + 0.2 - tall * 1.5 * size), at(x + 0.07 * size, h + 0.1), at(x + 0.05 * size, h + 0.23), at(x - 0.05 * size, h + 0.23), at(x - 0.07 * size, h + 0.1)]), hex)
            }
        }
        pen.line(RetroDraw.many([RetroDraw.trait(at(0.2, h + 0.21), at(0.8, h + 0.17)), RetroDraw.trait(at(0.2, h + 0.17), at(0.8, h + 0.21))]), 0x7A4A26, 0.04)
        pen.line(RetroDraw.many([RetroDraw.trait(at(0.2, h * 0.8), at(0.12, h + 0.2)), RetroDraw.trait(at(0.8, h * 0.8), at(0.88, h + 0.2))]), 0x2B2438, 0.055)
    }

    private static func fir<Brush: RetroBrush>(_ pen: RetroPen<Brush>, _ h: Double) {
        pen.fill(RetroDraw.slab(0.5, h + 0.04, 0.06, 0.08, 0.01), 0x6B3F1C)
        pen.fill(RetroDraw.shape([at(0.34, h + 0.05), at(0.66, h + 0.05), at(0.62, h + 0.17), at(0.38, h + 0.17)]), 0xE3B04B)
        // Quatre étages de branches, du bas vers la pointe.
        for i in stride(from: 3, through: 0, by: -1) {
            let bottom: Double = h * (0.4 + 0.2 * Double(i))
            let top: Double = max(-0.02, bottom - h * 0.46)
            let half: Double = 0.5 * (bottom / h) * 1.02
            var tier: Path = Path()
            tier.move(to: at(0.5, top))
            tier.addQuadCurve(to: at(0.5 + half, bottom), control: at(0.5 + half * 0.42, bottom - h * 0.12))
            let waves: Int = 3 + i
            for k in 0..<waves {
                let x: Double = 0.5 + half - 2 * half * (Double(k) + 1) / Double(waves)
                tier.addQuadCurve(to: at(x, bottom), control: at(x + half / Double(waves), bottom + 0.05))
            }
            tier.addQuadCurve(to: at(0.5, top), control: at(0.5 - half * 0.42, bottom - h * 0.12))
            tier.closeSubpath()
            pen.fill(tier, [0x1E8A58, 0x19794C, 0x156A42, 0x115A38][i])
        }
    }

    // MARK: Devant les pièces

    static func front<Brush: RetroBrush>(_ theme: RetroTheme, _ pen: RetroPen<Brush>, time: Double, closing: Double) {
        let v: RetroVessel = theme.vessel
        let h: Double = v.height
        let inside: Path = outline(theme)
        switch theme {
        case .bocal:
            pen.line(inside, 0xDCE8FF, 0.027)
            pen.fill(RetroDraw.slab(0.11, h * 0.45, 0.0175, h * 0.11, 0.0175), 0xFFFFFF, 0.5)
        case .janvier:
            pen.line(inside, 0xE4F4FF, 0.028)
            pen.line(RetroDraw.arc(0.5, 0.5, 0.43, 3.5, 4.35), 0xFFFFFF, 0.026, 0.8)
            // La neige qu'on vient de secouer.
            for i in 0..<16 {
                let a: Double = Double(i) * 2.4 + time * 0.25
                let r: Double = 0.42 * RetroPlan.spread(i, 0.7549, 0.2).squareRoot()
                pen.fill(RetroDraw.oval(0.5 + cos(a) * r, 0.5 + sin(a) * r, 0.009, 0.009), 0xFFFFFF, 0.9)
            }
            pen.fill(RetroDraw.shape([at(0.17, 0.95), at(0.83, 0.95), at(0.92, 1.34), at(0.08, 1.34)]), 0x9C2A38)
            pen.fill(RetroDraw.slab(0.5, 0.965, 0.37, 0.03, 0.03), 0xE2B65A)
            pen.fill(RetroDraw.slab(0.5, 1.32, 0.45, 0.028, 0.028), 0xE2B65A)
        case .fevrier:
            pen.line(inside, 0xD9A441, 0.055)
            pen.line(inside, 0xF7DA8E, 0.012)
        case .mars:
            pen.line(inside, 0xC75B32, 0.055)
            pen.fill(RetroDraw.slab(0.5, 0.0, 0.56, 0.075, 0.03), 0xDB6E40)
            pen.fill(RetroDraw.slab(0.5, 0.055, 0.56, 0.02, 0.01), 0xB04E28)
            pen.fill(RetroDraw.slab(0.5, h + 0.045, 0.44, 0.035, 0.03), 0xB04E28)
        case .avril:
            pen.line(inside, 0xF4FDFF, 0.026)
            pen.fill(RetroDraw.slab(0.5, h + 0.03, 0.52, 0.026, 0.02), 0x24444F)
            pen.line(RetroDraw.many([RetroDraw.trait(at(0.08, 0.2), at(0.08, 0.5)), RetroDraw.trait(at(0.13, 0.2), at(0.13, 0.32))]), 0xFFFFFF, 0.018, 0.75)
            for i in 0..<7 {
                let up: Double = RetroPlan.spread(i, 0.37, time * 0.14)
                pen.line(RetroDraw.oval(0.12 + 0.76 * RetroPlan.spread(i, 0.618), h - 0.06 - up * (h - 0.18), 0.013 + 0.008 * Double(i % 3), 0.013 + 0.008 * Double(i % 3)), 0xFFFFFF, 0.007, 0.85)
            }
        case .mai:
            wicker(pen, h, v.taper)
        case .juin:
            pen.line(inside, 0xE8486A, 0.022)
            pen.line(RetroDraw.many([RetroDraw.trait(at(0.3, h - 0.03), at(0.4, h + 0.15)), RetroDraw.trait(at(0.7, h - 0.03), at(0.6, h + 0.15))]), 0x6B3F1C, 0.012)
            pen.fill(RetroDraw.shape([at(0.38, h + 0.13), at(0.62, h + 0.13), at(0.595, h + 0.29), at(0.405, h + 0.29)]), 0xC98A45)
            pen.fill(RetroDraw.slab(0.5, h + 0.135, 0.135, 0.018, 0.018), 0x8A5426)
            pen.line(RetroDraw.arc(0.5, 0.52, 0.42, 3.4, 4.1), 0xFFFFFF, 0.028, 0.8)
        case .juillet:
            pen.line(inside, 0xF7A6BC, 0.032)
            pen.line(RetroDraw.trait(at(0.1, 0.12), at(0.18, h * 0.52)), 0xFFFFFF, 0.028, 0.8)
        case .aout:
            pen.line(inside, 0xE5364B, 0.05)
            pen.fill(RetroDraw.slab(0.5, 0.0, 0.54, 0.045, 0.04), 0xFF5B66)
            pen.fill(RetroDraw.many([RetroDraw.oval(0.03, 0.03, 0.035, 0.035), RetroDraw.oval(0.97, 0.03, 0.035, 0.035)]), 0xFFFFFF)
        case .septembre:
            pen.line(inside, 0xB4532A, 0.055)
            pen.line(inside, 0xFFD9A8, 0.008, 0.9)
        case .octobre:
            pen.line(inside, 0x2B2438, 0.06)
            pen.fill(RetroDraw.slab(0.5, 0.0, 0.56, 0.05, 0.05), 0x3D334F)
            pen.line(RetroDraw.many([RetroDraw.arc(-0.02, 0.2, 0.09, 1.4, 4.7), RetroDraw.arc(1.02, 0.2, 0.09, -1.6, 1.7)]), 0x3D334F, 0.035)
        case .novembre:
            pen.line(inside, 0x2F6B55, 0.045)
            pen.fill(RetroDraw.slab(0.5, 0.0, 0.53, 0.028, 0.028), 0x24503F)
            pen.fill(RetroDraw.oval(0.24, h + 0.13, 0.17, 0.17), 0x2B2723)
            pen.fill(RetroDraw.oval(0.24, h + 0.13, 0.105, 0.105), 0xE8A33A)
            pen.fill(RetroDraw.oval(0.24, h + 0.13, 0.03, 0.03), 0x2B2723)
        case .decembre:
            break
        case .valise:
            pen.line(inside, 0xA5491F, 0.075)
            pen.line(inside, 0xFFD9A8, 0.008, 0.9)
            for (x, y) in [(0.0, 0.0), (1.0, 0.0), (0.0, h), (1.0, h)] {
                pen.fill(RetroDraw.slab(x + (x < 0.5 ? 0.025 : -0.025), y + (y < 0.1 ? 0.025 : -0.025), 0.068, 0.068, 0.045), 0x5A2413)
                pen.fill(RetroDraw.oval(x + (x < 0.5 ? 0.02 : -0.02), y + (y < 0.1 ? 0.02 : -0.02), 0.014, 0.014), 0xF0C14B)
            }
        }
        if closing > 0 { finish(theme, pen, h, closing) }
    }

    private static func wicker<Brush: RetroBrush>(_ pen: RetroPen<Brush>, _ h: Double, _ taper: Double) {
        pen.line(outline(.mai), 0xA9692F, 0.06)
        // Le tressage, en bas du panier.
        for row in 0..<3 {
            let y: Double = h - 0.03 - Double(row) * 0.052
            let half: Double = 0.5 - taper * (y / h) + 0.02
            let count: Int = 12
            for i in 0..<count {
                let x: Double = 0.5 - half + 2 * half * (Double(i) + 0.5) / Double(count)
                pen.fill(RetroDraw.slab(x, y, half / Double(count) * 0.92, 0.022, 0.02), (i + row) % 2 == 0 ? 0xD9A566 : 0xB87835)
            }
        }
        for i in 0..<14 { pen.fill(RetroDraw.slab(-0.02 + 1.04 * (Double(i) + 0.5) / 14, 0.0, 0.035, 0.034, 0.03), i % 2 == 0 ? 0xD9A566 : 0xB87835) }
    }

    /// Le geste final, une fois tout dedans.
    private static func finish<Brush: RetroBrush>(_ theme: RetroTheme, _ whole: RetroPen<Brush>, _ h: Double, _ t: Double) {
        let q: Double = 1 - pow(1 - min(1, t), 3)
        let place: CGAffineTransform = whole.place
        /// Il tombe d'en haut.
        let origin: CGPoint = at(0, -(1 - q) * 0.8).applying(place)
        let pen: RetroPen<Brush> = RetroPen(whole.brush, x: Double(origin.x), y: Double(origin.y), unit: whole.unit, alpha: whole.alpha * min(1, t * 3))
        switch theme {
        case .bocal:
            pen.fill(RetroDraw.slab(0.5, -0.0805, 0.47, 0.0945, 0.044), 0xFFC259)
            pen.fill(RetroDraw.many((0..<15).map { RetroDraw.slab(0.09 + 0.82 * Double($0) / 14, -0.082, 0.0062, 0.054, 0.0062) }), 0xE09A2A)
        case .janvier, .juin:
            break
        case .fevrier:
            pen.fill(RetroDraw.slab(0.5, h / 2, 0.055, h / 2 + 0.03, 0.005), 0xC41641)
            for side in [-1.0, 1.0] {
                pen.fill(RetroDraw.soft([at(0.5, 0), at(0.5 + side * 0.14, -0.15), at(0.5 + side * 0.34, -0.14), at(0.5 + side * 0.3, 0.05), at(0.5 + side * 0.12, 0.05)]), 0xE02455)
                pen.fill(RetroDraw.shape([at(0.5, 0), at(0.5 + side * 0.24, 0.16), at(0.5 + side * 0.16, 0.18), at(0.5 + side * 0.13, 0.23)]), 0xC41641)
            }
            pen.fill(RetroDraw.slab(0.5, 0, 0.055, 0.05, 0.03), 0xA80F38)
        case .mars:
            // Une fleur pousse : elle vient du pot, pas du ciel.
            let up: Double = q * 0.34
            whole.line(RetroDraw.trait(at(0.5, -0.06), at(0.5, -0.06 - up)), 0x2E9A4B, 0.035)
            whole.fill(RetroDraw.many([RetroDraw.soft([at(0.5, -0.07), at(0.62, -0.2 * q), at(0.76, -0.2 * q), at(0.66, -0.08)]), RetroDraw.soft([at(0.5, -0.07), at(0.38, -0.2 * q), at(0.24, -0.2 * q), at(0.34, -0.08)])]), 0x2E9A4B)
            let petals: [Path] = (0..<10).map { (i: Int) -> Path in
                let a: Double = Double(i) * Double.pi / 5
                return RetroDraw.oval(0.5 + cos(a) * 0.105 * q, -0.06 - up + sin(a) * 0.105 * q, 0.055 * q + 0.001, 0.055 * q + 0.001)
            }
            whole.fill(RetroDraw.many(petals), 0xFF5C8A)
            whole.fill(RetroDraw.oval(0.5, -0.06 - up, 0.075 * q + 0.001, 0.075 * q + 0.001), 0xFFD84A)
        case .avril:
            pen.fill(RetroDraw.slab(0.5, -0.045, 0.53, 0.05, 0.03), 0x24444F)
            pen.fill(RetroDraw.slab(0.5, -0.008, 0.4, 0.012, 0.012), 0xFFF2B0)
        case .mai:
            var cloth: [Path] = []
            for i in 0..<9 { for row in 0..<2 where (i + row) % 2 == 0 { cloth.append(RetroDraw.slab(0.1 + 0.1 * Double(i), -0.02 + 0.075 * Double(row), 0.05, 0.0375, 0.004)) } }
            pen.fill(RetroDraw.shape([at(0.05, -0.0575), at(0.95, -0.0575), at(0.95, 0.0925), at(0.8, 0.0925), at(0.72, 0.17), at(0.62, 0.0925), at(0.05, 0.0925)]), 0xFFFFFF)
            pen.fill(RetroDraw.many(cloth), 0xE24A55)
        case .juillet:
            pen.fill(RetroDraw.shape([at(0.66, -0.02), at(0.9, -0.33), at(0.98, -0.27), at(0.78, 0.0)]), 0xE0A65A)
            pen.line(RetroDraw.trait(at(0.76, -0.06), at(0.92, -0.27)), 0xB97A32, 0.012)
            pen.fill(RetroDraw.many([RetroDraw.oval(0.3, -0.03, 0.2, 0.1), RetroDraw.oval(0.7, -0.03, 0.2, 0.1), RetroDraw.oval(0.5, -0.08, 0.24, 0.13)]), 0xFFFFFF)
            pen.line(RetroDraw.many([RetroDraw.curve(at(0.2, -0.02), at(0.32, -0.09), at(0.44, -0.03)), RetroDraw.curve(at(0.48, -0.06), at(0.6, -0.13), at(0.76, -0.03))]), 0xF3DCC2, 0.016)
            pen.line(RetroDraw.curve(at(0.5, -0.24), at(0.52, -0.33), at(0.6, -0.35)), 0x3E7A2C, 0.014)
            pen.fill(RetroDraw.oval(0.5, -0.225, 0.062, 0.062), 0xD8152F)
            pen.fill(RetroDraw.oval(0.478, -0.245, 0.014, 0.014), 0xFFFFFF, 0.8)
        case .aout:
            pen.line(RetroDraw.trait(at(0.72, 0.02), at(0.72, -0.36)), 0x8C5A1C, 0.02)
            pen.fill(RetroDraw.shape([at(0.72, -0.37), at(0.96, -0.29), at(0.72, -0.2)]), 0xFFD23F)
            pen.fill(RetroDraw.soft([at(0.02, 0.0), at(0.2, -0.13), at(0.5, -0.17), at(0.8, -0.13), at(0.98, 0.0)]), 0xF0C878)
        case .septembre:
            for x in [0.25, 0.75] {
                pen.fill(RetroDraw.slab(x, 0.13, 0.05, 0.17, 0.02), 0x8F3F1E)
                pen.fill(RetroDraw.slab(x, 0.24, 0.065, 0.045, 0.015), 0xF0C14B)
                pen.fill(RetroDraw.slab(x, 0.24, 0.035, 0.02, 0.006), 0x8F3F1E)
            }
        case .octobre:
            for (i, x) in [0.1, 0.24, 0.36, 0.52, 0.66, 0.8, 0.91].enumerated() {
                let r: Double = [0.06, 0.09, 0.05, 0.1, 0.06, 0.085, 0.05][i] * q
                whole.fill(RetroDraw.oval(x, -0.05 - r * 0.4, r + 0.001, r + 0.001), i % 2 == 0 ? 0x9BD838 : 0x7CB82A)
                whole.fill(RetroDraw.oval(x - r * 0.35, -0.05 - r * 0.8, r * 0.18 + 0.001, r * 0.18 + 0.001), 0xEFFFC2)
            }
        case .novembre:
            // Un hérisson s'installe sur le tas.
            pen.fill(RetroDraw.soft(RetroDraw.star(13, 0.16, 0.12, x: 0.54, y: -0.05).map { at(Double($0.x), min(0.02, Double($0.y))) }), 0x5B3A22)
            pen.fill(RetroDraw.soft([at(0.4, -0.12), at(0.28, -0.04), at(0.25, 0.0), at(0.32, 0.03), at(0.46, 0.03), at(0.48, -0.08)]), 0xE8C79A)
            pen.fill(RetroDraw.many([RetroDraw.oval(0.275, -0.012, 0.016, 0.016), RetroDraw.oval(0.36, -0.052, 0.012, 0.012)]), 0x21150C)
        case .decembre:
            pen.fill(RetroDraw.rounded(RetroDraw.star(5, 0.13, 0.058, x: 0.5, y: -0.05), cut: 0.02), 0xFFD23F)
            pen.fill(RetroDraw.oval(0.47, -0.08, 0.014, 0.014), 0xFFF6CC)
        case .valise:
            for x in [0.17, 0.83] {
                pen.fill(RetroDraw.slab(x, h / 2, 0.042, h / 2 + 0.045, 0.012), 0x5A2413)
                pen.line(RetroDraw.trait(at(x, 0.02), at(x, h - 0.02)), 0x8A4A24, 0.008)
                pen.fill(RetroDraw.slab(x, h * 0.2, 0.062, 0.046, 0.014), 0xF0C14B)
                pen.fill(RetroDraw.slab(x, h * 0.2, 0.036, 0.022, 0.006), 0x5A2413)
            }
            // Un autocollant de voyage.
            pen.fill(RetroDraw.oval(0.69, 0.15, 0.1, 0.1), 0xFFF9EC)
            pen.fill(RetroDraw.oval(0.69, 0.15, 0.084, 0.084), 0x2E8C87)
            pen.fill(RetroDraw.oval(0.69, 0.135, 0.034, 0.034), 0xFFD23F)
            pen.fill(RetroDraw.soft([at(0.615, 0.18), at(0.66, 0.16), at(0.71, 0.18), at(0.765, 0.165), at(0.74, 0.21), at(0.69, 0.228), at(0.64, 0.21)]), 0xFFF4DC)
        }
    }

    // MARK: L'étiquette

    /// Où elle se colle, sa largeur, son papier et son encre.
    struct Tag {
        let x: Double
        let y: Double
        let width: Double
        let angle: Double
        let paper: UInt32
        let ink: UInt32
    }

    static func tag(_ theme: RetroTheme) -> Tag {
        let h: Double = theme.vessel.height
        switch theme {
        case .bocal: return Tag(x: 0.5, y: h * 0.63, width: 0.72, angle: -0.04, paper: RetroLook.jar.ink, ink: RetroLook.jar.background)
        case .janvier: return Tag(x: 0.5, y: 1.14, width: 0.6, angle: 0, paper: 0xF6DE9E, ink: 0x4A0F18)
        case .fevrier: return Tag(x: 0.5, y: h * 0.62, width: 0.7, angle: 0.05, paper: 0xFFF6EC, ink: 0x8A0F33)
        case .mars: return Tag(x: 0.5, y: h * 0.62, width: 0.66, angle: 0.03, paper: 0xFFFBE8, ink: 0x1E5A30)
        case .avril: return Tag(x: 0.5, y: h * 0.68, width: 0.62, angle: 0, paper: 0xFFFFFF, ink: 0x0B4E68)
        case .mai: return Tag(x: 0.5, y: h * 0.56, width: 0.62, angle: -0.06, paper: 0xFFF6E4, ink: 0x5A2413)
        case .juin: return Tag(x: 0.5, y: h * 0.64, width: 0.74, angle: 0, paper: 0xE8486A, ink: 0xFFFFFF)
        case .juillet: return Tag(x: 0.5, y: h * 0.5, width: 0.62, angle: -0.08, paper: 0xD8154F, ink: 0xFFFFFF)
        case .aout: return Tag(x: 0.5, y: h * 0.56, width: 0.64, angle: 0, paper: 0xFFF3D0, ink: 0xA3162B)
        case .septembre: return Tag(x: 0.5, y: h * 0.64, width: 0.68, angle: -0.02, paper: 0xFFFFFF, ink: 0x1A2C86)
        case .octobre: return Tag(x: 0.5, y: h * 0.54, width: 0.64, angle: 0.04, paper: 0xF1DDA8, ink: 0x3A1212)
        case .novembre: return Tag(x: 0.5, y: h * 0.52, width: 0.56, angle: -0.03, paper: 0xE2B77C, ink: 0x35200E)
        case .decembre: return Tag(x: 0.5, y: h * 0.77, width: 0.6, angle: -0.05, paper: 0xFFF3DA, ink: 0x8F1622)
        case .valise: return Tag(x: 0.5, y: h * 0.62, width: 0.56, angle: -0.045, paper: 0xFFF9EC, ink: 0x8E2A10)
        }
    }

    static let tagRatio: Double = 0.52

    /// Le papier, pour une largeur de 1 autour de son centre.
    static func paper<Brush: RetroBrush>(_ theme: RetroTheme, _ pen: RetroPen<Brush>, _ tag: Tag) {
        let half: Double = tagRatio / 2
        let plain: Path = RetroDraw.slab(0, 0, 0.5, half, 0.05)
        switch theme {
        case .bocal:
            pen.fill(plain, tag.paper)
        case .janvier:
            pen.fill(RetroDraw.slab(0, 0, 0.5, half, 0.03), tag.paper)
            pen.fill(RetroDraw.many([(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { RetroDraw.oval($0.0 * 0.455, $0.1 * (half - 0.045), 0.016, 0.016) }), 0xA87B22)
        case .fevrier:
            // De la dentelle tout autour.
            var lace: [Path] = [RetroDraw.slab(0, 0, 0.5, half, 0.02)]
            for i in 0..<12 { for y in [-half, half] { lace.append(RetroDraw.oval(-0.458 + Double(i) * 0.0833, y, 0.042, 0.042)) } }
            for i in 0..<6 { for x in [-0.5, 0.5] { lace.append(RetroDraw.oval(x, -half + 0.043 + Double(i) * 0.0867, 0.042, 0.042)) } }
            pen.fill(RetroDraw.many(lace), tag.paper)
        case .mars:
            pen.fill(RetroDraw.shape([at(-0.05, half - 0.02), at(0.05, half - 0.02), at(0.035, half + 0.16), at(0, half + 0.21), at(-0.035, half + 0.16)]), 0xD9BF8C)
            pen.fill(plain, tag.paper)
            pen.line(RetroDraw.slab(0, 0, 0.47, half - 0.03, 0.03), 0x6DBB5A, 0.012)
        case .avril:
            var wave: Path = Path()
            wave.move(to: at(-0.5, half))
            for i in 0...30 { wave.addLine(to: at(-0.5 + Double(i) / 30, -half + 0.015 + sin(Double(i) * 0.84) * 0.02)) }
            wave.addLine(to: at(0.5, half))
            wave.closeSubpath()
            pen.fill(wave, tag.paper)
        case .mai, .decembre:
            // Une étiquette à ficelle.
            pen.line(RetroDraw.curve(at(-0.44, 0), at(-0.66, -0.2), at(-0.52, -0.42)), theme == .mai ? 0x8A5426 : 0xE3B04B, 0.014)
            pen.fill(RetroDraw.rounded([at(-0.54, 0), at(-0.4, -half), at(0.5, -half), at(0.5, half), at(-0.4, half)], cut: 0.04), tag.paper)
            pen.fill(RetroDraw.oval(-0.455, 0, 0.022, 0.022), theme == .mai ? 0x8A5426 : 0xC93342)
        case .juin:
            for side in [-1.0, 1.0] { pen.fill(RetroDraw.shape([at(side * 0.4, -half + 0.09), at(side * 0.64, -half + 0.09), at(side * 0.57, 0.045), at(side * 0.64, half + 0.05), at(side * 0.4, half + 0.05)]), 0xB52C4C) }
            pen.fill(RetroDraw.slab(0, 0, 0.5, half, 0.012), tag.paper)
        case .juillet:
            pen.fill(RetroDraw.soft(RetroDraw.star(16, 0.58, 0.5).map { at(Double($0.x), Double($0.y) * 0.64) }), tag.paper)
        case .aout:
            pen.fill(RetroDraw.oval(0, 0, 0.55, half * 1.16), tag.paper)
            pen.line(RetroDraw.oval(0, 0, 0.51, half * 1.04), 0xE5364B, 0.014)
        case .septembre:
            pen.fill(RetroDraw.slab(0, 0, 0.5, half, 0.03), tag.paper)
            pen.line(RetroDraw.slab(0, 0, 0.47, half - 0.03, 0.015), 0xE8463A, 0.014)
        case .octobre:
            pen.fill(RetroDraw.shape(torn(half)), tag.paper)
        case .novembre:
            pen.fill(RetroDraw.slab(0, 0, 0.5, half, 0.02), tag.paper)
            pen.line(RetroDraw.many([RetroDraw.curve(at(-0.48, -half * 0.62), at(0, -half * 0.8), at(0.48, -half * 0.66)), RetroDraw.curve(at(-0.48, half * 0.76), at(0.1, half * 0.6), at(0.48, half * 0.78))]), 0xB98A50, 0.01)
            pen.fill(RetroDraw.many([RetroDraw.oval(-0.46, 0, 0.014, 0.014), RetroDraw.oval(0.46, 0, 0.014, 0.014)]), 0x6B4A28)
        case .valise:
            pen.fill(RetroDraw.shape(ticket(half)), tag.paper)
            pen.fill(RetroDraw.many([RetroDraw.slab(0, -half + 0.03, 0.44, 0.012, 0.006), RetroDraw.slab(0, half - 0.03, 0.44, 0.012, 0.006)]), 0xE4572E)
        }
    }

    /// Un billet, avec ses deux encoches.
    private static func ticket(_ half: Double) -> [CGPoint] {
        var points: [CGPoint] = [at(-0.5, -half), at(0.5, -half)]
        for i in 0...8 { points.append(at(0.5 - sin(Double(i) * Double.pi / 8) * 0.045, -0.045 + 0.09 * Double(i) / 8)) }
        points += [at(0.5, half), at(-0.5, half)]
        for i in 0...8 { points.append(at(-0.5 + sin(Double(i) * Double.pi / 8) * 0.045, 0.045 - 0.09 * Double(i) / 8)) }
        return points
    }

    /// Un vieux papier déchiré.
    private static func torn(_ half: Double) -> [CGPoint] {
        var points: [CGPoint] = []
        for i in 0...16 { points.append(at(-0.5 + Double(i) / 16, -half + 0.03 * RetroPlan.spread(i, 0.618))) }
        for i in 1...8 { points.append(at(0.5 - 0.03 * RetroPlan.spread(i, 0.37), -half + 2 * half * Double(i) / 8)) }
        for i in 1...16 { points.append(at(0.5 - Double(i) / 16, half - 0.03 * RetroPlan.spread(i, 0.71))) }
        for i in 1...7 { points.append(at(-0.5 + 0.03 * RetroPlan.spread(i, 0.45), half - 2 * half * Double(i) / 8)) }
        return points
    }
}
