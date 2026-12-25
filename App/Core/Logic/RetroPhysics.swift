import Foundation

/// Un mur, un sol ou un couvercle : les pièces restent du côté où pointe la normale.
struct RetroPlane {
    let normal: SIMD2<Double>
    let offset: Double

    static func planes(_ box: RetroBox, hasLid: Bool) -> [RetroPlane] {
        var list: [RetroPlane] = [RetroPlane(normal: SIMD2(0, -1), offset: -box.bottom)]
        for side in [1.0, -1.0] {
            // Le bord, droit ou penché vers le fond.
            let rim: SIMD2<Double> = SIMD2(side > 0 ? box.left : box.right, box.top)
            let slope: SIMD2<Double> = SIMD2(side * (box.bottom - box.top), -box.taper)
            let wall: SIMD2<Double> = box.taper > 0 ? slope / (slope * slope).sum().squareRoot() : SIMD2(side, 0)
            list.append(RetroPlane(normal: wall, offset: (wall * rim).sum()))
            list += arc(side, radius: box.corner, at: SIMD2(side > 0 ? box.left + box.taper + box.corner : box.right - box.taper - box.corner, box.bottom - box.corner), up: -1)
            if hasLid { list += arc(side, radius: box.dome, at: SIMD2(side > 0 ? box.left + box.dome : box.right - box.dome, box.top + box.dome), up: 1) }
        }
        if hasLid { list.append(RetroPlane(normal: SIMD2(0, 1), offset: box.top)) }
        return list
    }

    /// Un coin arrondi, en facettes.
    private static func arc(_ side: Double, radius: Double, at center: SIMD2<Double>, up: Double) -> [RetroPlane] {
        if radius <= 0 { return [] }
        let count: Int = radius > 70 ? 6 : 3
        return (1...count).map { (k: Int) -> RetroPlane in
            let angle: Double = Double(k) * Double.pi / 2 / Double(count + 1)
            let n: SIMD2<Double> = SIMD2(side * cos(angle), up * sin(angle))
            return RetroPlane(normal: n, offset: (n * center).sum() - radius)
        }
    }
}

struct RetroBody {
    let shape: RetroShape
    var position: SIMD2<Double>
    var angle: Double
    var size: Double
    var velocity: SIMD2<Double> = .zero
    var spin: Double = 0
    /// Inverses de la masse et de l'inertie.
    fileprivate let light: Double
    fileprivate let loose: Double

    init(shape: RetroShape, position: SIMD2<Double>, angle: Double, size: Double) {
        self.shape = shape
        self.position = position
        self.angle = angle
        self.size = size
        let mass: Double = shape.area * size * size / 1000
        // Inertie d'une pièce de demi-taille 1, rapportée à sa masse.
        let inertia: Double = shape == .disc ? 0.5 : shape == .square ? 2.0 / 3 : 0.4798
        light = 1 / mass
        loose = 1 / (mass * inertia * size * size)
    }
}

/// Un petit moteur de chute : carrés, ronds et triangles qui se cognent, s'empilent et se posent. Aucun hasard : même départ, même tas.
final class RetroWorld {
    private struct Contact {
        let a: Int
        /// -1 pour un mur.
        let b: Int
        /// De b vers a.
        let normal: SIMD2<Double>
        let distance: Double
        let point: SIMD2<Double>
        let key: Int
        var armA: SIMD2<Double> = .zero
        var armB: SIMD2<Double> = .zero
        var massN: Double = 0
        var massT: Double = 0
        var push: Double = 0
        var bounce: Double = 0
        var impulseN: Double = 0
        var impulseT: Double = 0
    }

    var bodies: [RetroBody]
    var planes: [RetroPlane]
    var gravity: SIMD2<Double> = SIMD2(0, 1800)
    /// Le choc le plus fort du dernier pas, en points par seconde.
    private(set) var knock: Double = 0
    /// Le plus grand enfoncement vu au dernier pas.
    private(set) var press: Double = 0

    /// Contact dès qu'il reste moins d'un point entre deux pièces.
    private static let margin: Double = 1
    private static let friction: Double = 0.45
    private static let unitCorners: [[SIMD2<Double>]] = RetroShape.allCases.map { $0.corners }
    private static let unitNormals: [[SIMD2<Double>]] = RetroShape.allCases.map { (shape: RetroShape) -> [SIMD2<Double>] in
        let v: [SIMD2<Double>] = shape.corners
        return v.indices.map { (i: Int) -> SIMD2<Double> in
            let d: SIMD2<Double> = v[(i + 1) % v.count] - v[i]
            let l: Double = (d * d).sum().squareRoot()
            return SIMD2(d.y / l, -d.x / l)
        }
    }

