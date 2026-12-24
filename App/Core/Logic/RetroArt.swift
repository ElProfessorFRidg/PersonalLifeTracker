import Foundation

// Le dessin d'une rétro : 150 lignes fines (cinq groupes de trente) qui se déforment d'une page à la suivante, comme la gravure d'un billet.
// La forme vient toujours des chiffres de la page. Pur : la carte graphique (RetroShader), le dessin fixe et le ticket suivent les mêmes règles.
// Repris du récap de l'app de budget d'Aubin, édition 2026.

/// Couleurs d'une page, en hexadécimal : fond, texte, lignes.
struct RetroLook: Equatable {
    let background: UInt32
    let ink: UInt32
    let lines: [UInt32]

    static let opening: RetroLook = RetroLook(background: 0xD93414, ink: 0xFFFFFF, lines: [0xFFD9C9])
    static let total: RetroLook = RetroLook(background: 0x1B36F5, ink: 0xFFFFFF, lines: [0x9FD0FF])
    static let share: RetroLook = RetroLook(background: 0xFFCF3F, ink: 0x2A1500, lines: [0xB23A00])
    static let riddle: RetroLook = RetroLook(background: 0x0F5B43, ink: 0xEFFFF2, lines: [0xA9ECB0])
    static let place: RetroLook = RetroLook(background: 0xF6C3E6, ink: 0x3D0327, lines: [0xD6126C])
    static let month: RetroLook = RetroLook(background: 0xC6F0AD, ink: 0x062E1B, lines: [0x0A7A49])
    static let duo: RetroLook = RetroLook(background: 0xFFD3B5, ink: 0x3A1000, lines: [0xE23F12, 0x1B36F5])
    static let weekday: RetroLook = RetroLook(background: 0xCFE0FF, ink: 0x06184F, lines: [0x1B36F5])
    static let hour: RetroLook = RetroLook(background: 0xFF8F2E, ink: 0x2A0D00, lines: [0x7D1F00])
    static let day: RetroLook = RetroLook(background: 0xA3122F, ink: 0xFFF0EA, lines: [0xFFA597])
    static let calm: RetroLook = RetroLook(background: 0xD9F3E4, ink: 0x04352A, lines: [0x078A68])
    static let night: RetroLook = RetroLook(background: 0x0D1233, ink: 0xF3F1FF, lines: [0x8EA2FF, 0xFFD98A])
    static let money: RetroLook = RetroLook(background: 0xFFE08A, ink: 0x2D1A00, lines: [0xC06A00])
    static let ticket: RetroLook = RetroLook(background: 0x0C4A35, ink: 0xEAFFF0, lines: [0x2F8F66])

    static let all: [RetroLook] = [opening, total, share, riddle, place, month, duo, weekday, hour, day, calm, night, money, ticket]

    /// Rouge, vert, bleu de 0 à 1.
    static func rgb(_ hex: UInt32) -> SIMD3<Float> {
        return SIMD3<Float>(Float((hex >> 16) & 255), Float((hex >> 8) & 255), Float(hex & 255)) / 255
    }

