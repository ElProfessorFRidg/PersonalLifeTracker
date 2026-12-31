import SwiftUI

// Le fond de chaque mois, derrière les pièces. Sous un texte, seulement des teintes proches du papier : tout reste lisible.

enum RetroScenery {
    /// La teinte du décor : le papier tiré un peu vers l'encre, donc toujours lisible.
    static func tint(_ look: RetroLook, _ amount: Double) -> UInt32 { return RetroPaint.mix(look.background, look.ink, min(0.16, amount)) }

    private static func isDark(_ look: RetroLook) -> Bool { return RetroLook.contrast(look.background, 0xFFFFFF) > RetroLook.contrast(look.background, 0) }

    /// Un nuage, de la neige : plus clair que le papier, sans jamais se rapprocher d'une encre blanche.
    private static func light(_ look: RetroLook, _ amount: Double) -> UInt32 {
        return isDark(look) ? tint(look, amount * 0.25) : RetroPaint.mix(look.background, 0xFFFFFF, amount)
    }

    private static func wrap(_ x: Double) -> Double { return x - x.rounded(.down) }

    static func draw<Brush: RetroBrush>(_ theme: RetroTheme, _ look: RetroLook, width w: Double, height h: Double, time: Double, _ brush: Brush) {
        // À l'échelle d'une petite carte comme d'un écran.
        let k: Double = max(0.55, min(1, h / 500))
        switch theme {
        case .bocal: break
        case .janvier: snow(look, w, h, k, time, brush)
        case .fevrier: hearts(look, w, h, k, brush)
        case .mars: spring(look, w, h, k, time, brush)
        case .avril: sea(look, w, h, k, time, brush)
        case .mai: gingham(look, w, h, k, brush)
        case .juin: clouds(look, w, h, k, time, brush)
        case .juillet: drips(look, w, h, k, brush)
        case .aout: beach(look, w, h, k, time, brush)
        case .septembre: paper(look, w, h, brush)
        case .octobre: haunted(look, w, h, k, time, brush)
        case .novembre: storm(look, w, h, k, time, brush)
        case .decembre: party(look, w, h, k, time, brush)
        case .valise: journey(look, w, h, k, time, brush)
        }
    }

