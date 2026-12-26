import Foundation

// Le récap : chaque heure est une pièce. Carré pour le taf, rond pour les cours, triangle pour les courses, aux couleurs de l'app.
// Les mêmes pièces se rangent autrement à chaque page et finissent dans un bocal. Pur : ni horloge ni hasard, la même page se dessine toujours pareil.

/// Couleurs d'une page, en hexadécimal : fond, texte, et l'intérieur des maisons et du bocal.
struct RetroLook: Equatable {
    let background: UInt32
    let ink: UInt32
    let soft: UInt32

    init(_ background: UInt32, _ ink: UInt32, soft: UInt32? = nil) {
        self.background = background
        self.ink = ink
        self.soft = soft ?? background
    }

    static let opening: RetroLook = RetroLook(0xFFD9A0, 0x2A1608)
    static let total: RetroLook = RetroLook(0xCFEFFF, 0x0B2230)
    static let contract: RetroLook = RetroLook(0xDDF3C4, 0x16280A)
    static let share: RetroLook = RetroLook(0xFFF1B8, 0x2B2205)
    static let riddle: RetroLook = RetroLook(0xE2DAFF, 0x1D1147)
    static let month: RetroLook = RetroLook(0xFFCBDB, 0x3A0820)
    static let weekday: RetroLook = RetroLook(0xFFE0C7, 0x331402)
    static let place: RetroLook = RetroLook(0xD3F0EA, 0x06302A, soft: 0xFFFFFF)
    static let duo: RetroLook = RetroLook(0xE9F4C0, 0x1D2604)
    static let hour: RetroLook = RetroLook(0xD6E4FF, 0x0C1C4A)
    static let day: RetroLook = RetroLook(0xFFD3A8, 0x331300)
    static let calm: RetroLook = RetroLook(0xC7CEF5, 0x161B45)
    static let night: RetroLook = RetroLook(0x28306E, 0xF4F0FF)
    static let morning: RetroLook = RetroLook(0xFFDFB5, 0x33200A)
    static let weekend: RetroLook = RetroLook(0xD5F0D8, 0x0C2B14)
    static let money: RetroLook = RetroLook(0xFFF6E3, 0x2E2006)
    static let city: RetroLook = RetroLook(0x0F3D3E, 0xF3FBEF)
    static let jar: RetroLook = RetroLook(0x1E2A5A, 0xFFF6E3, soft: 0x32417E)

    static let all: [RetroLook] = [opening, total, contract, share, riddle, month, weekday, place, duo, hour, day, calm, night, morning, weekend, money, city, jar]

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

/// La forme d'une pièce dit l'activité : la couleur ne suffit pas à tout le monde.
enum RetroShape: Int, CaseIterable {
    case square
    case disc
    case triangle

    static func of(_ activity: ActivityType) -> RetroShape {
        switch activity {
        case .education: return .disc
        case .shopping: return .triangle
        case .work, .personal, .travel, .unknown: return .square
        }
    }

    /// Les coins pour une pièce de demi-taille 1, autour de son centre. Vide pour le rond.
    var corners: [SIMD2<Double>] {
        switch self {
        case .disc: return []
        case .square: return [SIMD2(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)]
        case .triangle: return [SIMD2(0, -1.3739), SIMD2(1.2096, 0.6869), SIMD2(-1.2096, 0.6869)]
        }
    }

    /// La surface d'une pièce de demi-taille 1.
    var area: Double {
        switch self {
        case .square: return 4
        case .disc: return Double.pi
        case .triangle: return 2.4927
        }
    }

    /// Tourner d'autant ne se voit pas.
    var turn: Double {
        switch self {
        case .square: return Double.pi / 2
        case .disc: return Double.pi * 2
        case .triangle: return Double.pi * 2 / 3
        }
    }
}

/// Des pièces d'une même activité.
struct RetroStack: Equatable {
    let activity: ActivityType
    let count: Double

    init(_ activity: ActivityType, _ count: Double) {
        self.activity = activity
        self.count = count
    }

