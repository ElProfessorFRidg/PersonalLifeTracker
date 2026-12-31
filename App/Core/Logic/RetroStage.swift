import Foundation

/// Une pièce à l'écran, là où elle est maintenant.
struct RetroPiece {
    let activity: ActivityType
    let shape: RetroShape
    /// Son rang parmi les pièces de la même activité : c'est la même pièce d'une page à l'autre.
    let rank: Int
    var x: Double
    var y: Double
    var r: Double
    var angle: Double
    var vx: Double = 0
    var vy: Double = 0
    var spin: Double = 0
    /// De 0 à 1 : contour seul, dorée, pâlie.
    var ghost: Double = 0
    var gold: Double = 0
    var pale: Double = 0
    /// L'angle déjà rattrapé : un poisson ou un cadeau se remet à l'endroit une fois posé.
    fileprivate var righted: Double = 0
    fileprivate(set) var goal: RetroPose
    fileprivate var delay: Double = 0
    fileprivate var isNew: Bool = true

    var mood: RetroMood
    var look: Double { return goal.look }
    /// L'angle dessiné, le haut vers le haut.
    var tilt: Double { return angle - righted }

    fileprivate func upright() -> Double {
        return shape == .disc ? angle : (angle / shape.turn).rounded() * shape.turn
    }

    fileprivate init(_ pose: RetroPose, rank: Int) {
        activity = pose.activity
        shape = RetroShape.of(pose.activity)
        self.rank = rank
        x = pose.x
        y = pose.y
        r = pose.r
        angle = pose.angle
        goal = pose
        mood = pose.mood
    }

    /// Une pièce hors de toute page : celles qui tombent en pluie par-dessus l'app.
    static func loose(_ body: RetroBody, activity: ActivityType, rank: Int) -> RetroPiece {
        return RetroPiece(RetroPose(activity: activity, x: body.position.x, y: body.position.y, r: body.size, angle: body.angle, mood: .happy), rank: rank)
    }
}

/// Le spectacle : les pièces passent d'une page à l'autre, se rangent sur des ressorts ou tombent en tas. Pur, avancé image par image.
final class RetroStage {
    private enum Mode {
        case lining
        case rising
        case falling
    }

    private(set) var pieces: [RetroPiece] = []
    /// Celles qui ne servent plus : elles sautent et tombent hors de l'écran.
    private(set) var leaving: [RetroPiece] = []
    private(set) var props: [RetroProp] = []
    /// Secondes depuis le début, et depuis l'arrivée sur la page.
    private(set) var time: Double = 0
    private(set) var age: Double = 0
    /// Le choc le plus fort de la dernière image.
    private(set) var knock: Double = 0
    /// Le doigt pousse les pièces, et elles le regardent.
    var finger: SIMD2<Double>? = nil
    /// Où est le bas, selon l'inclinaison du téléphone.
    var down: SIMD2<Double> = SIMD2(0, 1)

    /// La page est retournée autour de cette hauteur.
    private(set) var axis: Double? = nil
    /// L'univers en cours : sa pesanteur, et si les pièces montent.
    let theme: RetroTheme

    init(theme: RetroTheme = .bocal) { self.theme = theme }

    /// La pluie est finie : le couvercle se pose.
    static let lidDelay: Double = 2.9
    /// Au-delà de cet enfoncement, en points, ça se voit.
    static let tight: Double = 1.5

    private var scene: RetroScene = RetroScene()
    private var mode: Mode = .lining
    private var world: RetroWorld = RetroWorld(bodies: [], planes: [])
    private var hasLid: Bool = false
    /// Un tas coincé sous le couvercle rétrécit un peu, jusqu'à ce que plus rien ne se chevauche.
    private var squeeze: Double = 1

    // MARK: Entrer sur une page

    func show(_ next: RetroScene) {
        turn(to: next.axis)
        scene = next
        props = next.props
        age = 0
        hasLid = false
        squeeze = 1
        var known: [Int: Int] = [:]
        if !next.isRain {
            for (i, piece) in pieces.enumerated() { known[RetroStage.key(piece.activity, piece.rank)] = i }
        }
        var counts: [ActivityType: Int] = [:]
        var kept: Set<Int> = []
        var list: [RetroPiece] = []
        for (i, pose) in next.poses.enumerated() {
            let rank: Int = counts[pose.activity] ?? 0
            counts[pose.activity] = rank + 1
            var piece: RetroPiece
            if let old = known[RetroStage.key(pose.activity, rank)] {
                piece = pieces[old]
                piece.isNew = false
                kept.insert(old)
            } else {
                piece = RetroPiece(pose, rank: rank)
                if next.box == nil { piece.y = -pose.r * 2 - Double(i % 7) * 20 }
            }
            piece.goal = pose
            piece.mood = pose.mood
            piece.delay = next.box == nil ? min(0.5, Double(i) * 0.012) : 0
            list.append(piece)
        }
        for (i, piece) in pieces.enumerated() where !kept.contains(i) {
            var gone: RetroPiece = piece
            gone.vx = (RetroPlan.spread(piece.rank, 0.37, 0.1) - 0.5) * 260
            gone.vy = -260 - RetroPlan.spread(piece.rank, 0.71) * 240
            leaving.append(gone)
        }
        pieces = list
        if next.box == nil {
            mode = .lining
        } else if next.isRefill && !kept.isEmpty {
            mode = .rising
        } else {
            release()
        }
    }

