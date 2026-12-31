import XCTest
@testable import PersonalLifeTracker

final class BacGradesTests: XCTestCase {
    private func result(_ notes: [String: Int], target: Int = 1200, track: BacGrades.Track = .general) -> BacRules.Result {
        return BacRules.result(BacRules.lines(BacGrades(), track: track), notes: notes, target: target)
    }

    func testBothTracksAddUpToOneHundred() {
        for track in BacGrades.Track.allCases {
            let lines: [BacLine] = BacRules.lines(BacGrades(), track: track)
            XCTAssertEqual(lines.reduce(0) { $0 + $1.weight }, 100)
            XCTAssertEqual(lines.filter { $0.part == .finals }.reduce(0) { $0 + $1.weight } + 12, 60)
            XCTAssertEqual(Set(lines.map { $0.id }).count, lines.count)
        }
    }

    func testNothingKnownAsksForTheTargetEverywhere() {
        let empty: BacRules.Result = result([:], target: 1400)
        XCTAssertNil(empty.average)
        XCTAssertEqual(empty.needed, 1400)
        XCTAssertEqual(empty.secured, 0)
    }

    func testFrenchPullsTheRest() {
        // 10 coefficients à 8 : 80 points. Pour 12 : 1 200 - 80 = 1 120 sur 90, soit 12,444, donc 12,5.
        let low: BacRules.Result = result(["french_written": 800, "french_oral": 800])
        XCTAssertEqual(low.average, 800)
        XCTAssertEqual(low.needed, 1250)
        XCTAssertEqual(low.secured, 80)
        // Au dixième juste : 10 à 12, il faut 12 pile sur le reste.
        XCTAssertEqual(result(["french_written": 1200, "french_oral": 1200]).needed, 1200)
    }

    func testCompleteSecuredAndOutOfReach() {
        let lines: [BacLine] = BacRules.lines(BacGrades(), track: .techno)
        var notes: [String: Int] = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, 1327) })
        let full: BacRules.Result = result(notes, track: .techno)
        XCTAssertTrue(full.isComplete)
        XCTAssertEqual(full.average, 1327)
        // Sans le grand oral, 88 coefficients à 13,27 : 1 167,76 points sur les 1 000 du bac.
        notes["oral"] = nil
        XCTAssertTrue(result(notes, target: 1000, track: .techno).isSecured)
        XCTAssertTrue(result(notes, target: 1600, track: .techno).isOutOfReach)
    }

    func testMentionNeverRoundsUp() {
        XCTAssertEqual(BacRules.mention(1199), "Bac en poche")
        XCTAssertEqual(BacRules.mention(1200), "Mention assez bien")
        XCTAssertEqual(BacRules.mention(999), "Rattrapage")
        XCTAssertEqual(BacRules.mention(799), "Sous le rattrapage")
    }

    func testAnOptionAddsItsWeight() {
        let grades: BacGrades = BacGrades(options: [BacGrades.Option(id: "o", weight: 4)])
        let lines: [BacLine] = BacRules.lines(grades, track: .general)
        // 20 à l'option : 80 points sur les 1 248 qu'il faut pour 12 sur 104, reste 1 168 sur 100.
        XCTAssertEqual(BacRules.result(lines, notes: ["o": 2000], target: 1200).needed, 1170)
    }

    func testReadsANote() {
        XCTAssertEqual(BacRules.note("13,5"), 1350)
        XCTAssertEqual(BacRules.note("13.27"), 1327)
        XCTAssertEqual(BacRules.note("9,05"), 905)
        XCTAssertEqual(BacRules.note("20"), 2000)
        XCTAssertEqual(BacRules.note("7,"), 700)
        for wrong in ["", "21", "20,5", "abc", "-1", "12,345", "1,2,3"] { XCTAssertNil(BacRules.note(wrong), wrong) }
        for note in [0, 905, 1350, 1327, 2000] { XCTAssertEqual(BacRules.note(BacRules.text(note)), note) }
    }

    func testTheChosenExamFillsTheTrack() {
        func period(_ title: String) -> ExamPeriod { return ExamPeriod(title: title, startDay: Date(), endDay: Date(), exams: []) }
        let techno: BacGrades = BacRules.filled(BacGrades(names: ["specialty_2": "Déjà choisi"]), from: period("Bac STI2D"))
        XCTAssertEqual(techno.track, .techno)
        XCTAssertEqual(techno.names, ["specialty_1": "Physique-chimie et maths", "specialty_2": "Déjà choisi"])
        XCTAssertEqual(BacRules.filled(BacGrades(), from: period("Bac général")).track, .general)
        XCTAssertEqual(BacRules.filled(BacGrades(track: .general), from: period("Bac STI2D")).names, [:])
        XCTAssertNil(BacRules.filled(BacGrades(), from: period("Partiels")).track)
    }
}