    /// Quatre places par pièce : ses coins et ses normales sur l'écran.
    private var corners: [SIMD2<Double>]
    private var normals: [SIMD2<Double>]
    private var reach: [Double]
    private var order: [Int]
    private var contacts: [Contact] = []
    private var memory: [Int: (n: Double, t: Double)] = [:]

    init(bodies: [RetroBody], planes: [RetroPlane]) {
        self.bodies = bodies
        self.planes = planes
        corners = Array(repeating: .zero, count: bodies.count * 4)
        normals = Array(repeating: .zero, count: bodies.count * 4)
        reach = Array(repeating: 0, count: bodies.count)
        order = Array(bodies.indices)
    }

    /// Quatre petits pas valent mieux qu'un grand : le tas ne tremble pas.
    func step(_ seconds: Double) {
        knock = 0
        for _ in 0..<4 { substep(seconds / 4) }
        press = -min(0, contacts.min(by: { $0.distance < $1.distance })?.distance ?? 0)
    }

    /// Le plus grand enfoncement d'une pièce dans une autre ou dans un mur.
    var deepest: Double {
        place()
        findContacts()
        return -min(0, contacts.map { $0.distance }.min() ?? 0)
    }

    private static func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { return a.x * b.x + a.y * b.y }
    private static func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { return a.x * b.y - a.y * b.x }

    private func count(_ i: Int) -> Int {
        switch bodies[i].shape {
        case .square: return 4
        case .disc: return 0
        case .triangle: return 3
        }
    }

    private func place() {
        for i in bodies.indices {
            let body: RetroBody = bodies[i]
            if body.shape == .disc {
                reach[i] = body.size
                continue
            }
            let c: Double = cos(body.angle)
            let s: Double = sin(body.angle)
            let shape: Int = body.shape.rawValue
            for k in 0..<count(i) {
                let p: SIMD2<Double> = RetroWorld.unitCorners[shape][k] * body.size
                let n: SIMD2<Double> = RetroWorld.unitNormals[shape][k]
                corners[i * 4 + k] = body.position + SIMD2(c * p.x - s * p.y, s * p.x + c * p.y)
                normals[i * 4 + k] = SIMD2(c * n.x - s * n.y, s * n.x + c * n.y)
            }
            reach[i] = body.size * (body.shape == .square ? 1.4143 : 1.3911)
        }
    }

    // MARK: Contacts

    private func findContacts() {
        contacts.removeAll(keepingCapacity: true)
        for i in bodies.indices {
            let n: Int = count(i)
            for (k, plane) in planes.enumerated() {
                let key: Int = ((i << 12) | (4000 + k)) << 6
                if n == 0 {
                    let d: Double = RetroWorld.dot(plane.normal, bodies[i].position) - plane.offset - bodies[i].size
                    if d < RetroWorld.margin {
                        contacts.append(Contact(a: i, b: -1, normal: plane.normal, distance: d, point: bodies[i].position - plane.normal * bodies[i].size, key: key))
                    }
                }
                for c in 0..<n {
                    let p: SIMD2<Double> = corners[i * 4 + c]
                    let d: Double = RetroWorld.dot(plane.normal, p) - plane.offset
                    if d < RetroWorld.margin { contacts.append(Contact(a: i, b: -1, normal: plane.normal, distance: d, point: p, key: key | c)) }
                }
            }
        }
        // Presque déjà dans l'ordre d'une fois sur l'autre : un tri par insertion suffit.
        for i in 1..<max(1, order.count) {
            let item: Int = order[i]
            let left: Double = bodies[item].position.x - reach[item]
            var k: Int = i - 1
            while k >= 0 && bodies[order[k]].position.x - reach[order[k]] > left {
                order[k + 1] = order[k]
                k -= 1
            }
            order[k + 1] = item
        }
        for i in order.indices {
            let first: Int = order[i]
            let edge: Double = bodies[first].position.x + reach[first] + RetroWorld.margin
            for k in (i + 1)..<max(i + 1, order.count) {
                let second: Int = order[k]
                if bodies[second].position.x - reach[second] >= edge { break }
                if abs(bodies[first].position.y - bodies[second].position.y) > reach[first] + reach[second] + RetroWorld.margin { continue }
                pair(min(first, second), max(first, second))
            }
        }
    }

