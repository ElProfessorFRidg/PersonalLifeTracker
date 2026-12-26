import XCTest
@testable import PersonalLifeTracker

final class FocusGardenTests: XCTestCase {
    private let end: Double = 1_800_000_000

    func testAFinishedSessionIsPlantedOnce() throws {
        let late: Date = Date(timeIntervalSince1970: end + 7200)
        let plant: FocusPlant = try XCTUnwrap(FocusGarden.harvest(endAt: end, minutes: 25, species: 2, now: late))
        XCTAssertEqual(plant.minutes, 25)
        XCTAssertEqual(plant.growth, 1)
        // Datée de la fin de la séance, pas de l'ouverture de l'app.
        XCTAssertEqual(plant.date, Date(timeIntervalSince1970: end))
        XCTAssertEqual(FocusGarden.adding(plant, to: FocusGarden.adding(plant, to: [])).count, 1)
    }

    func testAStoppedSessionKeepsItsSizeAndAShortOneLeavesNothing() throws {
        let half: Date = Date(timeIntervalSince1970: end - 30 * 60)
        let plant: FocusPlant = try XCTUnwrap(FocusGarden.harvest(endAt: end, minutes: 60, species: 0, now: half))
        XCTAssertEqual(plant.minutes, 30)
        XCTAssertEqual(plant.growth, 0.5, accuracy: 0.001)
        XCTAssertNil(FocusGarden.harvest(endAt: end, minutes: 60, species: 0, now: Date(timeIntervalSince1970: end - 56 * 60)))
        XCTAssertNil(FocusGarden.harvest(endAt: 0, minutes: 60, species: 0, now: half))
    }

    /// Chaque plante pousse, reste dans son cadre, et ne dépend que de sa graine.
    func testEveryPlantGrowsInsideItsFrame() {
        for species in FocusSpecies.allCases {
            var last: Double = 0
            for growth in stride(from: 0.1, through: 1, by: 0.1) {
                let parts: [PlantPart] = PlantArt.parts(species, seed: 7, growth: growth)
                XCTAssertEqual(parts, PlantArt.parts(species, seed: 7, growth: growth))
                XCTAssertFalse(parts.isEmpty, species.name)
                var top: Double = 0
                for part in parts {
                    let reach: [(x: Double, y: Double)] = FocusGardenTests.reach(part)
                    for one in reach {
                        XCTAssertLessThanOrEqual(abs(one.x), 0.62, "\(species.name) à \(growth)")
                        XCTAssertLessThanOrEqual(one.y, 1.3, "\(species.name) à \(growth)")
                        top = max(top, one.y)
                    }
                }
                XCTAssertGreaterThanOrEqual(top, last - 0.03, "\(species.name) rapetisse à \(growth)")
                last = top
            }
            XCTAssertGreaterThan(last, 0.8, species.name)
        }
    }

    private static func reach(_ part: PlantPart) -> [(x: Double, y: Double)] {
        let x: Double = Double(part.at.x)
        let y: Double = Double(part.at.y)
        switch part.shape {
        case .line(let points, _): return points.map { (Double($0.x), Double($0.y)) }
        case .disc(let radius): return [(x - radius, y), (x + radius, y), (x, y + radius)]
        case .leaf(let angle, let length, _, _), .shine(let angle, let length, _), .heart(let angle, let length):
            return [(x + sin(angle) * length, y + cos(angle) * length)]
        }
    }
}
