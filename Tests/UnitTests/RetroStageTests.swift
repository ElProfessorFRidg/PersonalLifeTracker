import XCTest
@testable import PersonalLifeTracker

/// Les pièces qui tombent, s'empilent et changent de place d'une page à l'autre.
final class RetroStageTests: XCTestCase {
    private let zone: RetroZone = RetroZone(width: 390, top: 250, bottom: 700, floor: 844)

    private func run(_ stage: RetroStage, _ seconds: Double) {
        for _ in 0..<Int(seconds * 60) { stage.step(1.0 / 60) }
    }

    private func world(_ stage: RetroStage, _ box: RetroBox, hasLid: Bool) -> RetroWorld {
        return RetroWorld(bodies: stage.pieces.map { RetroBody(shape: $0.shape, position: SIMD2($0.x, $0.y), angle: $0.angle, size: $0.r) },
                          planes: RetroPlane.planes(box, hasLid: hasLid))
    }

    /// Soixante-huit pièces tombent : elles s'arrêtent, sans entrer l'une dans l'autre ni sortir de l'écran.
    func testThePileComesToRest() throws {
        let scene: RetroScene = RetroPlan.scene(.pile(.work, 68, isGold: false), in: zone)
        let stage: RetroStage = RetroStage()
        stage.show(scene)
        run(stage, 6)
        XCTAssertEqual(stage.pieces.count, 68)
        for p in stage.pieces {
            XCTAssertLessThan((p.vx * p.vx + p.vy * p.vy).squareRoot(), 12)
            XCTAssertTrue(p.x > 0 && p.x < 390 && p.y < 844 && p.y > zone.top - 20, "\(p.x) \(p.y)")
        }
        XCTAssertLessThan(world(stage, try XCTUnwrap(scene.box), hasLid: false).deepest, 1.5)
    }

    /// Le compte est juste, et tout tient sous le couvercle.
    func testEverythingEndsInTheJar() throws {
        for (work, study) in [(68, 37), (9, 0), (0, 40), (110, 10)] {
            let list: [RetroStack] = [RetroStack(.work, work), RetroStack(.education, study)].filter { $0.count > 0 }
            let scene: RetroScene = RetroPlan.scene(.jar(list), in: RetroZone(width: 390, top: 110, bottom: 690, floor: 844))
            let stage: RetroStage = RetroStage.settled(scene)
            let box: RetroBox = try XCTUnwrap(scene.box)
            XCTAssertEqual(stage.pieces.filter { $0.activity == .work }.count, work)
            XCTAssertEqual(stage.pieces.filter { $0.activity == .education }.count, study)
            for p in stage.pieces {
                XCTAssertTrue(p.x > box.left && p.x < box.right && p.y > box.top && p.y < box.bottom, "\(work) + \(study) : \(p.x) \(p.y) \(box)")
            }
            XCTAssertLessThan(world(stage, box, hasLid: true).deepest, 2.5, "\(work) + \(study)")
        }
    }

    /// D'une page à l'autre, ce sont les mêmes pièces : elles partent de là où elles étaient, et les autres quittent l'écran.
    func testTheSamePiecesGoFromPageToPage() {
        let stage: RetroStage = RetroStage()
        stage.show(RetroPlan.scene(.queue(.work, 10), in: zone))
        run(stage, 3)
        let before: [Double] = stage.pieces.map { $0.x }
        stage.show(RetroPlan.scene(.queue(.work, 6), in: zone))
        XCTAssertEqual(stage.pieces.map { $0.x }, Array(before.prefix(6)))
        XCTAssertEqual(stage.leaving.count, 4)
        run(stage, 3)
        XCTAssertEqual(stage.leaving.count, 0)
        for p in stage.pieces {
            XCTAssertEqual(p.x, p.goal.x, accuracy: 0.2)
            XCTAssertEqual(p.y, p.goal.y, accuracy: 0.2)
            XCTAssertEqual(p.ghost, 1, accuracy: 0.01)
        }
    }