    /// Contraste WCAG entre deux couleurs.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func light(_ hex: UInt32) -> Double {
            func linear(_ x: Double) -> Double { return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(Double((hex >> 16) & 255) / 255) + 0.7152 * linear(Double((hex >> 8) & 255) / 255)
                + 0.0722 * linear(Double(hex & 255) / 255)
        }
        let x: Double = light(a)
        let y: Double = light(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Motif d'une page, avec les chiffres qui lui donnent sa forme.
enum RetroArt: Equatable {
    /// Grande rosace, ondulée par la période.
    case opening
    case waves
    /// Une tresse par valeur, longueur proportionnelle.
    case braids([Double])
    case riddle
    /// Rosace sur le côté, un pétale de plus à chaque passage.
    case bloom(Int)
    case twin
    /// Relief : 12 mois ou 7 jours.
    case ridge([Double])
    /// Cadran de 24 h, midi en haut comme sur l'Accueil.
    case dial([Double])
    case burst(Int)
    case calm
    case night(Int)
    case ticket
}

/// Un groupe de trente lignes. `a` et `b` : réglages du motif, `b.w` son type (0 rosace, 1 vagues, 2 relief, 3 cadran, 4 tresse, 5 arcs).
struct RetroShape: Equatable {
    var a: SIMD4<Float>
    var b: SIMD4<Float>

    init(_ a0: Float, _ a1: Float, _ a2: Float, _ a3: Float, _ b0: Float, _ b1: Float, _ b2: Float, _ b3: Float) {
        a = SIMD4<Float>(a0, a1, a2, a3)
        b = SIMD4<Float>(b0, b1, b2, b3)
    }

    /// Groupe absent de la page.
    static let hidden: RetroShape = RetroShape(-900, -900, 1, 2, 8, 1, 0.1, 0)
    var isHidden: Bool { return a.x < -800 }
}

/// Une page prête à tracer, en points de l'écran.
struct RetroPlate: Equatable {
    var shapes: [RetroShape]
    /// 24 valeurs de 0 à 1.
    var data: [Float]
    /// Zone du relief : gauche, haut, droite, bas.
    var zone: SIMD4<Float>
    var lineWidth: Float
    /// Une couleur par groupe.
    var colors: [SIMD3<Float>]
    var background: SIMD3<Float>
}

enum RetroArtMath {
    static let groups: Int = 5
    static let linesPerGroup: Int = 30
    private static let tau: Float = Float.pi * 2

    /// `top` et `bottom` : la place laissée libre entre les textes. `pulse` : douze valeurs, le rythme de la période.
    static func plate(_ art: RetroArt, look: RetroLook, width: Double, height: Double, top: Double, bottom: Double, pulse: [Double]) -> RetroPlate {
        let w: Float = Float(width)
        let h: Float = Float(height)
        let t: Float = Float(top)
        let b: Float = Float(max(top + 1, bottom))
        let u: Float = min(w, h * 0.54)
        let H: Float = b - t
        var shapes: [RetroShape] = []
        var data: [Float] = scaled(pulse)
        var zone: SIMD4<Float> = SIMD4<Float>(0, t, w, b)
        var line: Float = 0.8

        func rose(_ x: Float, _ y: Float, _ r: Float, _ rings: [[Float]]) {
            for q in rings { shapes.append(RetroShape(x, y, r * q[0], r * q[1], q[2], q[3], q[4], 0)) }
        }

        switch art {
        case .opening:
            let r: Float = min(w * 0.86, h * 0.42)
            rose(w * 0.7, min(h * 0.4, b - r * 0.93), r,
                 [[0.74, 1, 24, -2, 0.16], [0.53, 0.79, 24, 1, -0.12], [0.35, 0.57, 16, 2, 0.16], [0.17, 0.38, 16, 1, -0.2], [0.05, 0.19, 8, 1, 0.25]])
        case .waves:
            // Plus sage que dans l'original : au fil du mouvement, elle ne passe jamais derrière un texte.
            for _ in 0..<groups { shapes.append(RetroShape(t + H * 0.5, min(H * 0.29, u * 0.55), (390 / w) * 1.1, 0, 0, 0, 0, 1)) }
        case .braids(let values):
            let list: [Double] = Array(values.prefix(groups))
            let top: Double = max(list.max() ?? 1, 0.000001)
            let gap: Float = min(H / Float(max(list.count, 3)), u * 0.19)
            let y0: Float = t + (H - gap * Float(list.count)) / 2 + gap / 2
            for (i, value) in list.enumerated() {
                shapes.append(RetroShape(-6, y0 + Float(i) * gap, (w + 12) * max(0.05, Float(value / top) * 0.96), gap * 0.72, u / 390, Float(i) * 1.7, 0.7, 4))
            }
        case .riddle:
            rose(w / 2, t + H / 2, min(w * 0.4, H * 0.46),
                 [[0.72, 1, 19, 1, 0.1], [0.5, 0.76, 19, 2, -0.1], [0.32, 0.54, 11, 1, 0.16], [0.16, 0.36, 11, 2, -0.2], [0.04, 0.18, 5, 1, 0.2]])
        case .bloom(let count):
            let n: Float = Float(petals(count))
            // Un peu plus haut que dans l'original : elle ne mord pas sur la liste.
            rose(w * 0.74, t + H * 0.5, min(u * 0.56, H * 0.5),
                 [[0.76, 1, n, -2, 0.1], [0.55, 0.8, n, 1, -0.12], [0.36, 0.6, (n * 0.66).rounded(), 2, 0.14], [0.18, 0.4, (n * 0.5).rounded(), 1, -0.16],
                  [0.05, 0.21, max(5, (n * 0.3).rounded()), 1, 0.2]])
        case .twin:
            let r: Float = min(w * 0.3, H * 0.36)
            let y: Float = t + H / 2
            rose(w / 2 - r * 0.62, y - r * 0.2, r, [[0.7, 1, 18, 2, 0.12], [0.36, 0.76, 18, 1, -0.12], [0.06, 0.4, 9, 1, 0.16]])
            rose(w / 2 + r * 0.62, y + r * 0.2, r, [[0.6, 1, 14, 2, -0.12], [0.1, 0.66, 14, 1, 0.12]])
        case .ridge(let values):
            data = scaled(values)
            zone = SIMD4<Float>(24, t + H * 0.04, w - 24, b + u * 0.03)
            for _ in 0..<groups { shapes.append(RetroShape(Float(max(2, values.count)), 0, 0, 0, 0, 0, 0, 2)) }
            line = 0.85
        case .dial(let hours):
            data = scaled((0..<24).map { (i: Int) -> Double in hours.count == 24 ? hours[(i + 12) % 24] : 0 })
            let r: Float = dialRadius(width: w, zone: H)
            for _ in 0..<groups { shapes.append(RetroShape(w / 2, t + H * 0.5, r * 0.44, r, 0, 0, 0, 3)) }
        case .burst(let count):
            let n: Float = Float(min(12, max(1, count)))
            rose(w * 0.7, t + H * 0.5, min(w * 0.6, H * 0.5),
                 [[0.7, 1, max(5, n * 3), -2, 0.1], [0.48, 0.76, max(5, n * 3), 1, -0.1], [0.3, 0.54, max(4, n * 2), 1, 0.14], [0.14, 0.34, max(3, n), 1, -0.18],
                  [0.02, 0.16, max(3, n), 1, 0.2]])
        case .calm:
            for i in 0..<groups { shapes.append(RetroShape(t + H * (0.3 + Float(i) * 0.1), u * 0.035 * (1 + Float(i) * 0.3), 1, 0, 0, Float(i), 0, 5)) }
        case .night(let count):
            let n: Float = Float(max(5, min(40, count)))
            let half: Float = (n / 2).rounded(.down)
            let r: Float = min(w * 0.4, H * 0.5)
            rose(w * 0.62, t + H * 0.48, r,
                 [[0.74, 1, n, 2, 0.08], [0.5, 0.78, n, 1, -0.1], [0.3, 0.54, max(5, half), 1, 0.12], [0.14, 0.34, max(4, half), 2, -0.14], [0.02, 0.17, 5, 1, 0.2]])
        case .ticket:
            rose(w * 0.5, h * 0.42, min(w * 0.95, h * 0.42),
                 [[0.76, 1, 30, -2, 0.06], [0.56, 0.8, 30, 1, -0.05], [0.37, 0.6, 18, 2, 0.06], [0.19, 0.41, 18, 1, -0.07], [0.04, 0.23, 9, 1, 0.08]])
        }
        while shapes.count < groups { shapes.append(RetroShape.hidden) }

        let first: SIMD3<Float> = RetroLook.rgb(look.lines[0])
        let second: SIMD3<Float> = RetroLook.rgb(look.lines.last ?? look.lines[0])
        // Deux couleurs : le duo change au quatrième groupe, la nuit au troisième.
        let split: Int = art == .twin ? 3 : 2
        return RetroPlate(shapes: shapes, data: data, zone: zone, lineWidth: line * max(0.9, min(1.5, u / 390)),
                          colors: (0..<groups).map { $0 < split ? first : second }, background: RetroLook.rgb(look.background))
    }

    /// Rayon extérieur du cadran, pour y poser les heures.
    static func dialRadius(width: Float, zone: Float) -> Float { return min(width * 0.47, zone * 0.5) }

    /// Plus de passages, plus de pétales, sans jamais devenir illisible.
    static func petals(_ count: Int) -> Int { return max(6, min(36, Int((Double(max(0, count)).squareRoot() * 2).rounded()))) }

    /// De 0 à 1, sur 24 cases.
    static func scaled(_ values: [Double]) -> [Float] {
        let top: Double = max(values.max() ?? 0, 0.000001)
        return (0..<24).map { $0 < values.count ? Float(max(0, values[$0]) / top) : 0 }
    }

    // MARK: Un point d'une ligne

    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { return a + (b - a) * t }
    private static func smooth(_ t: Float) -> Float { return t * t * (3 - 2 * t) }

    /// `u` : la ligne dans son groupe, `t` : l'avancée sur la ligne, `time` : l'horloge du mouvement (0 : immobile).
    static func point(_ plate: RetroPlate, group: Int, u: Float, t: Float, time: Float, width: Float) -> SIMD2<Float> {
        let a: SIMD4<Float> = plate.shapes[group].a
        let b: SIMD4<Float> = plate.shapes[group].b
        let d: [Float] = plate.data
        let z: SIMD4<Float> = plate.zone
        let v: Float = (Float(group) + u) / 5
        let x: Float = -20 + (width + 40) * t
        switch Int(b.w) {
        case 0:
            let th: Float = t * tau
            let ph: Float = u * tau + time * b.z * 2
            var amplitude: Float = (a.w - a.z) / 2
            let harmonic: Float = abs(b.y)
            if b.y < 0 {
                let m: Float = t * 12
                let i: Int = Int(m) % 12
                amplitude *= 0.55 + 0.6 * mix(d[i], d[(i + 1) % 12], m - Float(Int(m)))
            }
            let r: Float = (a.z + a.w) / 2 + amplitude * sin(b.x * th + ph) * (0.72 + 0.28 * cos(b.x * harmonic * th - ph * 2))
            return SIMD2<Float>(a.x + cos(th) * r, a.y + sin(th) * r)
        case 1:
            let k: Float = x * a.z
            let wave: Float = sin(k * 0.0105 + v * 2.6 + time * 0.25) * (0.35 + 0.65 * sin(k * 0.0062 + v * 1.9 + 0.6 - time * 0.18))
            return SIMD2<Float>(x, a.x + a.y * wave + (v - 0.5) * a.y * 1.5 * cos(k * 0.0083 - 1 + v + time * 0.12))
        case 2:
            let count: Int = Int(a.x)
            let slot: Float = (z.z - z.x) / a.x
            let px: Float = -10 + (width + 20) * t
            let f: Float = max(0, min(a.x - 1, (px - z.x) / slot - 0.5))
            let i: Int = min(count - 2, Int(f))
            let level: Float = mix(d[i], d[i + 1], smooth(f - Float(i)))
            return SIMD2<Float>(px, z.w - (z.w - z.y) * level * pow(1 - v, 0.85) - (1 - v) * 10 + sin(px * 0.045 + v * 26 + time * 0.6) * 1.5)
        case 3:
            let th: Float = t * tau - Float.pi / 2
            let m: Float = t * 24
            let i: Int = Int(m) % 24
            let level: Float = mix(d[i], d[(i + 1) % 24], smooth(m - Float(Int(m))))
            let r: Float = a.z + (a.w - a.z) * (0.14 * v + 0.86 * level * v) + sin(th * 24 + v * 18 + time * 0.5) * 1.3
            return SIMD2<Float>(a.x + cos(th) * r, a.y + sin(th) * r)
        case 4:
            let px: Float = a.x + a.z * t
            let p: Float = u * tau
            return SIMD2<Float>(px, a.y + a.w * 0.5 * sin(px * 0.034 / b.x + p + time * b.z) * (0.74 + 0.26 * cos(px * 0.013 / b.x - p * 2 + b.y)))
        default:
            return SIMD2<Float>(x, a.x + (u - 0.5) * a.y * 2.4 + a.y * sin(x * 0.012 + b.y * 0.9 + u * 1.4 + time * 0.3))
        }
    }
}
