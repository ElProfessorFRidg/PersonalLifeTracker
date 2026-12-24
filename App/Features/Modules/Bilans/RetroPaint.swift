import SwiftUI

// Le dessin des rétros. Le même pour l'écran et pour l'image à garder : seul le pinceau change.

/// Ce qu'il faut savoir tracer.
protocol RetroBrush {
    func fill(_ path: Path, _ hex: UInt32, _ alpha: Double)
    func stroke(_ path: Path, _ hex: UInt32, width: Double, _ alpha: Double)
    /// Centré sur le point, sauf `isLeading` : centré en hauteur seulement.
    func write(_ text: String, at point: CGPoint, size: Double, isStrong: Bool, isLeading: Bool, _ hex: UInt32, _ alpha: Double, angle: Double)
}

enum RetroPaint {
    private static let gold: UInt32 = 0xFFB72E
    private static let goldDark: UInt32 = 0x8A5200

    private static func body(_ activity: ActivityType) -> UInt32 {
        switch RetroShape.of(activity) {
        case .square: return 0x12B076
        case .disc: return 0xF25FAE
        case .triangle: return 0x2F8DF0
        }
    }

    private static func dark(_ activity: ActivityType) -> UInt32 {
        switch RetroShape.of(activity) {
        case .square: return 0x07593A
        case .disc: return 0x8A1F5C
        case .triangle: return 0x0E4A8A
        }
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        if t < 0.01 { return a }
        func part(_ shift: UInt32) -> UInt32 {
            let x: Double = Double((a >> shift) & 255)
            let y: Double = Double((b >> shift) & 255)
            return UInt32(max(0, min(255, (x + (y - x) * t).rounded()))) << shift
        }
        return part(16) | part(8) | part(0)
    }

    /// Une page entière. `top` : au-dessus, les pièces passent derrière le texte et s'effacent presque.
    static func draw<Brush: RetroBrush>(_ stage: RetroStage, look: RetroLook, jar: RetroJar, top: Double, with brush: Brush) {
        for prop in stage.props { back(prop, stage, look, brush) }
        for piece in stage.leaving { draw(piece, stage, ink: look.ink, top: top, brush) }
        for piece in stage.pieces { draw(piece, stage, ink: look.ink, top: top, brush) }
        for prop in stage.props { front(prop, stage, look, jar, brush) }
    }

    // MARK: Une pièce

