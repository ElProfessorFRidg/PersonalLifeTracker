import XCTest
@testable import PersonalLifeTracker

/// Un univers par mois : tous différents, lisibles, et le compte est toujours juste dedans.
final class RetroThemeTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc
    private let months: [RetroTheme] = RetroTheme.allCases.filter { $0 != .bocal && $0 != .valise }

    func testEachMonthHasItsOwnWorld() throws {
        for month in 1...12 {
            let retro: Retro = try XCTUnwrap(RetroSample.month(month, calendar), "\(month)")
            XCTAssertEqual(retro.theme.rawValue, month)
            XCTAssertTrue(retro.pages[0].text.contains(retro.theme.promise))
        }
        XCTAssertEqual(try XCTUnwrap(RetroSample.year(calendar)).theme, .bocal)
        XCTAssertEqual(RetroTheme.aout.name, "Août")
    }

    /// Du lundi 30 novembre au dimanche 6 décembre 2026 : le jeudi est en décembre.
    func testAWeekFollowsItsThursday() {
        for (day, theme) in [(30, RetroTheme.decembre), (23, .novembre)] {
            let week: DateInterval = FactPeriods.week(makeDate(calendar, 2026, 11, day, 12, 0), calendar: calendar)
            XCTAssertEqual(RetroTheme.of(.week, week, calendar: calendar), theme)
        }
    }

    /// Pas seulement une autre couleur : le récipient, les mots et le papier changent chaque fois.
    func testNoTwoMonthsLookAlike() {
        let all: [RetroTheme] = RetroTheme.allCases
        XCTAssertEqual(Set(all.map { $0.promise }).count, 14)
        XCTAssertEqual(Set(all.map { $0.keep }).count, 14)
        XCTAssertEqual(Set(all.map { $0.cover.background }).count, 14)
        XCTAssertEqual(Set(all.map { "\($0.vessel)" }).count, 14)
    }

    func testEveryPaperIsReadable() {
        for theme in months + [.valise] {
            for look in theme.looks {
                XCTAssertGreaterThanOrEqual(RetroLook.contrast(look.background, look.ink), 4.5, "\(theme) \(String(look.background, radix: 16))")
                // Le récipient et les maisons n'ont pas de texte ; le reste, si.
                if look != theme.jarLook { XCTAssertGreaterThanOrEqual(RetroLook.contrast(look.soft, look.ink), 4.5, "\(theme) \(String(look.soft, radix: 16))") }
            }
        }
    }

    func testTwoPagesInARowChangePaper() throws {
        for month in 1...12 {
            let pages: [RetroPage] = try XCTUnwrap(RetroSample.month(month, calendar)).pages
            for (a, b) in zip(pages, pages.dropFirst()) { XCTAssertNotEqual(a.look.background, b.look.background, "\(month) : \(a.id) puis \(b.id)") }
        }
    }

    /// Rien ne manque et rien ne dépasse, quelle que soit la forme du récipient.
    func testEverythingFitsInEachVessel() throws {
        let zone: RetroZone = RetroZone(width: 390, top: 110, bottom: 690, floor: 844, screen: 844)
        for theme in months + [.valise] {
            for (work, study) in [(40, 30), (4, 0)] {
                let list: [RetroStack] = [RetroStack(.work, work), RetroStack(.education, study)].filter { $0.count > 0 }
                let scene: RetroScene = RetroPlan.scene(.jar(list), in: zone, theme: theme)
                guard case .jar(let frame)? = scene.props.first else { return XCTFail("\(theme)") }
                let stage: RetroStage = RetroStage.settled(scene, theme: theme)
                XCTAssertEqual(stage.pieces.count, work + study, "\(theme)")
                XCTAssertTrue(frame.x >= 0 && frame.x + frame.width <= 390, "\(theme)")
                let out: Int = stage.pieces.filter { $0.x < frame.x || $0.x > frame.x + frame.width || $0.y < frame.y - 2 || $0.y > frame.y + frame.height }.count
                XCTAssertEqual(out, 0, "\(theme) : \(work) + \(study)")
                if let box = scene.box {
                    let world: RetroWorld = RetroWorld(bodies: stage.pieces.map { RetroBody(shape: $0.shape, position: SIMD2($0.x, $0.y), angle: $0.angle, size: $0.r) },
                                                       planes: RetroPlane.planes(box, hasLid: true))
                    XCTAssertLessThan(world.deepest, 2.5, "\(theme) : \(work) + \(study)")
                }
            }
        }
    }

    /// En juin, les ballons montent : ils arrivent d'en bas et finissent en haut.
    func testBalloonsRise() {
        let zone: RetroZone = RetroZone(width: 390, top: 100, bottom: 560, floor: 844, screen: 844)
        let stage: RetroStage = RetroStage(theme: .juin)
        stage.show(RetroPlan.scene(.pile(.work, 30, isGold: false), in: zone, theme: .juin))
        XCTAssertGreaterThan(stage.pieces.map { stage.seen($0).y }.min() ?? 0, 844)
        for _ in 0..<360 { stage.step(1.0 / 60) }
        XCTAssertLessThan(stage.pieces.map { stage.seen($0).y }.max() ?? 999, 560)
        XCTAssertGreaterThan(stage.pieces.map { stage.seen($0).y }.min() ?? 0, 0)
    }

    /// Un mois sans assez de sessions n'a pas de carte.
    func testOnlyTheMonthsWithSessionsAreListed() {
        let year: DateInterval = FactPeriods.year(makeDate(calendar, 2026, 5, 1, 0, 0), calendar: calendar)
        let facts: AppFacts = RetroSample.facts(calendar)
        XCTAssertEqual(RetroRules.months(of: year, facts: facts, calendar: calendar).count, 12)
        let spring: AppFacts = AppFacts(sessions: facts.sessions.filter { calendar.component(.month, from: $0.start) == 3 }, base: .exact)
        XCTAssertEqual(RetroRules.months(of: year, facts: spring, calendar: calendar).map { calendar.component(.month, from: $0.start) }, [3])
    }
}
