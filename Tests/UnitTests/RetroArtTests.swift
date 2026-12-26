import XCTest
@testable import PersonalLifeTracker

/// Le rangement des pièces : lisible, dans le cadre, et fidèle aux chiffres.
final class RetroArtTests: XCTestCase {
    /// Les places laissées par les textes : écran moyen, petit écran, page chargée.
    private let zones: [RetroZone] = [RetroZone(width: 390, top: 250, bottom: 700, floor: 844), RetroZone(width: 375, top: 230, bottom: 560, floor: 667),
                                      RetroZone(width: 320, top: 200, bottom: 340, floor: 568), RetroZone(width: 430, top: 260, bottom: 860, floor: 932)]
    private let arts: [RetroArt] = [
        .columns([[RetroStack(.work, 68)], [RetroStack(.education, 37)], [RetroStack(.shopping, 2)]], peak: nil, unfinished: nil, isLeading: true),
        .columns([5, 4, 6, 5, 6, 8, 10, 6, 6, 5, 4, 3].map { [RetroStack(.work, $0)] }, peak: 6, unfinished: 11, isLeading: false),
        .lines([[], [RetroStack(.work, 3), RetroStack(.education, 4)], [RetroStack(.work, 17)], [], [RetroStack(.work, 9)], [RetroStack(.work, 22)], [RetroStack(.work, 20)]],
               names: ["lun", "mar", "mer", "jeu", "ven", "sam", "dim"], peak: 5),
        .crate(done: 16, target: 12), .crate(done: 5, target: 12), .crate(done: 3, target: 1), .crate(done: 48, target: 35),
        .houses([[RetroStack(.work, 56)], [RetroStack(.education, 37)], [RetroStack(.work, 12), RetroStack(.education, 1)], [RetroStack(.work, 1)]]),
        .houses([[RetroStack(.work, 1)]]), .pairs(35), .pairs(2), .pairs(60), .tower([RetroStack(.education, 4.0), RetroStack(.work, 8.47)]), .tower([RetroStack(.work, 0.5)]),
        .sleepers(.work, 16), .sleepers(.work, 4), .sleepers(.work, 200), .evening(.work, 22, isMorning: false), .evening(.work, 60, isMorning: true), .queue(.work, 12),
        .dial(.work, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 160, 190, 190, 185, 150, 110, 80, 40, 14, 0, 0], peak: 14), .dial(.work, Array(repeating: 60, count: 24), peak: 3)]

    func testEveryPageIsReadable() {
        for look in RetroLook.all {
            XCTAssertGreaterThanOrEqual(RetroLook.contrast(look.background, look.ink), 4.5, String(look.background, radix: 16))
            XCTAssertGreaterThanOrEqual(RetroLook.contrast(look.soft, look.ink), 4.5, String(look.soft, radix: 16))
        }
        XCTAssertEqual(RetroLook.contrast(0x000000, 0xFFFFFF), 21, accuracy: 0.01)
    }

    // MARK: Compter

    /// Une pièce vaut une heure jusqu'à 120, puis la plus petite valeur qui les garde toutes visibles.
    func testTheUnitKeepsPiecesCountable() {
        XCTAssertEqual(RetroCount.unit([9 * 60]), 1)
        XCTAssertEqual(RetroCount.unit([80 * 60, 40 * 60]), 1)
        XCTAssertEqual(RetroCount.unit([80 * 60, 41 * 60]), 2)
        // 1 027 h, 560 h et 31 h : 68 + 37 + 2 pièces de 15 h.
        XCTAssertEqual(RetroCount.unit([1027 * 60, 560 * 60, 31 * 60]), 15)
        XCTAssertEqual([1027, 560, 31].map { RetroCount.pieces($0 * 60, unit: 15) }, [68, 37, 2])
        XCTAssertEqual(RetroCount.pieces(20, unit: 15), 1)
        XCTAssertEqual(RetroCount.pieces(0, unit: 15), 0)
    }

    /// Le total des colonnes est toujours celui de la période, et un mois travaillé n'est jamais vide.
    func testSplittingNeverLosesAPiece() {
        XCTAssertEqual(RetroCount.split([32 * 60, 10 * 60], total: 42), [32, 10])
        XCTAssertEqual(RetroCount.split([100, 0, 100, 100], total: 10), [4, 0, 3, 3])
        XCTAssertEqual(RetroCount.split([1000, 1, 0], total: 5), [4, 1, 0])
        XCTAssertEqual(RetroCount.split([], total: 5), [])
        XCTAssertEqual(RetroCount.split([0, 0], total: 5), [0, 0])
        for total in 12...120 {
            let list: [Int] = RetroCount.split([74, 68, 92, 71, 88, 120, 151, 86, 93, 73, 70, 41], total: total)
            XCTAssertEqual(list.reduce(0, +), total)
            XCTAssertGreaterThan(list.min() ?? 0, 0)
        }
    }

    func testTooManyEveningsShareAPiece() {
        XCTAssertEqual([1, 60, 61, 120, 121, 365].map { RetroCount.group($0) }, [1, 1, 2, 2, 5, 10])
    }

    // MARK: Tenir dans la page

    /// Aucune pièce sur un texte, ni hors de l'écran, ni sur une autre.
    func testEverythingFitsBetweenTheTexts() {
        for zone in zones {
            for art in arts {
                let poses: [RetroPose] = RetroPlan.scene(art, in: zone).poses
                XCTAssertFalse(poses.isEmpty, "\(art)")
                for p in poses {
                    XCTAssertGreaterThan(p.r, 1.5, "\(art)")
                    XCTAssertTrue(p.x - p.r >= 0 && p.x + p.r <= zone.width, "\(art) \(p)")
                    XCTAssertTrue(p.y - p.r >= zone.top - 1 && p.y + p.r <= zone.bottom + 1, "\(art) \(p) \(zone)")
                }
                for (i, a) in poses.enumerated() {
                    for b in poses[(i + 1)...] {
                        let isApart: Bool = max(abs(a.x - b.x), abs(a.y - b.y)) >= (a.r + b.r) * 0.8
                        if !isApart { return XCTFail("\(art) : deux pièces l'une sur l'autre, \(a) et \(b)") }
                    }
                }
            }
        }
    }

    func testAnEmptyPageDoesNotCrash() {
        for art in [RetroArt.columns([], peak: nil, unfinished: nil, isLeading: true), .lines([[], []], names: [], peak: nil), .houses([]), .tower([]), .jar([]),
                    .crate(done: 0, target: 0), .pairs(0), .dial(.work, [], peak: 0), .opening([]), .pile(.work, 0, isGold: false), .queue(.work, 0)] {
            for p in RetroPlan.scene(art, in: zones[0]).poses { XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.r.isFinite, "\(art)") }
        }
    }

    // MARK: Fidèle aux chiffres

    func testTheHighestColumnIsTheBiggestMonth() {
        let scene: RetroScene = RetroPlan.scene(arts[1], in: zones[0])
        XCTAssertEqual(scene.poses.count, 68)
        let highest: RetroPose? = scene.poses.min(by: { $0.y < $1.y })
        XCTAssertEqual(highest?.mood, .happy)
        // Juillet est la septième des douze colonnes.
        let width: Double = (390 - 48) / 12
        XCTAssertEqual(Int(((highest?.x ?? 0) - 24) / width), 6)
        XCTAssertEqual(scene.poses.filter { $0.isPale }.count, 3)
    }

    func testEachDayKeepsItsOwnLine() {
        let scene: RetroScene = RetroPlan.scene(arts[2], in: zones[0])
        let tall: Double = zones[0].height / 7
        let counts: [Int] = (0..<7).map { (day: Int) -> Int in scene.poses.filter { Int(($0.y - zones[0].top) / tall) == day }.count }
        XCTAssertEqual(counts, [0, 7, 17, 0, 9, 22, 20])
        XCTAssertEqual(scene.props.count, 7)
    }

    /// 16 h faites pour 12 h au contrat : quatre pièces dépassent de la caisse. 5 h : sept places vides dedans.
    func testTheCrateHoldsTheContract() {
        for (done, target, over, missing) in [(16, 12, 4, 0), (5, 12, 0, 7), (12, 12, 0, 0)] {
            let scene: RetroScene = RetroPlan.scene(.crate(done: done, target: target), in: zones[0])
            guard case .crate(let x, let y, let width, let height)? = scene.props.first else { return XCTFail("pas de caisse") }
            XCTAssertEqual(scene.poses.filter { $0.isGhost }.count, missing)
            XCTAssertEqual(scene.poses.filter { $0.mood == .happy }.count, over)
            let inside: [RetroPose] = scene.poses.filter { $0.x > x && $0.x < x + width && $0.y > y && $0.y < y + height }
            XCTAssertEqual(inside.count, max(done, target) - over)
        }
    }

    func testEveryPieceIsInItsHouse() {
        let scene: RetroScene = RetroPlan.scene(.houses([[RetroStack(.work, 56)], [RetroStack(.education, 37)], [RetroStack(.work, 12)]]), in: zones[0])
        let inside: [Int] = scene.props.map { (prop: RetroProp) -> Int in
            guard case .house(let x, let y, let width, let height, _) = prop else { return 0 }
            return scene.poses.filter { $0.x - $0.r >= x && $0.x + $0.r <= x + width && $0.y - $0.r >= y && $0.y + $0.r <= y + height }.count
        }
        XCTAssertEqual(inside, [56, 37, 12])
    }

    /// Midi en haut, 18 h à droite, et l'heure de pointe est la plus grosse.
    func testTheDialReadsLikeTheHomeOne() {
        let scene: RetroScene = RetroPlan.scene(.dial(.work, (0..<24).map { $0 >= 12 && $0 <= 18 ? 60 : 0 }, peak: 14), in: zones[0])
        XCTAssertEqual(scene.poses.count, 7)
        XCTAssertEqual(scene.poses.first?.x ?? 0, 195, accuracy: 0.001)
        XCTAssertEqual(scene.poses.last?.y ?? 0, 475, accuracy: 0.001)
        XCTAssertEqual(scene.poses.indices.max(by: { scene.poses[$0].r < scene.poses[$1].r }), 2)
    }

    /// 4 h de cours puis 8 h 30 de taf : douze pièces entières et une demie, dans l'ordre de la journée.
    func testTheRecordDayIsStackedHourByHour() {
        let poses: [RetroPose] = RetroPlan.scene(.tower([RetroStack(.education, 4), RetroStack(.work, 8.5)]), in: zones[0]).poses
        XCTAssertEqual(poses.count, 13)
        XCTAssertEqual(poses.prefix(4).filter { $0.activity == .education }.count, 4)
        XCTAssertEqual(poses.last.map { $0.r / poses[0].r } ?? 0, 0.5, accuracy: 0.001)
        for (below, above) in zip(poses, poses.dropFirst()) { XCTAssertEqual(below.y - below.r * RetroPlan.gap, above.y + above.r * RetroPlan.gap, accuracy: 0.001) }
    }
}