    init(_ activity: ActivityType, _ count: Int) { self.init(activity, Double(count)) }
}

/// Ce que font les pièces sur une page, avec les chiffres qui les rangent.
enum RetroArt: Equatable {
    /// Trois pièces géantes : les activités de la période.
    case opening([ActivityType])
    /// Toutes les heures tombent et s'empilent. `isGold` : la page du brut.
    case pile(ActivityType, Int, isGold: Bool)
    /// Un petit tas qui attend la réponse à la devinette.
    case crowd(ActivityType, Int)
    /// Une colonne par activité ou par mois. `isLeading` : alignées à gauche, au-dessus de leurs chiffres. `unfinished` : le mois en cours, pâli.
    case columns([[RetroStack]], peak: Int?, unfinished: Int?, isLeading: Bool)
    /// Une ligne par jour de la semaine.
    case lines([[RetroStack]], names: [String], peak: Int?)
    /// La caisse contient le contrat : ce qui dépasse est en plus, les places vides sont en moins.
    case crate(done: Int, target: Int)
    /// Une maison par lieu.
    case houses([[RetroStack]])
    /// Un carré et un rond par journée double.
    case pairs(Int)
    /// Les 24 heures d'une journée, midi en haut : la taille dit le temps passé.
    case dial(ActivityType, [Double], peak: Int)
    /// Les heures d'une seule journée, l'une sur l'autre.
    case tower([RetroStack])
    /// Une pièce vide et endormie par jour de repos.
    case sleepers(ActivityType, Int)
    case evening(ActivityType, Int, isMorning: Bool)
    /// Des heures pas encore faites : juste le contour.
    case queue(ActivityType, Int)
    case jar([RetroStack])

    /// Ce qui se fait en haut quand les pièces montent : les tas, les colonnes et le récipient.
    var hangs: Bool {
        switch self {
        case .opening, .pile, .crowd, .columns, .jar: return true
        case .lines, .crate, .houses, .pairs, .dial, .tower, .sleepers, .evening, .queue: return false
        }
    }

    /// Le tas va jusqu'au bord bas de l'écran.
    var isFullBleed: Bool {
        switch self {
        case .opening, .pile: return true
        case .crowd, .columns, .lines, .crate, .houses, .pairs, .dial, .tower, .sleepers, .evening, .queue, .jar: return false
        }
    }
}

enum RetroMood: Equatable {
    case awake
    case happy
    case asleep
    case drowsy
}

/// Où va une pièce, et comment elle se tient.
struct RetroPose: Equatable {
    let activity: ActivityType
    var x: Double
    var y: Double
    /// Demi-taille.
    var r: Double
    var angle: Double = 0
    var mood: RetroMood = .awake
    /// Regarde à gauche (-1), à droite (1), ou où elle veut (0).
    var look: Double = 0
    var isGhost: Bool = false
    var isGold: Bool = false
    var isPale: Bool = false
}

/// Le décor autour des pièces.
enum RetroProp: Equatable {
    case crate(x: Double, y: Double, width: Double, height: Double)
    case house(x: Double, y: Double, width: Double, height: Double, roof: Double)
    case dot(x: Double, y: Double)
    case label(String, x: Double, y: Double, isStrong: Bool, isOff: Bool)
    case clock(x: Double, y: Double, radius: Double)
    case snore(x: Double, y: Double)
    case moon(x: Double, y: Double, radius: Double)
    case sun(x: Double, y: Double, radius: Double)
    case jar(RetroJarBox)
}

/// L'intérieur du récipient, bords compris.
struct RetroJarBox: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    /// Ce qui dépasse au-dessus.
    var head: Double

    /// Un point du récipient, de 0 à 1 dans chaque sens.
    func point(_ across: Double, _ down: Double) -> SIMD2<Double> { return SIMD2(x + width * across, y + height * down) }
}

/// Ce qui retient les pièces qui tombent.
struct RetroBox: Equatable {
    var left: Double
    var right: Double
    var bottom: Double
    /// Le bas arrondi, puis le haut arrondi une fois fermé.
    var corner: Double = 0
    var dome: Double = 0
    /// De combien le fond est plus étroit que le haut, de chaque côté.
    var taper: Double = 0
    /// Le haut, une fois le couvercle posé ou la pluie finie.
    var top: Double
}

/// La place du dessin sur l'écran, entre les textes.
struct RetroZone: Equatable {
    var width: Double
    var top: Double
    var bottom: Double
    /// Le bas de l'écran.
    var floor: Double
    /// Tout l'écran, pour ce qui arrive par en bas.
    var screen: Double = 0

    var height: Double { return max(1, bottom - top) }
}