    private static func snow<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        for (rise, amount, phase) in [(0.24, 0.35, 0.0), (0.15, 0.6, 2.2)] {
            var hill: Path = Path()
            hill.move(to: RetroDraw.at(0, h))
            for i in 0...20 {
                let x: Double = Double(i) / 20
                hill.addLine(to: RetroDraw.at(x * w, h - h * rise * (0.62 + 0.38 * sin(x * 4.2 + phase))))
            }
            hill.addLine(to: RetroDraw.at(w, h))
            hill.closeSubpath()
            brush.fill(hill, light(look, amount), 1)
        }
        let flakes: [Path] = (0..<34).map { (i: Int) -> Path in
            let drop: Double = wrap(RetroPlan.spread(i, 0.37) + time * (0.022 + 0.02 * RetroPlan.spread(i, 0.71)))
            return RetroDraw.oval(RetroPlan.spread(i, 0.618, 0.2) * w + sin(time * 0.7 + Double(i)) * 9, drop * h, (2 + 3 * RetroPlan.spread(i, 0.53)) * k, (2 + 3 * RetroPlan.spread(i, 0.53)) * k)
        }
        brush.fill(RetroDraw.many(flakes), light(look, 0.75), 1)
    }

    static func heart(_ x: Double, _ y: Double, _ s: Double) -> Path {
        var path: Path = Path()
        path.move(to: RetroDraw.at(x, y + s))
        for side in [-1.0, 1.0] {
            path.addQuadCurve(to: RetroDraw.at(x + side * s, y - s * 0.3), control: RetroDraw.at(x + side * s * 0.95, y + s * 0.35))
            path.addQuadCurve(to: RetroDraw.at(x, y - s * 0.45), control: RetroDraw.at(x + side * s * 0.8, y - s * 1.35))
            path.addLine(to: RetroDraw.at(x, y + s))
        }
        path.closeSubpath()
        return path
    }

    private static func hearts<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ brush: Brush) {
        let step: Double = 58 * k
        var all: [Path] = []
        for row in 0...Int(h / step) + 1 {
            for column in 0...Int(w / step) + 1 {
                all.append(heart((Double(column) + (row % 2 == 0 ? 0 : 0.5)) * step, Double(row) * step, (row + column) % 3 == 0 ? 11 * k : 7 * k))
            }
        }
        brush.fill(RetroDraw.many(all), tint(look, 0.07), 1)
    }

    private static func spring<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        // Un soleil qui tourne tout doucement, dans le coin.
        let far: Double = (w * w + h * h).squareRoot()
        var rays: [Path] = []
        for i in 0..<18 {
            let a: Double = Double(i) * Double.pi / 9 + time * 0.03
            rays.append(RetroDraw.shape([RetroDraw.at(w * 0.86, 0), RetroDraw.at(w * 0.86 + cos(a) * far, sin(a) * far), RetroDraw.at(w * 0.86 + cos(a + 0.17) * far, sin(a + 0.17) * far)]))
        }
        brush.fill(RetroDraw.many(rays), light(look, 0.3), 1)
        var grass: [Path] = []
        for i in 0..<Int(w / (13 * k)) {
            let x: Double = Double(i) * 13 * k + 6 * k
            let tall: Double = (26 + 34 * RetroPlan.spread(i, 0.618)) * k
            let lean: Double = sin(time * 1.1 + Double(i) * 0.6) * 5 * k + (RetroPlan.spread(i, 0.37) - 0.5) * 14 * k
            grass.append(RetroDraw.shape([RetroDraw.at(x - 6 * k, h), RetroDraw.at(x + lean, h - tall), RetroDraw.at(x + 6 * k, h)]))
        }
        brush.fill(RetroDraw.many(grass), isDark(look) ? tint(look, 0.12) : RetroPaint.mix(look.background, 0x4DB35A, 0.5), 1)
    }

    private static func sea<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        let shafts: [Path] = [(0.02, 0.16), (0.3, 0.12), (0.58, 0.2)].enumerated().map { (i: Int, shaft: (Double, Double)) -> Path in
            let sway: Double = sin(time * 0.3 + Double(i)) * 14
            let x: Double = shaft.0 * w + sway
            return RetroDraw.shape([RetroDraw.at(x, 0), RetroDraw.at(x + shaft.1 * w, 0), RetroDraw.at(x + shaft.1 * w * 1.9 + w * 0.16, h), RetroDraw.at(x + w * 0.16, h)])
        }
        brush.fill(RetroDraw.many(shafts), light(look, 0.22), 1)
        for i in 0..<7 {
            let x: Double = [0.05, 0.12, 0.2, 0.72, 0.82, 0.9, 0.97][i] * w
            let tall: Double = (70 + 80 * RetroPlan.spread(i, 0.618, 0.4)) * k
            var weed: Path = Path()
            weed.move(to: RetroDraw.at(x, h))
            for s in 1...8 {
                let t: Double = Double(s) / 8
                weed.addLine(to: RetroDraw.at(x + sin(t * 5 + time * 1.2 + Double(i)) * 11 * k * t, h - tall * t))
            }
            brush.stroke(weed, isDark(look) ? tint(look, 0.14) : RetroPaint.mix(look.background, 0x159A78, 0.45), width: 9 * k, 1)
        }
        for i in 0..<14 {
            let up: Double = wrap(RetroPlan.spread(i, 0.37) + time * (0.03 + 0.03 * RetroPlan.spread(i, 0.71)))
            let r: Double = (4 + 9 * RetroPlan.spread(i, 0.53)) * k
            brush.stroke(RetroDraw.oval(RetroPlan.spread(i, 0.618, 0.1) * w + sin(time + Double(i)) * 6, h - up * h, r, r), light(look, 0.6), width: 2 * k, 1)
        }
    }

    private static func gingham<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ brush: Brush) {
        let step: Double = 52 * k
        let hex: UInt32 = isDark(look) ? look.ink : 0xD9303F
        var down: [Path] = []
        var across: [Path] = []
        for i in 0...Int(w / step) { down.append(RetroDraw.slab(Double(i) * step + step * 0.25, h / 2, step * 0.25, h / 2, 0)) }
        for i in 0...Int(h / step) { across.append(RetroDraw.slab(w / 2, Double(i) * step + step * 0.25, w / 2, step * 0.25, 0)) }
        brush.fill(RetroDraw.many(down), hex, 0.075)
        brush.fill(RetroDraw.many(across), hex, 0.075)
    }

    static func cloud(_ x: Double, _ y: Double, _ s: Double) -> Path {
        return RetroDraw.many([RetroDraw.oval(x - s * 0.62, y, s * 0.46, s * 0.34), RetroDraw.oval(x - s * 0.1, y - s * 0.26, s * 0.52, s * 0.5),
                               RetroDraw.oval(x + s * 0.52, y - s * 0.06, s * 0.5, s * 0.4), RetroDraw.slab(x, y + s * 0.16, s * 0.94, s * 0.18, s * 0.18)])
    }

    private static func clouds<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        for (i, spot) in [(0.1, 0.12, 62.0), (0.72, 0.27, 84.0), (0.3, 0.46, 50.0), (0.9, 0.62, 66.0), (0.18, 0.78, 92.0), (0.68, 0.93, 72.0)].enumerated() {
            let size: Double = spot.2 * k
            let x: Double = wrap((spot.0 * w + size + time * (5 + Double(i % 3) * 3)) / (w + 2 * size)) * (w + 2 * size) - size
            brush.fill(cloud(x, spot.1 * h, size), light(look, 0.5), 1)
        }
    }

    private static func drips<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ brush: Brush) {
        var bits: [Path] = []
        for i in 0..<46 {
            let x: Double = RetroPlan.spread(i, 0.7549) * w
            let y: Double = RetroPlan.spread(i, 0.5698, 0.15) * h
            let a: Double = Double(i) * 2.4
            bits.append(RetroDraw.trait(RetroDraw.at(x, y), RetroDraw.at(x + cos(a) * 9 * k, y + sin(a) * 9 * k)))
        }
        brush.stroke(RetroDraw.many(bits), light(look, 0.45), width: 4.5 * k, 1)
        // Le glaçage qui coule du haut.
        let step: Double = w / 7
        let depth: Double = min(88, h * 0.26)
        var sauce: Path = Path()
        sauce.move(to: RetroDraw.at(0, 0))
        for i in 0..<7 {
            let x: Double = Double(i) * step
            let low: Double = depth * (0.62 + 0.38 * RetroPlan.spread(i, 0.618, 0.3))
            sauce.addLine(to: RetroDraw.at(x, depth * 0.42))
            sauce.addLine(to: RetroDraw.at(x + step * 0.06, low - step * 0.3))
            sauce.addQuadCurve(to: RetroDraw.at(x + step * 0.34, low), control: RetroDraw.at(x + step * 0.06, low))
            sauce.addQuadCurve(to: RetroDraw.at(x + step * 0.62, low - step * 0.3), control: RetroDraw.at(x + step * 0.62, low))
            sauce.addLine(to: RetroDraw.at(x + step * 0.62, depth * 0.52))
            sauce.addQuadCurve(to: RetroDraw.at(x + step, depth * 0.42), control: RetroDraw.at(x + step * 0.8, depth * 0.3))
        }
        sauce.addLine(to: RetroDraw.at(w, 0))
        sauce.closeSubpath()
        brush.fill(sauce, look.soft, 1)
    }

    private static func beach<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        let sun: Double = min(w * 0.3, h * 0.55)
        for (size, amount) in [(1.5, 0.14), (1.2, 0.26), (0.9, 0.42)] {
            brush.fill(RetroDraw.oval(w * 0.86, h * 0.06, sun * size, sun * size), isDark(look) ? tint(look, amount * 0.35) : RetroPaint.mix(look.background, 0xFFF6CF, amount), 1)
        }
        for i in 0..<3 {
            var wave: Path = Path()
            let base: Double = h - (74 - Double(i) * 24) * k
            wave.move(to: RetroDraw.at(0, h))
            for s in 0...24 {
                let x: Double = Double(s) / 24 * w
                wave.addLine(to: RetroDraw.at(x, base + sin(x / (34 * k) + time * (0.9 + Double(i) * 0.25) + Double(i) * 2) * 8 * k))
            }
            wave.addLine(to: RetroDraw.at(w, h))
            wave.closeSubpath()
            brush.fill(wave, isDark(look) ? tint(look, 0.06 + 0.04 * Double(i)) : RetroPaint.mix(look.background, 0x3FBBD8, 0.22 + 0.16 * Double(i)), 1)
        }
    }

    private static func paper<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ brush: Brush) {
        if isDark(look) {
            // Le tableau : la craie mal effacée.
            for i in 0..<5 {
                let y: Double = h * (0.16 + 0.19 * Double(i))
                brush.stroke(RetroDraw.curve(RetroDraw.at(w * 0.05, y), RetroDraw.at(w * 0.5, y - 46 + 20 * Double(i % 3)), RetroDraw.at(w * 0.95, y - 10)), tint(look, 0.05), width: 30, 1)
            }
            return
        }
        var lines: [Path] = []
        for i in 1...max(1, Int(h / 26)) { lines.append(RetroDraw.trait(RetroDraw.at(0, Double(i) * 26), RetroDraw.at(w, Double(i) * 26))) }
        for i in 1...max(1, Int(w / 26)) { lines.append(RetroDraw.trait(RetroDraw.at(Double(i) * 26, 0), RetroDraw.at(Double(i) * 26, h))) }
        brush.stroke(RetroDraw.many(lines), RetroPaint.mix(look.background, 0x5C86E8, 0.28), width: 1, 1)
        brush.stroke(RetroDraw.trait(RetroDraw.at(13, 0), RetroDraw.at(13, h)), 0xF0607A, width: 2, 0.7)
    }

    static func bat(_ x: Double, _ y: Double, _ s: Double, flap: Double) -> Path {
        let up: Double = -s * (0.5 + 0.35 * flap)
        var path: Path = Path()
        path.move(to: RetroDraw.at(x, y - s * 0.16))
        path.addLine(to: RetroDraw.at(x + s * 0.12, y - s * 0.36))
        path.addLine(to: RetroDraw.at(x + s * 0.2, y - s * 0.12))
        path.addQuadCurve(to: RetroDraw.at(x + s, y + up), control: RetroDraw.at(x + s * 0.5, y + up * 0.8))
        path.addQuadCurve(to: RetroDraw.at(x + s * 0.72, y + s * 0.16), control: RetroDraw.at(x + s * 0.72, y - s * 0.16))
        path.addQuadCurve(to: RetroDraw.at(x + s * 0.34, y + s * 0.2), control: RetroDraw.at(x + s * 0.5, y - s * 0.04))
        path.addLine(to: RetroDraw.at(x, y + s * 0.42))
        path.addLine(to: RetroDraw.at(x - s * 0.34, y + s * 0.2))
        path.addQuadCurve(to: RetroDraw.at(x - s * 0.72, y + s * 0.16), control: RetroDraw.at(x - s * 0.5, y - s * 0.04))
        path.addQuadCurve(to: RetroDraw.at(x - s, y + up), control: RetroDraw.at(x - s * 0.72, y - s * 0.16))
        path.addQuadCurve(to: RetroDraw.at(x - s * 0.2, y - s * 0.12), control: RetroDraw.at(x - s * 0.5, y + up * 0.8))
        path.addLine(to: RetroDraw.at(x - s * 0.12, y - s * 0.36))
        path.closeSubpath()
        return path
    }

    private static func haunted<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        // Une toile dans le coin, et des chauves-souris.
        let radius: Double = min(w * 0.62, h * 0.85)
        let angles: [Double] = (0...5).map { Double.pi / 2 + Double($0) * Double.pi / 10 }
        var web: [Path] = angles.map { RetroDraw.trait(RetroDraw.at(w, 0), RetroDraw.at(w + cos($0) * radius, sin($0) * radius)) }
        for ring in 1...5 {
            let r: Double = radius * Double(ring) / 5.4
            for (a, b) in zip(angles, angles.dropFirst()) {
                let middle: Double = (a + b) / 2
                web.append(RetroDraw.curve(RetroDraw.at(w + cos(a) * r, sin(a) * r), RetroDraw.at(w + cos(middle) * r * 0.84, sin(middle) * r * 0.84), RetroDraw.at(w + cos(b) * r, sin(b) * r)))
            }
        }
        brush.stroke(RetroDraw.many(web), tint(look, 0.14), width: 1.6 * k, 1)
        for i in 0..<6 {
            let across: Double = wrap(RetroPlan.spread(i, 0.618) + time * 0.02 * (1 + Double(i % 2)))
            let y: Double = h * [0.2, 0.42, 0.34, 0.6, 0.75, 0.9][i] + sin(time * 1.4 + Double(i) * 2) * 12
            brush.fill(bat(across * (w + 80) - 40, y, (16 + 14 * RetroPlan.spread(i, 0.37)) * k, flap: sin(time * 9 + Double(i))), tint(look, 0.15), 1)
        }
    }

    private static func storm<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        var drops: [Path] = []
        for i in 0..<40 {
            let fall: Double = wrap(RetroPlan.spread(i, 0.37) + time * (0.5 + 0.2 * RetroPlan.spread(i, 0.71)))
            let x: Double = RetroPlan.spread(i, 0.618) * (w + 90) - fall * 60
            drops.append(RetroDraw.trait(RetroDraw.at(x, fall * h), RetroDraw.at(x - 5 * k, fall * h + 20 * k)))
        }
        brush.stroke(RetroDraw.many(drops), tint(look, 0.13), width: 1.8 * k, 1)
        for (x, y, size) in [(0.16, 0.05, 80.0), (0.62, 0.02, 110.0), (0.96, 0.07, 76.0)] { brush.fill(cloud(x * w + sin(time * 0.2 + x * 9) * 10, y * h, size * k), tint(look, 0.09), 1) }
    }

    /// Une route en pointillés qui fait une boucle, et l'avion en papier qui la suit.
    private static func journey<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        for (x, y, r) in [(0.88, 0.13, 46.0), (0.1, 0.52, 34.0), (0.84, 0.8, 40.0)] {
            let center: CGPoint = RetroDraw.at(x * w, y * h)
            var stamp: [Path] = [RetroDraw.oval(Double(center.x), Double(center.y), r * k, r * k), RetroDraw.oval(Double(center.x), Double(center.y), r * 0.7 * k, r * 0.7 * k)]
            for i in -1...1 {
                let level: Double = Double(center.y) + Double(i) * r * 0.32 * k
                stamp.append(RetroDraw.curve(RetroDraw.at(Double(center.x) - r * 2.1 * k, level), RetroDraw.at(Double(center.x) - r * 1.6 * k, level - 12 * k), RetroDraw.at(Double(center.x) - r * 1.1 * k, level)))
            }
            brush.stroke(RetroDraw.many(stamp), tint(look, 0.1), width: 2.6 * k, 1)
        }
        func spot(_ t: Double) -> CGPoint {
            let turn: Double = max(0, min(1, (t - 0.38) / 0.24)) * 2 * Double.pi
            let loop: Double = min(w, h) * 0.11
            return RetroDraw.at((-0.08 + 1.16 * t) * w + sin(turn) * loop, h * (0.74 - 0.5 * t) + (1 - cos(turn)) * -loop + sin(t * 7) * 10 * k)
        }
        let dashes: [Path] = (0..<46).map { (i: Int) -> Path in RetroDraw.trait(spot((Double(i) + 0.2) / 46), spot((Double(i) + 0.65) / 46)) }
        brush.stroke(RetroDraw.many(dashes), tint(look, 0.16), width: 3 * k, 1)
        // Il passe derrière le texte : aussi pâle que le reste du décor.
        let now: Double = wrap(0.34 + time * 0.035)
        let here: CGPoint = spot(now)
        let next: CGPoint = spot(min(1.01, now + 0.012))
        let place: CGAffineTransform = CGAffineTransform(translationX: here.x, y: here.y).rotated(by: atan2(Double(next.y - here.y), Double(next.x - here.x))).scaledBy(x: 17 * k, y: 17 * k)
        brush.fill(RetroDraw.shape([RetroDraw.at(1.3, 0), RetroDraw.at(-1, -0.95), RetroDraw.at(-0.55, 0), RetroDraw.at(-1, 0.95)]).applying(place), RetroPaint.mix(look.background, look.ink, 0.24), 1)
        brush.fill(RetroDraw.shape([RetroDraw.at(1.3, 0), RetroDraw.at(-0.55, 0), RetroDraw.at(-1, 0.95)]).applying(place), RetroPaint.mix(look.background, look.ink, 0.14), 1)
    }

    private static func party<Brush: RetroBrush>(_ look: RetroLook, _ w: Double, _ h: Double, _ k: Double, _ time: Double, _ brush: Brush) {
        var stars: [Path] = []
        for i in 0..<26 {
            stars.append(RetroDraw.shape(RetroDraw.star(4, (5 + 6 * RetroPlan.spread(i, 0.53)) * k, 1.8 * k, x: RetroPlan.spread(i, 0.7549) * w, y: RetroPlan.spread(i, 0.5698, 0.2) * h)))
        }
        brush.fill(RetroDraw.many(stars), tint(look, 0.13), 1)
        // La guirlande, tout en haut.
        let lamps: [UInt32] = [0xFFC93C, 0x5BC8F5, 0xFF8FB1, 0x7ED957]
        let span: Double = w / 2
        let low: Double = min(34, h * 0.2)
        for s in 0..<2 {
            let x: Double = Double(s) * span
            brush.stroke(RetroDraw.curve(RetroDraw.at(x, 2), RetroDraw.at(x + span / 2, low * 2), RetroDraw.at(x + span, 2)), tint(look, 0.16), width: 2, 1)
            for i in 0..<5 {
                let t: Double = (Double(i) + 0.5) / 5
                let y: Double = 2 + (low * 2 - 2) * 2 * t * (1 - t)
                let glow: Double = 0.55 + 0.45 * sin(time * 3 + Double(i + s * 5) * 1.7)
                brush.fill(RetroDraw.oval(x + span * t, y + 8 * k, 5.5 * k, 8 * k), lamps[(i + s) % 4], glow)
            }
        }
    }
}