    func testTheRiddleStartsWithNewPieces() {
        let stage: RetroStage = RetroStage()
        stage.show(RetroPlan.scene(.queue(.work, 10), in: zone))
        run(stage, 2)
        stage.show(RetroPlan.scene(.crowd(.work, 30), in: zone))
        XCTAssertEqual(stage.leaving.count, 10)
        XCTAssertEqual(stage.pieces.count, 16)
        run(stage, 4)
        let floor: Double = stage.pieces.map { $0.y }.min() ?? 0
        stage.cheer()
        run(stage, 0.25)
        XCTAssertLessThan(stage.pieces.map { $0.y }.min() ?? 0, floor - 40, "une bonne réponse les fait sauter")
        XCTAssertEqual(stage.pieces.first?.mood, .happy)
    }

    /// Même page, même tas : rien n'est tiré au sort.
    func testNothingIsRandom() {
        let scene: RetroScene = RetroPlan.scene(.crowd(.work, 16), in: zone)
        let first: [Double] = RetroStage.settled(scene).pieces.flatMap { [$0.x, $0.y, $0.angle] }
        XCTAssertEqual(first, RetroStage.settled(scene).pieces.flatMap { [$0.x, $0.y, $0.angle] })
        XCTAssertGreaterThan(Set(first).count, 30)
    }

    func testThePileFollowsTheTiltAndTheFinger() {
        let scene: RetroScene = RetroPlan.scene(.crowd(.work, 5), in: zone)
        func middle(_ change: (RetroStage) -> Void) -> Double {
            let stage: RetroStage = RetroStage()
            stage.show(scene)
            run(stage, 3)
            change(stage)
            run(stage, 1.5)
            return stage.pieces.reduce(0) { $0 + $1.x } / 5
        }
        let still: Double = middle { _ in }
        XCTAssertGreaterThan(middle { $0.down = SIMD2(0.7, 0.7) }, still + 20)
        XCTAssertNotEqual(middle { $0.finger = SIMD2(still - 40, 690) }, still, accuracy: 3)
    }

    /// La place change quand la taille du texte change : les pièces glissent, elles ne repartent pas de zéro.
    func testANewPlaceKeepsThePieces() {
        let stage: RetroStage = RetroStage()
        stage.show(RetroPlan.scene(.sleepers(.work, 9), in: zone))
        run(stage, 2)
        let before: [Double] = stage.pieces.map { $0.y }
        stage.adjust(RetroPlan.scene(.sleepers(.work, 9), in: RetroZone(width: 390, top: 250, bottom: 640, floor: 844)))
        XCTAssertEqual(stage.pieces.map { $0.y }, before)
        XCTAssertEqual(stage.leaving.count, 0)
        run(stage, 2)
        XCTAssertEqual(stage.pieces.first?.y ?? 0, before[0] - 60, accuracy: 0.5)
    }

    /// Toutes les pages d'une année à la suite, sans jamais perdre une pièce ni en laisser une hors de l'écran.
    func testAWholeYearPlaysThrough() throws {
        let retro: Retro = try XCTUnwrap(RetroSample.year(TestCalendar.utc))
        let stage: RetroStage = RetroStage()
        for page in retro.pages {
            let scene: RetroScene = RetroPlan.scene(page.art, in: zone)
            stage.show(scene)
            // Les grands tas ont leurs propres essais : ici, le passage d'une page à l'autre.
            run(stage, scene.box == nil ? 2.5 : 0.7)
            XCTAssertEqual(stage.pieces.count, scene.poses.count, page.id)
            for p in stage.pieces {
                XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.x > -20 && p.x < 410 && p.y < 860, "\(page.id) : \(p.x) \(p.y)")
                if scene.box == nil { XCTAssertEqual(p.y, p.goal.y, accuracy: 1, page.id) }
            }
        }
        XCTAssertEqual(retro.pages.count, 14)
    }
}