struct RetroScene: Equatable {
    /// Rangées à leur place, ou au-dessus de l'écran avant de tomber.
    var poses: [RetroPose] = []
    var props: [RetroProp] = []
    /// Nil : les pièces se rangent. Sinon elles tombent dedans.
    var box: RetroBox? = nil
    /// Les pièces d'avant s'en vont, de nouvelles tombent.
    var isRain: Bool = false
    /// Les pièces d'avant remontent d'abord au-dessus de l'écran, pour entrer par le haut du bocal.
    var isRefill: Bool = false
    /// La page est calculée à l'endroit puis retournée : une hauteur `y` se dessine à `axis - y`.
    var axis: Double? = nil
}

/// Des heures aux pièces.
enum RetroCount {
    static let maximum: Int = 120

    /// Heures par pièce : la plus petite valeur qui garde assez peu de pièces pour les voir une par une.
    static func unit(_ minutes: [Int]) -> Int {
        for unit in [1, 2, 5, 10, 15, 20, 25, 50] where minutes.reduce(0, { $0 + pieces($1, unit: unit) }) <= maximum { return unit }
        return 100
    }

    /// Une activité faite a toujours sa pièce.
    static func pieces(_ minutes: Int, unit: Int) -> Int {
        return minutes > 0 ? max(1, Int((Double(minutes) / 60 / Double(unit)).rounded())) : 0
    }

    /// Partage `total` pièces selon des minutes : le compte est toujours juste, et ce qui n'est pas vide garde une pièce.
    static func split(_ values: [Int], total: Int) -> [Int] {
        let sum: Int = values.reduce(0, +)
        var result: [Int] = Array(repeating: 0, count: values.count)
        if sum <= 0 || total <= 0 { return result }
        let exact: [Double] = values.map { Double($0) / Double(sum) * Double(total) }
        for i in values.indices where values[i] > 0 { result[i] = max(1, Int(exact[i])) }
        let order: [Int] = values.indices.filter { values[$0] > 0 }.sorted {
            let a: Double = exact[$0] - exact[$0].rounded(.down)
            let b: Double = exact[$1] - exact[$1].rounded(.down)
            return a != b ? a > b : $0 < $1
        }
        var left: Int = total - result.reduce(0, +)
        var next: Int = 0
        while left > 0 {
            result[order[next % order.count]] += 1
            next += 1
            left -= 1
        }
        while left < 0, let top = result.max(), top > 1, let i = result.firstIndex(of: top) {
            result[i] -= 1
            left += 1
        }
        return result
    }

    /// Des soirs ou des journées doubles par pièce, quand il y en a trop pour les montrer une par une.
    static func group(_ count: Int) -> Int {
        for size in [1, 2, 5, 10] where (count + size - 1) / size <= 60 { return size }
        return 20
    }
}

/// Le plan de chaque page.
enum RetroPlan {
    static let side: Double = 24
    /// Un soupçon d'air entre deux pièces.
    static let gap: Double = 1.04

    /// Toujours le même faux hasard : des valeurs bien étalées entre 0 et 1.
    static func spread(_ i: Int, _ step: Double, _ start: Double = 0) -> Double {
        let x: Double = Double(i) * step + start
        return x - x.rounded(.down)
    }

    static func scene(_ art: RetroArt, in zone: RetroZone, theme: RetroTheme = .bocal) -> RetroScene {
        if !theme.isRising || !art.hangs { return plan(art, zone, theme) }
        // Les pièces montent : la même page, la tête en bas.
        let axis: Double = zone.top + zone.bottom
        var scene: RetroScene = plan(art, RetroZone(width: zone.width, top: zone.top, bottom: zone.bottom, floor: art.isFullBleed ? axis : zone.bottom), theme)
        scene.axis = axis
        if scene.box != nil {
            // Elles attendent sous l'écran, pas derrière le texte.
            let below: Double = max(0, zone.screen - axis)
            for i in scene.poses.indices { scene.poses[i].y -= below }
        }
        return scene
    }