    /// Coins arrondis, pour une demi-taille de 1.
    private static let bodies: [Path] = RetroShape.allCases.map { (shape: RetroShape) -> Path in
        let v: [SIMD2<Double>] = shape.corners
        if v.isEmpty { return Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)) }
        let cut: Double = shape == .triangle ? 0.52 : 0.36
        func point(_ from: SIMD2<Double>, _ to: SIMD2<Double>) -> CGPoint {
            let d: SIMD2<Double> = to - from
            let q: SIMD2<Double> = from + d * (cut / (d * d).sum().squareRoot())
            return CGPoint(x: q.x, y: q.y)
        }
        var path: Path = Path()
        for i in v.indices {
            let before: CGPoint = point(v[i], v[(i + v.count - 1) % v.count])
            if i == 0 { path.move(to: before) } else { path.addLine(to: before) }
            path.addQuadCurve(to: point(v[i], v[(i + 1) % v.count]), control: CGPoint(x: v[i].x, y: v[i].y))
        }
        path.closeSubpath()
        return path
    }

    /// Un rectangle par son centre et ses demi-côtés.
    private static func box(_ x: Double, _ y: Double, _ halfWidth: Double, _ halfHeight: Double) -> CGRect {
        return CGRect(x: x - halfWidth, y: y - halfHeight, width: halfWidth * 2, height: halfHeight * 2)
    }

    private static let eyeGap: Double = 0.34
    private static let eye: Double = 0.17

    private static func eyes(_ draw: (inout Path, Double) -> Void) -> Path {
        var path: Path = Path()
        for side in [-eyeGap, eyeGap] { draw(&path, side) }
        return path
    }

    private static func arcs(y: Double, radius: Double, from: Double, to: Double) -> Path {
        return eyes { (path: inout Path, x: Double) in
            path.move(to: CGPoint(x: x + cos(from) * radius, y: y + sin(from) * radius))
            path.addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: .radians(from), endAngle: .radians(to), clockwise: false)
        }
    }

    private static let closed: Path = arcs(y: -eye * 0.3, radius: eye, from: 0.3, to: Double.pi - 0.3)
    private static let smiling: Path = arcs(y: eye * 0.5, radius: eye * 1.05, from: Double.pi + 0.25, to: 2 * Double.pi - 0.25)
    private static let whites: Path = eyes { (path: inout Path, x: Double) in path.addEllipse(in: box(x, 0, eye * 1.08, eye * 1.32)) }
    /// La paupière à moitié baissée.
    private static let lids: Path = eyes { (path: inout Path, x: Double) in path.addRect(box(x, -eye * 0.75, eye * 1.25, eye * 0.75)) }
    private static let lashes: Path = eyes { (path: inout Path, x: Double) in
        path.move(to: CGPoint(x: x - eye * 1.1, y: 0))
        path.addLine(to: CGPoint(x: x + eye * 1.1, y: 0))
    }

    private static func draw<Brush: RetroBrush>(_ p: RetroPiece, _ stage: RetroStage, ink: UInt32, top: Double, _ brush: Brush) {
        if p.y + p.r * 1.5 < 0 { return }
        let r: Double = p.r * 0.985 * (1 - 0.06 * p.ghost)
        let id: Double = Double(p.rank + p.shape.rawValue * 40)
        let behind: Double = max(0, min(1, (top - p.y - p.r) / 40))
        let alpha: Double = (1 - 0.6 * p.pale) * (1 - 0.78 * behind)
        let skin: UInt32 = mix(body(p.activity), gold, p.gold)
        let line: UInt32 = p.ghost > 0.5 ? ink : mix(dark(p.activity), goldDark, p.gold)
        let place: CGAffineTransform = CGAffineTransform(translationX: p.x, y: p.y)
        let outline: Path = bodies[p.shape.rawValue].applying(place.rotated(by: p.angle).scaledBy(x: r, y: r))
        if p.ghost > 0.02 { brush.stroke(outline, ink, width: max(1.5, r * 0.13), p.ghost * 0.7 * alpha) }
        if p.ghost < 0.98 { brush.fill(outline, skin, (1 - p.ghost) * alpha) }
        if r < 5 { return }

        // Le visage reste droit quand la pièce roule, sauf celui du triangle.
        let face: CGAffineTransform = (p.shape == .triangle ? place.rotated(by: p.angle).translatedBy(x: 0, y: r * 0.13) : place).scaledBy(x: r, y: r)
        let isBlinking: Bool = RetroPlan.spread(1, stage.time * 0.23 + id * 0.618) < 0.028
        if p.mood == .asleep || isBlinking {
            brush.stroke(closed.applying(face), line, width: r * 0.1, alpha)
        } else if p.mood == .happy && stage.finger == nil {
            brush.stroke(smiling.applying(face), line, width: r * 0.11, alpha)
        } else {
            let look: SIMD2<Double> = gaze(p, stage, id)
            let shift: SIMD2<Double> = look * SIMD2(eye * 0.42, eye * 0.55)
            let pupils: Path = eyes { (path: inout Path, x: Double) in path.addEllipse(in: box(x + shift.x, shift.y, eye * 0.7, eye * 0.7)) }
            brush.fill(whites.applying(face), 0xFFFFFF, alpha)
            brush.fill(pupils.applying(face), 0x14201B, alpha)
            if p.mood == .drowsy {
                brush.fill(lids.applying(face), skin, alpha)
                brush.stroke(lashes.applying(face), line, width: r * 0.07, alpha)
            }
        }
    }

    /// Vers le doigt, vers la colonne la plus haute, ou un peu partout.
    private static func gaze(_ p: RetroPiece, _ stage: RetroStage, _ id: Double) -> SIMD2<Double> {
        if let finger = stage.finger {
            let d: SIMD2<Double> = finger - SIMD2(p.x, p.y)
            return d / max(1, (d * d).sum().squareRoot())
        }
        if p.look != 0 { return SIMD2(p.look, 0) }
        let s: Double = stage.time * 0.35 + id * 0.03
        return SIMD2(sin(s * 1.7) * 0.8, -0.55 + sin(s * 2.3) * 0.45)
    }

    // MARK: Le décor

    private static func ease(_ t: Double) -> Double { return 1 - pow(1 - max(0, min(1, t)), 3) }

    /// Dépasse un peu sa taille, puis revient.
    private static func pop(_ t: Double) -> Double {
        let q: Double = max(0, min(1, t)) - 1
        return 1 + 2.2 * q * q * q + 1.2 * q * q
    }

    private static func disc(_ x: Double, _ y: Double, _ r: Double) -> Path { return Path(ellipseIn: box(x, y, r, r)) }

    private static func rounded(_ x: Double, _ y: Double, _ halfWidth: Double, _ halfHeight: Double, corner: Double) -> Path {
        return Path(roundedRect: box(x, y, halfWidth, halfHeight), cornerRadius: corner)
    }

    private static func lines(_ points: [(Double, Double)], isClosed: Bool = false) -> Path {
        var path: Path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        if isClosed { path.closeSubpath() }
        return path
    }

    private static func glass(_ box: RetroJarBox) -> Path {
        let neck: Double = box.corner * 0.45
        return Path(roundedRect: CGRect(x: box.x, y: box.y, width: box.width, height: box.height),
                    cornerRadii: RectangleCornerRadii(topLeading: neck, bottomLeading: box.corner, bottomTrailing: box.corner, topTrailing: neck), style: .circular)
    }

    /// Derrière les pièces.
    private static func back<Brush: RetroBrush>(_ prop: RetroProp, _ stage: RetroStage, _ look: RetroLook, _ brush: Brush) {
        let shown: Double = ease(stage.age / 0.5)
        switch prop {
        case .crate(let x, let y, let width, let height):
            brush.stroke(lines([(x, y), (x, y + height), (x + width, y + height), (x + width, y)]), look.ink, width: 5, shown)
        case .house(let x, let y, let width, let height, let roof):
            // Elle pousse du sol.
            let floor: Double = y + height
            let wall: Double = floor - height * shown
            let house: Path = lines([(x, wall), (x + width / 2, wall - roof * shown), (x + width, wall), (x + width, floor), (x, floor)], isClosed: true)
            brush.fill(house, look.soft, 1)
            brush.stroke(house, look.ink, width: 5, 1)
        case .dot(let x, let y):
            brush.fill(disc(x, y, 3), look.ink, shown * 0.3)
        case .label(let text, let x, let y, let isStrong, let isOff):
            brush.write(text, at: CGPoint(x: x, y: y), size: 16, isStrong: isStrong, isLeading: true, look.ink, shown * (isOff ? 0.5 : 1), angle: 0)
        case .moon(let x, let y, let radius):
            let rise: Double = y + (1 - shown) * 140
            brush.fill(disc(x, rise, radius), 0xFFE3A1, shown)
            for (dx, dy, size) in [(-0.35, -0.2, 0.2), (0.3, 0.25, 0.26), (0.1, -0.5, 0.12)] {
                brush.fill(disc(x + dx * radius, rise + dy * radius, size * radius), 0xF2C873, shown)
            }
        case .sun(let x, let y, let radius):
            brush.fill(disc(x, y + (1 - shown) * 140, radius), gold, shown)
        case .jar(let box):
            brush.fill(glass(box), look.soft, shown)
        case .clock, .snore:
            break
        }
    }

    /// Devant les pièces.
    private static func front<Brush: RetroBrush>(_ prop: RetroProp, _ stage: RetroStage, _ look: RetroLook, _ jar: RetroJar, _ brush: Brush) {
        let shown: Double = ease(stage.age / 0.5)
        switch prop {
        case .clock(let x, let y, let radius):
            let inside: Double = radius - 18
            for (text, dx, dy) in [("12\u{00A0}h", 0.0, -1.0), ("18\u{00A0}h", 0.86, 0.0), ("0\u{00A0}h", 0.0, 1.0), ("6\u{00A0}h", -0.9, 0.0)] {
                brush.write(text, at: CGPoint(x: x + dx * inside, y: y + dy * inside), size: 15, isStrong: false, isLeading: false, look.ink, shown, angle: 0)
            }
        case .snore(let x, let y):
            for i in 0..<3 {
                let q: Double = RetroPlan.spread(i, 1.0 / 3, stage.time * 0.28)
                brush.write("z", at: CGPoint(x: x + q * 34 + sin(q * 6) * 6, y: y - q * 70), size: 14 + q * 16, isStrong: true, isLeading: false, look.ink,
                            sin(q * Double.pi) * shown, angle: 0)
            }
        case .jar(let box):
            brush.stroke(glass(box), 0xDCE8FF, width: box.glass * 0.9, shown)
            let shine: Double = box.width * 0.0175
            brush.fill(rounded(box.x + box.width * 0.0925, box.y + box.height * 0.34, shine, box.height * 0.22, corner: shine), 0xFFFFFF, shown * 0.5)
            lid(box, stage.age, brush)
            label(box, stage.age, jar, brush)
        case .crate, .house, .dot, .label, .moon, .sun:
            break
        }
    }

    private static func lid<Brush: RetroBrush>(_ box: RetroJarBox, _ age: Double, _ brush: Brush) {
        let fall: Double = (age - RetroStage.lidDelay + 0.35) / 0.35
        if fall <= 0 { return }
        let y: Double = box.y - box.lid - (1 - ease(fall)) * 260
        let alpha: Double = min(1, fall * 3)
        brush.fill(rounded(box.x + box.width / 2, y + box.lid * 0.54, box.width * 0.47, box.lid * 0.54, corner: box.lid * 0.25), 0xFFC259, alpha)
        for i in 0..<15 {
            let across: Double = 0.09 + 0.82 * Double(i) / 14
            brush.fill(rounded(box.x + box.width * across, y + box.lid * 0.53, 1.6, box.lid * 0.31, corner: 1.6), 0xE09A2A, alpha)
        }
    }

    /// L'étiquette se colle une fois le couvercle fermé.
    private static func label<Brush: RetroBrush>(_ box: RetroJarBox, _ age: Double, _ jar: RetroJar, _ brush: Brush) {
        let shown: Double = (age - RetroStage.lidDelay - 0.25) / 0.4
        if shown <= 0 { return }
        let alpha: Double = min(1, shown * 4)
        let width: Double = box.width * 0.72 * pop(shown)
        let height: Double = width * 0.52
        let angle: Double = -0.04
        let center: CGAffineTransform = CGAffineTransform(translationX: box.x + box.width / 2, y: box.y + box.height * 0.63).rotated(by: angle)
        brush.fill(rounded(0, 0, width / 2, height / 2, corner: width * 0.05).applying(center), RetroLook.jar.ink, alpha)
        let big: Double = Double(RetroType.fitted(jar.value, width: width * 0.86, maximum: width * 0.27))
        // « de taf et de cours, décembre 2026 » se lit mieux sur deux lignes.
        let lines: [String] = jar.caption.components(separatedBy: ", ")
        let small: Double = lines.map { Double(RetroType.fitted($0, width: width * 0.86, maximum: width * 0.078)) }.min() ?? 0
        let lift: Double = lines.count > 1 ? 0.16 : 0.1
        brush.write(jar.value, at: CGPoint(x: 0, y: -height * lift).applying(center), size: big, isStrong: true, isLeading: false, RetroLook.jar.background, alpha, angle: angle)
        for (i, line) in lines.enumerated() {
            let y: Double = height * (lines.count > 1 ? 0.19 + 0.17 * Double(i) : 0.28)
            brush.write(line, at: CGPoint(x: 0, y: y).applying(center), size: small, isStrong: false, isLeading: false, RetroLook.jar.background, alpha, angle: angle)
        }
    }
}