    /// La place du dessin a changé sur la même page : on garde ce qui est en cours.
    func adjust(_ next: RetroScene) {
        guard next.poses.count == pieces.count, next.axis == nil, axis == nil else { return show(next) }
        scene = next
        props = next.props
        for i in pieces.indices { pieces[i].goal = next.poses[i] }
        if let box = next.box { world.planes = RetroPlane.planes(box, hasLid: hasLid) }
    }

    /// La pièce telle qu'on la voit, même quand la page est retournée.
    func seen(_ p: RetroPiece) -> RetroPiece {
        guard let axis else { return p }
        var q: RetroPiece = p
        q.y = axis - p.y
        q.angle = -p.angle
        q.righted = -p.righted
        return q
    }

    /// D'une page à l'endroit à une page retournée, les pièces restent où on les voit.
    private func turn(to next: Double?) {
        if next == axis { return }
        let isTurned: Bool = (next == nil) != (axis == nil)
        func moved(_ p: RetroPiece) -> RetroPiece {
            var q: RetroPiece = p
            let seen: Double = axis.map { $0 - p.y } ?? p.y
            q.y = next.map { $0 - seen } ?? seen
            if isTurned {
                q.vy = -p.vy
                q.angle = -p.angle
                q.righted = -p.righted
                q.spin = -p.spin
            }
            return q
        }
        pieces = pieces.map(moved)
        leaving = leaving.map(moved)
        axis = next
    }

    /// La même page déjà posée, pour qui ne veut pas d'animations et pour l'image à garder.
    static func settled(_ scene: RetroScene, theme: RetroTheme = .bocal) -> RetroStage {
        let stage: RetroStage = RetroStage(theme: theme)
        stage.show(scene)
        stage.settle()
        return stage
    }

    func settle() {
        leaving = []
        if scene.box == nil {
            for i in pieces.indices { pieces[i] = RetroPiece(pieces[i].goal, rank: pieces[i].rank) }
        } else {
            for i in pieces.indices { pieces[i] = RetroPiece(scene.poses[i], rank: pieces[i].rank) }
            release()
            var calm: Int = 0
            // Une demi-seconde sans rien qui bouge, une fois le couvercle posé.
            for _ in 0..<600 where calm < 30 {
                fall(1.0 / 60)
                age += 1.0 / 60
                let isLate: Bool = age > RetroStage.lidDelay + 0.3
                calm = isLate && world.press < RetroStage.tight && !pieces.contains(where: { $0.vx * $0.vx + $0.vy * $0.vy > 100 }) ? calm + 1 : 0
            }
        }
        for i in pieces.indices {
            pieces[i].ghost = pieces[i].goal.isGhost ? 1 : 0
            pieces[i].gold = pieces[i].goal.isGold ? 1 : 0
            pieces[i].pale = pieces[i].goal.isPale ? 1 : 0
            pieces[i].righted = pieces[i].upright()
        }
        age = 20
        // Un instant où tout le monde a les yeux ouverts, ou presque.
        time = 1
    }

    private static func key(_ activity: ActivityType, _ rank: Int) -> Int {
        return RetroShape.of(activity).rawValue * 10_000 + rank
    }

    /// Les nouvelles pièces attendent au-dessus de l'écran, celles d'avant sautent vers leur place.
    private func release() {
        mode = .falling
        var bodies: [RetroBody] = []
        for i in pieces.indices {
            let piece: RetroPiece = pieces[i]
            let goal: RetroPose = piece.goal
            var body: RetroBody
            if piece.isNew {
                body = RetroBody(shape: piece.shape, position: SIMD2(goal.x, goal.y), angle: goal.angle, size: goal.r)
            } else {
                body = RetroBody(shape: piece.shape, position: SIMD2(piece.x, piece.y), angle: piece.angle, size: goal.r)
                body.size = min(piece.r, goal.r)
                body.velocity = SIMD2((goal.x - piece.x) * 1.15, -560 - RetroPlan.spread(piece.rank, 0.71) * 420)
                body.spin = (RetroPlan.spread(piece.rank, 0.77) - 0.5) * 10
            }
            bodies.append(body)
        }
        world = RetroWorld(bodies: bodies, planes: scene.box.map { RetroPlane.planes($0, hasLid: false) } ?? [])
    }