    private static func plan(_ art: RetroArt, _ zone: RetroZone, _ theme: RetroTheme) -> RetroScene {
        switch art {
        case .opening(let activities): return opening(activities, zone)
        case .pile(let activity, let count, let isGold): return pile(activity, count, isGold: isGold, zone)
        case .crowd(let activity, let count): return crowd(activity, count, zone)
        case .columns(let list, let peak, let unfinished, let isLeading): return columns(list, peak: peak, unfinished: unfinished, isLeading: isLeading, zone)
        case .lines(let list, let names, let peak): return lines(list, names: names, peak: peak, zone)
        case .crate(let done, let target): return crate(done: done, target: target, zone)
        case .houses(let list): return houses(list, zone)
        case .pairs(let count): return pairs(count, zone)
        case .dial(let activity, let hours, let peak): return dial(activity, hours, peak: peak, zone)
        case .tower(let list): return tower(list, zone)
        case .sleepers(let activity, let count): return sleepers(activity, count, zone)
        case .evening(let activity, let count, let isMorning): return evening(activity, count, isMorning: isMorning, zone)
        case .queue(let activity, let count): return queue(activity, count, zone)
        case .jar(let list): return jar(list, zone, theme)
        }
    }

    /// Le rangement de `count` cases (`wide` sur `tall`, en demi-tailles) qui donne les plus grandes pièces.
    private static func grid(_ count: Int, width: Double, height: Double, wide: Double, tall: Double, most: Double) -> (r: Double, columns: Int) {
        var best: (r: Double, columns: Int) = (0, 1)
        for columns in 1...max(1, count) {
            let rows: Int = (count + columns - 1) / columns
            let r: Double = min(width / (Double(columns) * wide), height / (Double(max(1, rows)) * tall), most)
            if r > best.r + 1e-9 { best = (r, columns) }
        }
        return best
    }

    /// Des rangées bien droites, posées sur le bas.
    private static func rows(_ activity: ActivityType, _ count: Int, r: Double, columns: Int, left: Double, bottom: Double, mood: RetroMood = .awake,
                             isGhost: Bool = false) -> [RetroPose] {
        return (0..<max(0, count)).map { (i: Int) -> RetroPose in
            RetroPose(activity: activity, x: left + r * gap * Double(1 + 2 * (i % columns)), y: bottom - r * gap * Double(1 + 2 * (i / columns)), r: r,
                      mood: mood, isGhost: isGhost)
        }
    }

    // MARK: Ce qui tombe

    /// Toujours trois : une activité absente laisse sa place à la première.
    private static func three(_ activities: [ActivityType]) -> [ActivityType] {
        let first: ActivityType = activities.first ?? .work
        return [first, activities.count > 1 ? activities[1] : first, activities.count > 2 ? activities[2] : first]
    }

    /// L'entrée dans Bilans : trois têtes qui dépassent du bas de la carte.
    static func cover(_ activities: [ActivityType], theme: RetroTheme, width: Double, height: Double) -> RetroScene {
        let counts: [Int] = [6, 5, 3]
        let list: [RetroStack] = zip(three(activities), counts).map { RetroStack($0, $1) }
        return scene(.jar(list), in: RetroZone(width: width, top: 6, bottom: height - 6, floor: height, screen: height), theme: theme)
    }

    private static func opening(_ activities: [ActivityType], _ z: RetroZone) -> RetroScene {
        let all: [ActivityType] = three(activities)
        let scale: Double = min(z.width / 390, max(0.35, (z.floor - z.top) / 430))
        let sizes: [Double] = [112, 86, 74]
        let across: [Double] = [0.3, 0.74, 0.5]
        let heights: [Double] = [1.2, 3.4, 5.8]
        let angles: [Double] = [-0.3, 0, 0.4]
        let poses: [RetroPose] = all.enumerated().map { (i: Int, activity: ActivityType) -> RetroPose in
            RetroPose(activity: activity, x: z.width * across[i], y: -sizes[i] * scale * heights[i], r: sizes[i] * scale, angle: angles[i])
        }
        return RetroScene(poses: poses, box: RetroBox(left: 0, right: z.width, bottom: z.floor, top: 0))
    }

    private static func pile(_ activity: ActivityType, _ count: Int, isGold: Bool, _ z: RetroZone) -> RetroScene {
        let n: Int = max(1, count)
        // Le tas monte aux six dixièmes de la place, avec les vides entre les pièces.
        let r: Double = max(6, min(46, (z.width * max(1, z.floor - z.top) * 0.6 * 0.8 / Double(n)).squareRoot() / 2))
        let rain: Double = max(900, min(2300, Double(n) * r * 1.3))
        let poses: [RetroPose] = (0..<n).map { (i: Int) -> RetroPose in
            RetroPose(activity: activity, x: r + spread(i, 0.618, 0.2) * (z.width - 2 * r), y: -r * 2 - Double(i) / Double(n) * rain, r: r, angle: Double(i) * 1.3,
                      isGold: isGold)
        }
        return RetroScene(poses: poses, box: RetroBox(left: 0, right: z.width, bottom: z.floor, top: 0))
    }

