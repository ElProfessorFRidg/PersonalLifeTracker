import XCTest
@testable import PersonalLifeTracker

/// Un tableau d'équipe minuscule au milieu d'une capture d'écran. Noms inventés.
final class SchedulePageTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private var options: ScheduleParseOptions {
        return ScheduleParseOptions(names: ["Lina"], referenceDate: makeDate(cal, 2026, 12, 30, 18, 0), calendar: cal)
    }

    private struct Person {
        let first: String
        let last: String
        let total: String
        /// Quatorze cases : matin puis après-midi. Vide : repos.
        let cells: [String]
    }

    private let team: [Person] = [
        Person(first: "Clément", last: "LOU CORBI...", total: "39h00 +4h00",
               cells: ["École", "École", "", "12:00-22:00", "", "14:00-22:00", "", "14:00-22:00", "", "14:00-20:00", "", "", "", ""]),
        Person(first: "Yvan", last: "LORET", total: "41h00 +6h00",
               cells: ["07:00-14:00", "", "07:00-14:00", "", "07:00-14:00", "", "", "", "07:00-14:00", "", "06:00-14:00", "", "08:00-13:00", ""]),
        Person(first: "Lina", last: "PRADEL", total: "13h00 -5h00", cells: ["", "", "", "", "", "", "", "", "", "", "", "14:00-22:00", "08:00-13:00", ""])
    ]

    /// Mêmes mesures que sur l'écran d'un iPhone : 1179 sur 2556 points, texte de 8 à 10 points.
    private func lines(_ change: (String) -> String = { $0 }) -> [OCRTextLine] {
        var all: [OCRTextLine] = []
        func add(_ text: String, x: Double, y: Double, height: Double = 8.5, confidence: Double = 1) {
            let width: Double = Double(text.count) * 5
            all.append(OCRTextLine(text: change(text), minX: (x - width / 2) / 1179, minY: (y - height / 2) / 2556, width: width / 1179, height: height / 2556,
                                   confidence: confidence))
        }
        add("Semaine 01/2027", x: 432, y: 962, height: 15)
        for (index, day) in ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"].enumerated() {
            let x: Double = 220.2 + Double(index) * 138.9
            add(day, x: x, y: 1010, height: 9.5)
            add(String(format: "%02d/01", 4 + index), x: x, y: 1021.5)
            add("Matin", x: x - 34.7, y: 1041)
            add("Après-midi", x: x + 34.7, y: 1041)
        }
        for (row, person) in team.enumerated() {
            let top: Double = 1051.3 + Double(row) * 45.5
            add(person.first, x: 101.5, y: top + 10.2, height: 9.7)
            add(person.last, x: 101.5, y: top + 23.4, height: 9.7)
            add(person.total, x: 101.5, y: top + 35.4, height: 9.5)
            for (cell, text) in person.cells.enumerated() {
                add(text.isEmpty ? "Repos" : text, x: 185.5 + Double(cell) * 69.45, y: top + 10.2, height: 8, confidence: 0.3)
                if text == "École" { add(cell == 0 ? "(4h00)" : "(3h00)", x: 185.5 + Double(cell) * 69.45, y: top + 20.4, height: 7) }
            }
        }
        return all
    }

    private func hours(_ result: ScheduleParseResult) -> [String] {
        return result.shifts.map { "\(cal.component(.day, from: $0.day)) \($0.startMinutes / 60)-\($0.endMinutes / 60)" }
    }

    /// Les rangées de noms sont si serrées qu'elles se mélangeaient : le total du collègue du dessus passait pour le tien.
    func testATinyTableKeepsItsRowsApart() {
        let result: ScheduleParseResult = ScheduleReader.read(lines: lines(), options: options)
        XCTAssertEqual(result.rowNames, ["Clément LOU CORBI...", "Yvan LORET", "Lina PRADEL"])
        XCTAssertEqual(hours(result), ["9 14-22", "10 8-13"])
        XCTAssertEqual(result.matchesTotal, true)
        XCTAssertEqual(result.warnings, [])
    }

    /// Une case floue dont les heures font le total imprimé n'est plus à vérifier.
    func testThePrintedTotalConfirmsBlurredHours() {
        XCTAssertEqual(ScheduleReader.read(lines: lines(), options: options).shifts.map { $0.level }, [.high, .high])
        let wrong: ScheduleParseResult = ScheduleReader.read(lines: lines { $0 == "08:00-13:00" ? "08:00-10:00" : $0 }, options: options)
        XCTAssertEqual(wrong.matchesTotal, false)
        XCTAssertFalse(wrong.shifts.contains { $0.level == .high })
    }

    func testBlurredWordsAreStillUnderstood() {
        for word in ["Hepos", "Renos", "Repo", "Repos"] { XCTAssertEqual(ScheduleTextParser.parseCell(word), .rest(.rest), word) }
        for word in ["Repas", "Depot", "Lina"] { XCTAssertEqual(ScheduleTextParser.parseCell(word), .unreadable, word) }
        for text in ["14:00-22-00", "14-00-22:00"] { XCTAssertEqual(ScheduleLineCleaner.repairTimes(text), "14:00-22:00") }
        for text in ["2030-12-30", "14-00-22-00"] { XCTAssertEqual(ScheduleLineCleaner.repairTimes(text), text) }
        // Des lettres cyrilliques de même forme.
        let mixed: ScheduleParseResult = ScheduleReader.read(lines: lines { $0 == "Repos" ? "\u{41A}\u{435}\u{440}\u{43E}s" : $0 }, options: options)
        XCTAssertEqual(mixed.unreadable, [])
        XCTAssertEqual(hours(mixed), ["9 14-22", "10 8-13"])
    }

    /// « 11:00 » lu à la place de « 14:00 » : la deuxième lecture remplace cette ligne, et elle seule.
    func testTheSecondReadingRepairsOnlyWhatIsWrong() {
        let whole: [OCRTextLine] = lines()
        let mine: Double = (1051.3 + 2 * 45.5) / 2556
        func damaged(_ text: String, _ other: String, isMine: Bool) -> ScheduleReading {
            return ScheduleReading(whole.map { (line: OCRTextLine) -> OCRTextLine in
                guard line.text == text, (line.midY > mine) == isMine else { return line }
                return OCRTextLine(text: other, minX: line.minX, minY: line.minY, width: line.width, height: line.height, confidence: 1)
            }, options: options)
        }
        let first: ScheduleReading = damaged("14:00-22:00", "11:00-22:00", isMine: true)
        let second: ScheduleReading = damaged("06:00-14:00", "06:00-11:00", isMine: false)
        XCTAssertTrue(first.isDoubtful && second.isDoubtful)
        let both: ScheduleReading = first.completed(by: second, options: options)
        XCTAssertFalse(both.isDoubtful)
        XCTAssertEqual(hours(ScheduleReader.read(lines: both.lines, options: options)), ["9 14-22", "10 8-13"])
        XCTAssertEqual(both.lines.count, whole.count)
    }

    /// Un collègue dont le compte ne tombe pas juste n'est jamais donné pour libre.
    func testAWrongTotalNeverMeansDayOff() {
        let read: [OCRTextLine] = lines { $0 == "06:00-14:00" ? "06:00-11:00" : $0 }
        let mine: ScheduleParseResult = ScheduleReader.read(lines: read, options: options)
        let mates: [ScheduleTeamReader.Mate] = ScheduleTeamReader.mates(lines: read, options: options, rowNames: mine.rowNames, mine: mine.chosenRowIndex)
        XCTAssertEqual(mates.map { $0.isComplete }, [true, false])
    }

    /// Les heures d'école sont dans le total. Sans durée lisible, deux lectures pareilles suffisent.
    func testSchoolHoursCountInTheTotal() {
        var one: ScheduleParseOptions = options
        one.forcedRowIndex = 0
        XCTAssertEqual(ScheduleReader.read(lines: lines(), options: one).matchesTotal, true)
        let blurred: [OCRTextLine] = lines { $0 == "(3h00)" ? "(3600)" : $0 }
        XCTAssertNil(ScheduleReader.read(lines: blurred, options: one).matchesTotal)
        let first: ScheduleReading = ScheduleReading(blurred, options: options)
        XCTAssertEqual(first.rows.map { $0.isDoubtful }, [true, false, false])
        let both: ScheduleReading = first.completed(by: first, options: options)
        XCTAssertFalse(both.isDoubtful)
        XCTAssertEqual(ScheduleReader.read(lines: both.lines, options: one).shifts.map { $0.level }, [.high, .high, .high, .high])
    }

    // MARK: - Où est la feuille

    private func picture(_ paint: (Int, Int) -> UInt8) -> NormalizedRect? {
        var luma: [UInt8] = []
        for y in 0..<300 { for x in 0..<140 { luma.append(paint(x, y)) } }
        return SchedulePage.sheet(luma: luma, width: 140, height: 300)
    }

    func testTheSheetIsFoundInTheDark() throws {
        // Un peu de texte clair en haut (l'heure, le titre) et des trous sombres dans la page.
        let found: NormalizedRect = try XCTUnwrap(picture { (x: Int, y: Int) -> UInt8 in
            if (100..<200).contains(y) && (5..<135).contains(x) { return x % 9 == 0 ? 60 : 250 }
            return y == 10 && x < 40 ? 255 : 9
        })
        XCTAssertEqual(found.y, 99 / 300, accuracy: 0.001)
        XCTAssertEqual(found.height, 102 / 300, accuracy: 0.001)
        XCTAssertEqual(found.x, 4 / 140, accuracy: 0.02)
        XCTAssertEqual(found.width, 132 / 140, accuracy: 0.02)
    }

    func testAFullPageOrADarkScreenIsLeftAlone() {
        XCTAssertNil(picture { _, _ in 240 })
        XCTAssertNil(picture { _, _ in 12 })
        XCTAssertNil(picture { (_: Int, y: Int) -> UInt8 in y % 40 < 3 ? 250 : 20 })
        XCTAssertNil(SchedulePage.sheet(luma: [1, 2], width: 1, height: 2))
    }

    /// Sur fond blanc, ce sont les jours et les heures qui disent où regarder.
    func testTheBandAroundTheHours() throws {
        let band: NormalizedRect = try XCTUnwrap(SchedulePage.band(lines()))
        XCTAssertLessThan(band.y, 1010 / 2556)
        XCTAssertGreaterThan(band.y + band.height, 1190 / 2556)
        XCTAssertLessThan(band.height, 0.3)
        XCTAssertNil(SchedulePage.band(lines().map { OCRTextLine(text: $0.text, minX: $0.minX, minY: ($0.minY - 0.36) * 7, width: $0.width, height: 0.02) }))
    }
}
