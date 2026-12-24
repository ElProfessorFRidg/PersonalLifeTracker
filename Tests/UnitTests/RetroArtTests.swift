import XCTest
@testable import PersonalLifeTracker

/// Le dessin des rétros : lisible, dans le cadre, et fidèle aux chiffres.
final class RetroArtTests: XCTestCase {
    private func plate(_ art: RetroArt, look: RetroLook = .total, pulse: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]) -> RetroPlate {
        return RetroArtMath.plate(art, look: look, width: 390, height: 844, top: 200, bottom: 600, pulse: pulse)
    }

    func testEveryPageIsReadable() {
        for look in RetroLook.all { XCTAssertGreaterThanOrEqual(RetroLook.contrast(look.background, look.ink), 4.5, String(look.background, radix: 16)) }
        XCTAssertEqual(RetroLook.contrast(0x000000, 0xFFFFFF), 21, accuracy: 0.01)
    }

    /// Quelle que soit la page, chaque point existe et reste près de l'écran.
    func testEveryMotifStaysOnTheSheet() {
        let arts: [RetroArt] = [.opening, .waves, .braids([5, 3, 1]), .riddle, .bloom(12), .twin, .ridge([1, 0, 3, 2, 0, 0, 5]), .dial(Array(repeating: 2, count: 24)),
                                .burst(3), .calm, .night(27), .ticket, .braids([]), .ridge([]), .dial([]), .bloom(0), .night(0)]
        for art in arts {
            let p: RetroPlate = plate(art, pulse: [])
            XCTAssertEqual(p.shapes.count, RetroArtMath.groups)
            XCTAssertEqual(p.colors.count, RetroArtMath.groups)
            XCTAssertEqual(p.data.count, 24)
            for group in 0..<RetroArtMath.groups where !p.shapes[group].isHidden {
                for step in 0...40 {
                    let q: SIMD2<Float> = RetroArtMath.point(p, group: group, u: 0.4, t: Float(step) / 40, time: 3, width: 390)
                    XCTAssertTrue(q.x.isFinite && q.y.isFinite && abs(q.x) < 1200 && abs(q.y) < 1600, "\(art) \(q)")
                }
            }
        }
    }

    /// Le sommet du relief est au-dessus du plus gros mois, le creux au-dessus d'un mois vide.
    func testTheRidgePeaksWhereTheDataDoes() {
        var values: [Double] = Array(repeating: 0, count: 12)
        values[8] = 40
        let p: RetroPlate = plate(.ridge(values))
        func y(_ month: Int) -> Float {
            let x: Float = 24 + (390 - 48) / 12 * (Float(month) + 0.5)
            return RetroArtMath.point(p, group: 0, u: 0, t: (x + 10) / 410, time: 0, width: 390).y
        }
        XCTAssertLessThan(y(8), 240)
        XCTAssertGreaterThan(y(2), 580)
    }

    /// Midi en haut, 18 h à droite, comme le cadran de l'Accueil.
    func testTheDialHasNoonOnTop() {
        var hours: [Double] = Array(repeating: 0, count: 24)
        hours[18] = 60
        let p: RetroPlate = plate(.dial(hours))
        func radius(_ t: Float) -> Float {
            let q: SIMD2<Float> = RetroArtMath.point(p, group: 4, u: 0.9, t: t, time: 0, width: 390)
            return ((q.x - 195) * (q.x - 195) + (q.y - 400) * (q.y - 400)).squareRoot()
        }
        let right: SIMD2<Float> = RetroArtMath.point(p, group: 4, u: 0.9, t: 0.25, time: 0, width: 390)
        XCTAssertGreaterThan(right.x, 195)
        XCTAssertEqual(right.y, 400, accuracy: 3)
        XCTAssertGreaterThan(radius(0.25), radius(0) + 60)
        XCTAssertGreaterThan(radius(0.25), radius(0.75) + 60)
    }

    /// Les rosaces posées au-dessus d'une liste s'arrêtent avant elle.
    func testRosettesStayAboveTheList() {
        for art in [RetroArt.bloom(150), .burst(2)] {
            let p: RetroPlate = plate(art)
            for step in 0...200 {
                XCTAssertLessThan(RetroArtMath.point(p, group: 0, u: 0.3, t: Float(step) / 200, time: 0, width: 390).y, 601, "\(art)")
            }
        }
    }

    /// Les vagues et les courbes bougent sans arrêt : pendant deux minutes, elles restent entre les textes (200 et 600).
    func testMovingLinesNeverReachTheText() {
        for art in [RetroArt.waves, .calm] {
            let p: RetroPlate = plate(art)
            var top: Float = 600
            var bottom: Float = 200
            for second in stride(from: Float(0), through: 120, by: 1.5) {
                for group in 0..<RetroArtMath.groups {
                    for step in 0...40 {
                        for u in [Float(0), 0.97] {
                            let y: Float = RetroArtMath.point(p, group: group, u: u, t: Float(step) / 40, time: second, width: 390).y
                            top = min(top, y)
                            bottom = max(bottom, y)
                        }
                    }
                }
            }
            XCTAssertGreaterThan(top, 190, "\(art)")
            XCTAssertLessThan(bottom, 610, "\(art)")
            XCTAssertGreaterThan(bottom - top, 150, "\(art) : trop plat")
        }
    }

    func testBraidsFollowTheirShare() {
        let p: RetroPlate = plate(.braids([40, 20]))
        XCTAssertEqual(p.shapes[1].a.z / p.shapes[0].a.z, 0.5, accuracy: 0.01)
        XCTAssertTrue(p.shapes[2].isHidden)
    }

    func testMorePassagesMorePetals() {
        XCTAssertEqual(RetroArtMath.petals(0), 6)
        XCTAssertEqual(RetroArtMath.petals(100), 20)
        XCTAssertEqual(RetroArtMath.petals(5000), 36)
    }
}