    private static func crowd(_ activity: ActivityType, _ count: Int, _ z: RetroZone) -> RetroScene {
        let n: Int = max(3, min(16, count))
        let width: Double = z.width - side * 2
        let r: Double = max(8, min(26, (width * z.height * 0.55 * 0.8 / Double(n)).squareRoot() / 2))
        let poses: [RetroPose] = (0..<n).map { (i: Int) -> RetroPose in
            RetroPose(activity: activity, x: side + r + spread(i, 0.618, 0.4) * (width - 2 * r), y: -r * 2 - Double(i) * r * 3.2, r: r, angle: Double(i) * 1.3)
        }
        return RetroScene(poses: poses, box: RetroBox(left: side, right: z.width - side, bottom: z.bottom, top: 0), isRain: true)
    }

    /// Bien mélangées : chaque activité s'étale du fond jusqu'en haut.
    private static func mixed(_ list: [RetroStack]) -> [ActivityType] {
        var order: [(activity: ActivityType, rank: Double)] = []
        for (i, stack) in list.enumerated() {
            for k in 0..<Int(stack.count) { order.append((stack.activity, (Double(k) + 0.5) / stack.count + Double(i) * 1e-4)) }
        }
        return order.sorted { $0.rank < $1.rank }.map { $0.activity }
    }

    private static func jar(_ list: [RetroStack], _ z: RetroZone, _ theme: RetroTheme) -> RetroScene {
        let v: RetroVessel = theme.vessel
        let width: Double = min(z.width * v.most, (z.height - 8) / (v.head + v.height + v.foot))
        let height: Double = width * v.height
        let left: Double = (z.width - width) / 2
        let top: Double = z.top + (z.height - width * (v.head + v.height + v.foot)) / 2 + width * v.head
        let frame: RetroJarBox = RetroJarBox(x: left, y: top, width: width, height: height, head: width * v.head)
        if theme == .decembre { return RetroScene(poses: tree(mixed(list), frame), props: [.jar(frame)]) }
        let glass: Double = width * v.glass
        let room: Double = (width * width * v.area - glass * (2 * height + width)) * v.fill
        // Des ronds jetés en vrac laissent plus de vide que des carrés.
        let surface: Double = list.reduce(0) { $0 + $1.count * RetroShape.of($1.activity).area / (RetroShape.of($1.activity) == .disc ? 0.77 : 0.84) }
        let r: Double = min(width * 0.13, height * 0.16, 34, (max(1, room) / max(1, surface)).squareRoot())
        let edge: Double = glass + width * v.taper * 0.5 + r * 1.3
        let poses: [RetroPose] = mixed(list).enumerated().map { (i: Int, activity: ActivityType) -> RetroPose in
            RetroPose(activity: activity, x: left + edge + spread(i, 0.618, 0.3) * max(0, width - 2 * edge), y: -r * 2 - Double(i) * r * 1.5, r: r, angle: Double(i) * 1.3)
        }
        let box: RetroBox = RetroBox(left: left + glass, right: left + width - glass, bottom: top + height - glass, corner: max(0, width * v.corner - glass),
                                     dome: max(0, width * v.dome - glass), taper: width * v.taper, top: top + 2)
        return RetroScene(poses: poses, props: [.jar(frame)], box: box, isRefill: true)
    }

    /// Les boules s'accrochent en rangées, larges en bas et étroites en haut.
    private static func tree(_ list: [ActivityType], _ frame: RetroJarBox) -> [RetroPose] {
        let n: Int = list.count
        func seats(_ r: Double) -> [Int] {
            var rows: [Int] = []
            var y: Double = frame.y + frame.height - r * 1.5
            while y - r > frame.y + frame.height * 0.06 {
                let wide: Double = frame.width * 0.84 * (y - r - frame.y) / frame.height
                rows.append(max(0, Int(wide / (2 * r * 1.12))))
                y -= 2 * r * 1.1
            }
            return rows
        }
        var r: Double = 30
        while r > 3 && seats(r).reduce(0, +) < n { r *= 0.97 }
        let rows: [Int] = seats(r)
        // Des places en trop : elles se répartissent sur toutes les rangées, l'arbre est garni jusqu'en haut.
        let used: [Int] = RetroCount.split(rows, total: n)
        var poses: [RetroPose] = []
        for (row, count) in used.enumerated() {
            let y: Double = frame.y + frame.height - r * 1.5 - Double(row) * 2 * r * 1.1
            let step: Double = min(3.2 * r, rows[row] > 0 ? frame.width * 0.84 * (y - r - frame.y) / frame.height / Double(max(1, count)) : 0)
            for k in 0..<count where poses.count < n {
                let x: Double = frame.x + frame.width / 2 + (Double(k) - Double(count - 1) / 2) * step
                poses.append(RetroPose(activity: list[poses.count], x: x, y: y + sin(Double(poses.count) * 2.1) * r * 0.08, r: r, angle: sin(Double(poses.count) * 1.7) * 0.12))
            }
        }
        return poses
    }