    private func pair(_ a: Int, _ b: Int) {
        let key: Int = ((a << 12) | b) << 6
        let countA: Int = count(a)
        let countB: Int = count(b)
        if countA == 0 && countB == 0 {
            let d: SIMD2<Double> = bodies[a].position - bodies[b].position
            let l: Double = max(1e-6, RetroWorld.dot(d, d).squareRoot())
            let gap: Double = l - bodies[a].size - bodies[b].size
            if gap < RetroWorld.margin {
                contacts.append(Contact(a: a, b: b, normal: d / l, distance: gap, point: bodies[b].position + d / l * bodies[b].size, key: key))
            }
        } else if countA == 0 {
            round(a, against: b, isFirst: true, a: a, b: b, key: key)
        } else if countB == 0 {
            round(b, against: a, isFirst: false, a: a, b: b, key: key)
        } else {
            straight(a, b, key: key)
        }
    }

    /// Un rond contre une pièce à coins.
    private func round(_ disc: Int, against other: Int, isFirst: Bool, a: Int, b: Int, key: Int) {
        let center: SIMD2<Double> = bodies[disc].position
        let radius: Double = bodies[disc].size
        let n: Int = count(other)
        var best: Double = -.infinity
        var side: Int = 0
        for k in 0..<n {
            let d: Double = RetroWorld.dot(normals[other * 4 + k], center - corners[other * 4 + k]) - radius
            if d > best {
                best = d
                side = k
            }
        }
        if best > RetroWorld.margin { return }
        let p: SIMD2<Double> = corners[other * 4 + side]
        let q: SIMD2<Double> = corners[other * 4 + (side + 1) % n]
        let edge: SIMD2<Double> = q - p
        let t: Double = RetroWorld.dot(center - p, edge) / RetroWorld.dot(edge, edge)
        var normal: SIMD2<Double> = normals[other * 4 + side]
        var distance: Double = best
        var point: SIMD2<Double> = p + edge * t
        if t <= 0 || t >= 1 {
            point = t <= 0 ? p : q
            let d: SIMD2<Double> = center - point
            let l: Double = max(1e-6, RetroWorld.dot(d, d).squareRoot())
            distance = l - radius
            if distance > RetroWorld.margin { return }
            normal = d / l
        }
        contacts.append(Contact(a: a, b: b, normal: isFirst ? normal : -normal, distance: distance, point: point, key: key))
    }

    /// Le côté qui sépare le mieux `one` de `two`.
    private func separation(_ one: Int, _ two: Int) -> (distance: Double, side: Int) {
        var best: (distance: Double, side: Int) = (-.infinity, 0)
        for k in 0..<count(one) {
            let n: SIMD2<Double> = normals[one * 4 + k]
            let p: SIMD2<Double> = corners[one * 4 + k]
            var low: Double = .infinity
            for m in 0..<count(two) { low = min(low, RetroWorld.dot(n, corners[two * 4 + m] - p)) }
            if low > best.distance { best = (low, k) }
        }
        return best
    }

    /// Deux pièces à coins : le côté de l'une coupe celui de l'autre, un ou deux points se touchent.
    private func straight(_ a: Int, _ b: Int, key: Int) {
        let one: (distance: Double, side: Int) = separation(a, b)
        if one.distance > RetroWorld.margin { return }
        let two: (distance: Double, side: Int) = separation(b, a)
        if two.distance > RetroWorld.margin { return }
        let isFlipped: Bool = two.distance > one.distance + 0.05
        let base: Int = isFlipped ? b : a
        let other: Int = isFlipped ? a : b
        let side: Int = isFlipped ? two.side : one.side
        let normal: SIMD2<Double> = normals[base * 4 + side]
        let p: SIMD2<Double> = corners[base * 4 + side]
        let q: SIMD2<Double> = corners[base * 4 + (side + 1) % count(base)]
        var facing: Int = 0
        var low: Double = .infinity
        for k in 0..<count(other) {
            let d: Double = RetroWorld.dot(normals[other * 4 + k], normal)
            if d < low {
                low = d
                facing = k
            }
        }
        var u: SIMD2<Double> = corners[other * 4 + facing]
        var v: SIMD2<Double> = corners[other * 4 + (facing + 1) % count(other)]
        let edge: SIMD2<Double> = q - p
        let along: SIMD2<Double> = edge / max(1e-9, RetroWorld.dot(edge, edge).squareRoot())
        // On garde la partie du côté d'en face qui est au-dessus de celui-ci.
        for (way, limit) in [(-along, -RetroWorld.dot(along, p)), (along, RetroWorld.dot(along, q))] {
            let du: Double = RetroWorld.dot(way, u) - limit
            let dv: Double = RetroWorld.dot(way, v) - limit
            if du > 0 && dv > 0 { return }
            if du > 0 { u += (v - u) * (du / (du - dv)) } else if dv > 0 { v += (u - v) * (dv / (dv - du)) }
        }
        let mark: Int = key | (isFlipped ? 32 : 0) | (side << 3) | (facing << 1)
        for (k, point) in [u, v].enumerated() {
            let d: Double = RetroWorld.dot(normal, point - p)
            if d < RetroWorld.margin {
                contacts.append(Contact(a: a, b: b, normal: isFlipped ? normal : -normal, distance: d, point: point, key: mark | k))
            }
        }
    }