    /// Bonne réponse : tout le monde saute de joie.
    func cheer() {
        guard mode == .falling else { return }
        for i in world.bodies.indices {
            let rank: Int = pieces[i].rank
            world.bodies[i].velocity = SIMD2(world.bodies[i].velocity.x + (RetroPlan.spread(rank, 0.37) - 0.5) * 240, -620 - RetroPlan.spread(rank, 0.618) * 420)
            world.bodies[i].spin = (RetroPlan.spread(rank, 0.77) - 0.5) * 16
            pieces[i].mood = .happy
        }
    }

    // MARK: Une image

    func step(_ seconds: Double) {
        let dt: Double = min(seconds, 1.0 / 30)
        time += dt
        age += dt
        knock = 0
        switch mode {
        case .lining:
            for i in pieces.indices where age >= pieces[i].delay { pull(i, dt, stiffness: 150, damping: 17) }
        case .rising:
            for i in pieces.indices where !pieces[i].isNew { pull(i, dt, stiffness: 60, damping: 13) }
            if age > 0.55 {
                for i in pieces.indices { pieces[i].isNew = true }
                release()
            }
        case .falling:
            fall(dt)
        }
        for i in pieces.indices {
            let goal: RetroPose = pieces[i].goal
            pieces[i].ghost += ((goal.isGhost ? 1 : 0) - pieces[i].ghost) * min(1, dt * 7)
            pieces[i].gold += ((goal.isGold ? 1 : 0) - pieces[i].gold) * min(1, dt * 5)
            pieces[i].pale += ((goal.isPale ? 1 : 0) - pieces[i].pale) * min(1, dt * 5)
            pieces[i].righted += (pieces[i].upright() - pieces[i].righted) * min(1, dt * 7)
        }
        let push: Double = theme.isRising && axis == nil ? -2600 : 2600
        for i in leaving.indices {
            leaving[i].vy += push * dt
            leaving[i].x += leaving[i].vx * dt
            leaving[i].y += leaving[i].vy * dt
        }
        leaving.removeAll(where: { $0.y > 1400 || $0.y < -500 })
    }

    private func fall(_ dt: Double) {
        guard let box = scene.box else { return }
        if !hasLid && age > RetroStage.lidDelay {
            hasLid = true
            world.planes = RetroPlane.planes(box, hasLid: true)
        }
        if hasLid && age > RetroStage.lidDelay + 0.3 && world.press > RetroStage.tight { squeeze = max(0.82, squeeze - dt * 0.1) }
        world.gravity = down * theme.gravity
        // Le doigt se pose sur ce qu'on voit, pas sur la page retournée.
        let touch: SIMD2<Double>? = finger.map { (f: SIMD2<Double>) -> SIMD2<Double> in SIMD2(f.x, axis.map { $0 - f.y } ?? f.y) }
        for i in world.bodies.indices {
            world.bodies[i].size += (pieces[i].goal.r * squeeze - world.bodies[i].size) * min(1, dt * 5)
            if let touch {
                let d: SIMD2<Double> = world.bodies[i].position - touch
                let l: Double = max(1, (d * d).sum().squareRoot())
                if l < 90 { world.bodies[i].velocity += d / l * ((90 - l) * 60 * dt) }
            }
        }
        world.step(dt)
        knock = world.knock
        for i in pieces.indices {
            let body: RetroBody = world.bodies[i]
            pieces[i].x = body.position.x
            pieces[i].y = body.position.y
            pieces[i].angle = body.angle
            pieces[i].r = body.size
            pieces[i].vx = body.velocity.x
            pieces[i].vy = body.velocity.y
        }
    }

    /// Un ressort vers la place, sans tour inutile : un carré tourné d'un quart est le même carré.
    private func pull(_ i: Int, _ seconds: Double, stiffness k: Double, damping c: Double) {
        var p: RetroPiece = pieces[i]
        let turn: Double = p.shape.turn
        let angle: Double = p.goal.angle + ((p.angle - p.goal.angle) / turn).rounded() * turn
        let dt: Double = seconds / 2
        for _ in 0..<2 {
            p.vx += ((p.goal.x - p.x) * k - p.vx * c) * dt
            p.vy += ((p.goal.y - p.y) * k - p.vy * c) * dt
            p.spin += ((angle - p.angle) * k - p.spin * c) * dt
            p.x += p.vx * dt
            p.y += p.vy * dt
            p.angle += p.spin * dt
            p.r += (p.goal.r - p.r) * min(1, dt * 9)
        }
        pieces[i] = p
    }
}