    // MARK: Ce qui se range

    private static func columns(_ list: [[RetroStack]], peak: Int?, unfinished: Int?, isLeading: Bool, _ z: RetroZone) -> RetroScene {
        let totals: [Int] = list.map { $0.reduce(0) { $0 + Int($1.count) } }
        guard let most = totals.max(), most > 0 else { return RetroScene() }
        let width: Double = (z.width - side * 2) / Double(list.count)
        func size(_ across: Int) -> Double {
            return min(width * (list.count > 4 ? 0.96 : 0.88) / (2 * Double(across) * gap), z.height / (2 * gap * Double((most + across - 1) / across)), 40)
        }
        let top: Double = (1...8).map { size($0) }.max() ?? 1
        // Presque aussi grandes mais à plusieurs de front : la colonne a du corps.
        let across: Int = (1...8).last(where: { size($0) >= top * 0.85 }) ?? 1
        let r: Double = size(across)
        var poses: [RetroPose] = []
        for (i, column) in list.enumerated() {
            let left: Double = isLeading ? side + width * Double(i) : side + width * (Double(i) + 0.5) - Double(across) * r * gap
            let look: Double = peak.map { $0 == i ? 0 : $0 > i ? 1 : -1 } ?? 0
            var k: Int = 0
            for stack in column {
                for _ in 0..<Int(stack.count) {
                    poses.append(RetroPose(activity: stack.activity, x: left + r * gap * Double(1 + 2 * (k % across)), y: z.bottom - r * gap * Double(1 + 2 * (k / across)),
                                           r: r, mood: i == peak ? .happy : .awake, look: look, isPale: i == unfinished))
                    k += 1
                }
            }
        }
        return RetroScene(poses: poses)
    }

    private static func lines(_ list: [[RetroStack]], names: [String], peak: Int?, _ z: RetroZone) -> RetroScene {
        let totals: [Int] = list.map { $0.reduce(0) { $0 + Int($1.count) } }
        guard let most = totals.max(), most > 0 else { return RetroScene() }
        let lead: Double = 46
        let tall: Double = z.height / Double(list.count)
        func size(_ deep: Int) -> Double {
            return min(tall * 0.86 / (2 * Double(deep) * gap), (z.width - side * 2 - lead) / (2 * gap * Double((most + deep - 1) / deep)), 26)
        }
        let deep: Int = (1...5).max(by: { size($0) < size($1) }) ?? 1
        let r: Double = size(deep)
        var scene: RetroScene = RetroScene()
        for (i, line) in list.enumerated() {
            let y: Double = z.top + tall * (Double(i) + 0.5)
            let used: Int = min(deep, max(1, totals[i]))
            scene.props.append(.label(names.indices.contains(i) ? names[i] : "", x: side, y: y, isStrong: i == peak, isOff: totals[i] == 0))
            var k: Int = 0
            for stack in line {
                for _ in 0..<Int(stack.count) {
                    scene.poses.append(RetroPose(activity: stack.activity, x: side + lead + r * gap * Double(1 + 2 * (k / deep)),
                                                 y: y + (Double(k % deep) - Double(used - 1) / 2) * 2 * r * gap, r: r, mood: i == peak ? .happy : .awake))
                    k += 1
                }
            }
        }
        return scene
    }