    // MARK: Un pas

    private func substep(_ dt: Double) {
        for i in bodies.indices {
            bodies[i].velocity = (bodies[i].velocity + gravity * dt) * 0.9985
            bodies[i].spin *= 0.997
        }
        place()
        findContacts()
        for i in contacts.indices { prepare(i, dt) }
        for _ in 0..<6 {
            for i in contacts.indices { solve(i) }
        }
        memory.removeAll(keepingCapacity: true)
        for c in contacts { memory[c.key] = (c.impulseN, c.impulseT) }
        for i in bodies.indices {
            bodies[i].position += bodies[i].velocity * dt
            bodies[i].angle += bodies[i].spin * dt
        }
    }

    private func prepare(_ i: Int, _ dt: Double) {
        var c: Contact = contacts[i]
        c.armA = c.point - bodies[c.a].position
        let tangent: SIMD2<Double> = SIMD2(-c.normal.y, c.normal.x)
        func weight(_ way: SIMD2<Double>) -> Double {
            let a: Double = RetroWorld.cross(c.armA, way)
            var sum: Double = bodies[c.a].light + bodies[c.a].loose * a * a
            if c.b >= 0 {
                let b: Double = RetroWorld.cross(c.armB, way)
                sum += bodies[c.b].light + bodies[c.b].loose * b * b
            }
            return 1 / sum
        }
        if c.b >= 0 { c.armB = c.point - bodies[c.b].position }
        c.massN = weight(c.normal)
        c.massT = weight(tangent)
        let closing: Double = RetroWorld.dot(relative(c), c.normal)
        c.push = c.distance > 0 ? c.distance / dt : max(-90, 0.08 * min(0, c.distance + 0.3) / dt)
        if let old = memory[c.key] {
            c.impulseN = old.n * 0.9
            c.impulseT = old.t * 0.9
            apply(c, c.impulseN, c.impulseT)
        } else if closing < -120 {
            c.bounce = -0.25 * closing
            knock = max(knock, -closing)
        }
        contacts[i] = c
    }

    private func solve(_ i: Int) {
        let c: Contact = contacts[i]
        let before: Double = c.impulseN
        let n: Double = max(0, before - c.massN * (RetroWorld.dot(relative(c), c.normal) + c.push - c.bounce))
        apply(c, n - before, 0)
        let slide: Double = RetroWorld.dot(relative(c), SIMD2(-c.normal.y, c.normal.x))
        let limit: Double = RetroWorld.friction * n
        let t: Double = max(-limit, min(limit, c.impulseT - c.massT * slide))
        apply(c, 0, t - c.impulseT)
        contacts[i].impulseN = n
        contacts[i].impulseT = t
    }

    private func relative(_ c: Contact) -> SIMD2<Double> {
        let a: RetroBody = bodies[c.a]
        var v: SIMD2<Double> = a.velocity + SIMD2(-a.spin * c.armA.y, a.spin * c.armA.x)
        if c.b >= 0 {
            let b: RetroBody = bodies[c.b]
            v -= b.velocity + SIMD2(-b.spin * c.armB.y, b.spin * c.armB.x)
        }
        return v
    }

    private func apply(_ c: Contact, _ n: Double, _ t: Double) {
        let impulse: SIMD2<Double> = c.normal * n + SIMD2(-c.normal.y, c.normal.x) * t
        bodies[c.a].velocity += impulse * bodies[c.a].light
        bodies[c.a].spin += bodies[c.a].loose * RetroWorld.cross(c.armA, impulse)
        if c.b >= 0 {
            bodies[c.b].velocity -= impulse * bodies[c.b].light
            bodies[c.b].spin -= bodies[c.b].loose * RetroWorld.cross(c.armB, impulse)
        }
    }
}