    private static func crate(done: Int, target: Int, _ z: RetroZone) -> RetroScene {
        let all: Int = max(1, done, target)
        let tall: Double = z.height * 0.96 - 10
        let best: (r: Double, columns: Int) = grid(all, width: (z.width - side * 2) * 0.8, height: tall, wide: 2 * gap, tall: 2 * gap, most: 40)
        let columns: Int = max(1, min(target, best.columns))
        let rowsNeeded: Int = (all + columns - 1) / columns
        let r: Double = min(best.r, tall / (Double(rowsNeeded) * 2 * gap))
        let width: Double = Double(columns) * 2 * r * gap
        let left: Double = (z.width - width) / 2
        let base: Double = z.bottom - 10
        var poses: [RetroPose] = rows(.work, all, r: r, columns: columns, left: left, bottom: base)
        for i in poses.indices {
            poses[i].isGhost = i >= done
            if i >= target { poses[i].mood = .happy }
        }
        let height: Double = Double((target + columns - 1) / columns) * 2 * r * gap
        return RetroScene(poses: poses, props: [.crate(x: left - 7, y: base - height - 2, width: width + 14, height: height + 9)])
    }

    private static func houses(_ list: [[RetroStack]], _ z: RetroZone) -> RetroScene {
        let counts: [Int] = list.map { max(1, $0.reduce(0) { $0 + Int($1.count) }) }
        guard let most = counts.max() else { return RetroScene() }
        var best: (r: Double, columns: [Int], units: Double, isSquat: Bool) = (0, [], 1, false)
        for across in 1...14 {
            let columns: [Int] = counts.map { max(1, min($0, Int((Double(across) * (Double($0) / Double(most)).squareRoot()).rounded()))) }
            let units: Double = columns.reduce(0) { $0 + Double($1) * 2 * gap + 1.1 } + Double(columns.count - 1) * 0.9
            let tall: Double = zip(counts, columns).map { (n: Int, c: Int) -> Double in
                Double((n + c - 1) / c) * 2 * gap + 1.1 + (Double(c) * gap + 0.55) * 0.62
            }.max() ?? 1
            let r: Double = min((z.width - side * 2) / units, z.height / tall, 30)
            // Une maison, pas une tour.
            let widest: Int = columns.max() ?? 1
            let isSquat: Bool = Double((most + widest - 1) / widest) <= Double(widest) * 1.35
            if (isSquat && !best.isSquat) || (isSquat == best.isSquat && r > best.r + 1e-9) { best = (r, columns, units, isSquat) }
        }
        let r: Double = best.r
        var scene: RetroScene = RetroScene()
        var x: Double = side + (z.width - side * 2 - best.units * r) / 2
        for (i, stacks) in list.enumerated() {
            let columns: Int = best.columns[i]
            let wide: Double = (Double(columns) * 2 * gap + 1.1) * r
            let tall: Double = (Double((counts[i] + columns - 1) / columns) * 2 * gap + 0.9) * r
            scene.props.append(.house(x: x, y: z.bottom - tall, width: wide, height: tall, roof: wide * 0.31))
            var k: Int = 0
            for stack in stacks {
                for _ in 0..<Int(stack.count) {
                    scene.poses.append(RetroPose(activity: stack.activity, x: x + 0.55 * r + r * gap * Double(1 + 2 * (k % columns)),
                                                 y: z.bottom - 0.45 * r - r * gap * Double(1 + 2 * (k / columns)), r: r))
                    k += 1
                }
            }
            x += wide + 0.9 * r
        }
        return scene
    }

    private static func pairs(_ count: Int, _ z: RetroZone) -> RetroScene {
        let n: Int = max(1, count)
        let wide: Double = 4.9
        let tall: Double = 2.6
        let best: (r: Double, columns: Int) = grid(n, width: z.width - side * 2, height: z.height * 0.96, wide: wide, tall: tall, most: 44)
        let r: Double = best.r
        let lines: Int = (n + best.columns - 1) / best.columns
        let left: Double = (z.width - Double(best.columns) * wide * r) / 2
        let top: Double = z.bottom - Double(lines) * tall * r - (z.height - Double(lines) * tall * r) * 0.35
        let missing: Int = lines * best.columns - n
        var poses: [RetroPose] = []
        for i in 0..<n {
            let line: Int = i / best.columns
            let shift: Double = line == lines - 1 ? Double(missing) * wide * r / 2 : 0
            let x: Double = left + shift + (Double(i % best.columns) + 0.5) * wide * r
            let y: Double = top + (Double(line) + 0.5) * tall * r
            poses.append(RetroPose(activity: .work, x: x - r * 1.02, y: y, r: r, angle: 0.09, mood: .happy))
            poses.append(RetroPose(activity: .education, x: x + r * 1.02, y: y, r: r, mood: .happy))
        }
        return RetroScene(poses: poses)
    }

    private static func dial(_ activity: ActivityType, _ hours: [Double], peak: Int, _ z: RetroZone) -> RetroScene {
        let outer: Double = min(z.width - 28, z.height) / 2
        let big: Double = outer * 0.1
        let ring: Double = outer - big * 1.05
        let x: Double = z.width / 2
        let y: Double = z.top + z.height / 2
        let most: Double = max(1e-9, hours.max() ?? 1)
        var scene: RetroScene = RetroScene()
        for (hour, value) in hours.enumerated() {
            let angle: Double = Double(hour - 12) * Double.pi / 12
            let at: SIMD2<Double> = SIMD2(x + sin(angle) * ring, y - cos(angle) * ring)
            if value > 0 {
                // L'heure de pointe sort du rang.
                let r: Double = hour == peak ? big * 1.32 : big * 0.9 * max(0.35, (value / most).squareRoot())
                scene.poses.append(RetroPose(activity: activity, x: at.x, y: at.y, r: r, angle: angle, mood: hour == peak ? .happy : .awake))
            } else {
                scene.props.append(.dot(x: at.x, y: at.y))
            }
        }
        scene.props.append(.clock(x: x, y: y, radius: ring - big))
        return scene
    }

    private static func tower(_ list: [RetroStack], _ z: RetroZone) -> RetroScene {
        let total: Double = list.reduce(0) { $0 + $1.count }
        if total <= 0 { return RetroScene() }
        let r: Double = min(z.height / (2 * gap * total.rounded(.up)), 40)
        var poses: [RetroPose] = []
        var y: Double = z.bottom
        for stack in list {
            var left: Double = stack.count
            while left > 0.05 {
                // Une demi-heure est une demi-pièce, posée au bout.
                let size: Double = r * (left < 0.95 ? max(0.45, left) : 1)
                let k: Double = Double(poses.count)
                y -= size * gap
                poses.append(RetroPose(activity: stack.activity, x: z.width / 2 + sin(k * 2.4) * r * 0.16, y: y, r: size, angle: sin(k * 1.7) * 0.05))
                y -= size * gap
                left -= 1
            }
        }
        return RetroScene(poses: poses)
    }

    /// Sept par rangée, comme une semaine.
    private static func sleepers(_ activity: ActivityType, _ count: Int, _ z: RetroZone) -> RetroScene {
        let n: Int = max(1, count)
        let columns: Int = min(n > 56 ? 14 : 7, n)
        let lines: Int = (n + columns - 1) / columns
        let r: Double = min((z.width - side * 2) / (Double(columns) * 2 * gap), z.height * 0.8 / (Double(lines) * 2.1 * gap), 38)
        let left: Double = (z.width - Double(columns) * 2 * r * gap) / 2
        return RetroScene(poses: rows(activity, n, r: r, columns: columns, left: left, bottom: z.bottom, mood: .asleep, isGhost: true),
                          props: [.snore(x: left + r * 2.2, y: z.bottom - Double(lines) * 2 * r * gap - 6)])
    }

    private static func evening(_ activity: ActivityType, _ count: Int, isMorning: Bool, _ z: RetroZone) -> RetroScene {
        let n: Int = max(1, count)
        let best: (r: Double, columns: Int) = grid(n, width: z.width - side * 2, height: z.height * 0.5, wide: 2 * gap, tall: 2 * gap, most: 34)
        let left: Double = (z.width - Double(best.columns) * 2 * best.r * gap) / 2
        let radius: Double = min(z.height * 0.19, 64)
        let x: Double = z.width - side - radius
        let y: Double = z.top + radius + 6
        return RetroScene(poses: rows(activity, n, r: best.r, columns: best.columns, left: left, bottom: z.bottom, mood: .drowsy),
                          props: [isMorning ? .sun(x: x, y: y, radius: radius) : .moon(x: x, y: y, radius: radius)])
    }

    private static func queue(_ activity: ActivityType, _ count: Int, _ z: RetroZone) -> RetroScene {
        let n: Int = max(1, count)
        let best: (r: Double, columns: Int) = grid(n, width: z.width - side * 2, height: z.height * 0.9, wide: 2 * gap, tall: 2 * gap, most: 34)
        return RetroScene(poses: rows(activity, n, r: best.r, columns: best.columns, left: side, bottom: z.bottom, isGhost: true))
    }
}
