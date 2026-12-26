import XCTest
@testable import PersonalLifeTracker

// Formes de plannings variées : captures d'apps, listes, calendriers, plusieurs semaines, heures mal lues.
// Textes et noms inventés. Référence : mardi 22 décembre 2026.

final class ScheduleReaderTests: XCTestCase {

    private var page: [OCRTextLine] = []

    override func setUp() {
        super.setUp()
        page = []
    }

    private func put(_ text: String, _ midX: Double, _ midY: Double, height: Double = 0.016) {
        let width: Double = Double(text.count) * height * 0.5
        page.append(OCRTextLine(text: text, minX: midX - width / 2, minY: midY - height / 2, width: width, height: height))
    }

    /// Texte aligné à gauche, comme dans une app.
    private func left(_ text: String, _ minX: Double, _ midY: Double, height: Double = 0.016) {
        page.append(OCRTextLine(text: text, minX: minX, minY: midY - height / 2,
                                width: Double(text.count) * height * 0.5, height: height))
    }

    private func read(_ names: [String] = ["Tom"], forced: Int? = nil) -> ScheduleParseResult {
        return ScheduleReader.read(lines: page, options: ScheduleParseOptions(
            names: names, referenceDate: makeDate(TestCalendar.utc, 2026, 12, 22, 9, 0),
            calendar: TestCalendar.utc, forcedRowIndex: forced))
    }

    /// "21/12 09:00-17:00", dans l'ordre.
    private func summary(_ result: ScheduleParseResult) -> [String] {
        return result.shifts.map { shift in
            let parts: DateComponents = TestCalendar.utc.dateComponents([.day, .month], from: shift.day)
            let end: Int = shift.endMinutes % 1440
            return String(format: "%02d/%02d %02d:%02d-%02d:%02d", parts.day ?? 0, parts.month ?? 0,
                          shift.startMinutes / 60, shift.startMinutes % 60, end / 60, end % 60)
        }
    }

    private let week: [String] = ["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"]

    // MARK: - Listes

    func testAppListWithFullDates() {
        left("09:41", 0.05, 0.02)
        left("Mon planning", 0.05, 0.08, height: 0.03)
        left("Lundi 21 décembre", 0.05, 0.15)
        left("09:00 - 17:00", 0.05, 0.18)
        left("Caisse", 0.05, 0.21)
        left("Mardi 22 décembre", 0.05, 0.27)
        left("Repos", 0.05, 0.30)
        left("Mercredi 23 décembre", 0.05, 0.36)
        left("14h00 - 22h00", 0.05, 0.39)
        left("Pause 18:00 - 18:30", 0.05, 0.42)
        let result = read()
        XCTAssertEqual(summary(result), ["21/12 09:00-17:00", "23/12 14:00-22:00"])
        XCTAssertEqual(result.restDays.count, 1)
        XCTAssertEqual(result.chosenRowIndex, 0)
        XCTAssertTrue(result.shifts.allSatisfy { $0.level == .high })
    }

    func testAppCardsWithDayBadges() {
        left("Décembre 2026", 0.05, 0.08, height: 0.03)
        for (index, item) in [("LUN", "21", "06:00 - 14:00"), ("MER", "23", "14:00 - 22:00"), ("SAM", "26", "08:00 - 13:00")].enumerated() {
            let y: Double = 0.18 + 0.10 * Double(index)
            put(item.0, 0.10, y - 0.012)
            put(item.1, 0.10, y + 0.012, height: 0.024)
            left(item.2, 0.22, y - 0.008)
            left("Magasin centre", 0.22, y + 0.014)
        }
        XCTAssertEqual(summary(read()), ["21/12 06:00-14:00", "23/12 14:00-22:00", "26/12 08:00-13:00"])
    }

    func testOneLinePerDay() {
        left("Tes horaires de la semaine du 28/12 au 03/01", 0.05, 0.10)
        left("Lundi 28 : 9h-17h", 0.05, 0.15)
        left("Mardi 29 : repos", 0.05, 0.18)
        left("Mercredi 30 : 8h30-12h / 14h-18h", 0.05, 0.21)
        left("Dimanche 3 : de 8h à 13h", 0.05, 0.24)
        XCTAssertEqual(summary(read()), ["28/12 09:00-17:00", "30/12 08:30-12:00", "30/12 14:00-18:00", "03/01 08:00-13:00"])
    }

    func testNumericDatesWithoutDayNames() {
        left("28/12 07:00-14:00", 0.05, 0.10)
        left("29/12/2026 14:00-22:00", 0.05, 0.14)
        left("02/01 06:00-14:00", 0.05, 0.18)
        XCTAssertEqual(summary(read()), ["28/12 07:00-14:00", "29/12 14:00-22:00", "02/01 06:00-14:00"])
    }

    func testWeekdaysOnlyAreMarkedAsGuessed() {
        left("Lundi 9h-17h", 0.05, 0.10)
        left("Jeudi 14h-22h", 0.05, 0.14)
        let result = read()
        XCTAssertEqual(summary(result), ["28/12 09:00-17:00", "31/12 14:00-22:00"])
        XCTAssertTrue(result.datesGuessed)
        XCTAssertTrue(result.shifts.allSatisfy { $0.level == .low })
    }

    func testStartEndAndTotalColumns() {
        for (x, label) in [(0.12, "Jour"), (0.40, "Début"), (0.58, "Fin"), (0.80, "Total")] { put(label, x, 0.10) }
        for (index, row) in [("Lundi 21/12", "09:00", "17:00", "8h00"), ("Mardi 22/12", "06:00", "14:00", "8h00"),
                             ("Jeudi 24/12", "12:00", "18:30", "6h30")].enumerated() {
            let y: Double = 0.15 + 0.05 * Double(index)
            put(row.0, 0.12, y); put(row.1, 0.40, y); put(row.2, 0.58, y); put(row.3, 0.80, y)
        }
        let result = read()
        XCTAssertEqual(summary(result), ["21/12 09:00-17:00", "22/12 06:00-14:00", "24/12 12:00-18:30"])
        XCTAssertTrue(result.shifts.allSatisfy { $0.level == .mid })
    }

    func testTeamListKeepsOnlyMyHours() {
        left("Lundi 21 décembre", 0.05, 0.10)
        left("Nina", 0.05, 0.14); left("06:00 - 14:00", 0.50, 0.14)
        left("Tom", 0.05, 0.18); left("09:00 - 17:00", 0.50, 0.18)
        left("Mardi 22 décembre", 0.05, 0.26)
        left("Nina", 0.05, 0.30); left("14:00 - 22:00", 0.50, 0.30)
        XCTAssertEqual(summary(read()), ["21/12 09:00-17:00"])
    }

    func testTeamListWithoutMyNameGuessesNothing() {
        left("Lundi 21 décembre", 0.05, 0.10)
        left("Nina", 0.05, 0.14); left("06:00 - 14:00", 0.50, 0.14)
        left("Karim", 0.05, 0.18); left("09:00 - 17:00", 0.50, 0.18)
        XCTAssertTrue(read().shifts.isEmpty)
    }

    func testEnglishList() {
        left("Monday 21 December", 0.05, 0.10)
        left("09:00 - 17:00", 0.05, 0.13)
        left("Friday 25 December", 0.05, 0.20)
        left("22:00 - 06:00", 0.05, 0.23)
        XCTAssertEqual(summary(read()), ["21/12 09:00-17:00", "25/12 22:00-06:00"])
    }

    // MARK: - Semaine d'une seule personne

    func testPersonalWeekWithoutAnyName() {
        for day in 0..<7 {
            let x: Double = 0.14 + 0.12 * Double(day)
            put(week[day], x, 0.10)
            put("\(21 + day)", x, 0.125)
        }
        put("09:00", 0.14, 0.20); put("17:00", 0.14, 0.22)
        put("14:00-22:00", 0.38, 0.20)
        put("Repos", 0.50, 0.20)
        XCTAssertEqual(summary(read()), ["21/12 09:00-17:00", "23/12 14:00-22:00"])
    }

    func testCalendarAppWeekWithHourAxis() {
        for day in 0..<7 { put("\(week[day]). \(21 + day)", 0.16 + 0.12 * Double(day), 0.10) }
        for hour in 6..<20 { put(String(format: "%02d:00", hour), 0.04, 0.15 + 0.05 * Double(hour - 6)) }
        put("Taf", 0.16, 0.31); put("09:00 – 17:00", 0.16, 0.33)
        put("Taf", 0.64, 0.16); put("06:00 – 14:00", 0.64, 0.18)
        XCTAssertEqual(summary(read()), ["21/12 09:00-17:00", "25/12 06:00-14:00"])
    }

    // MARK: - Mois

    private func putMonth(title: String?) {
        if let title { put(title, 0.5, 0.05, height: 0.03) }
        for (index, letter) in ["L", "M", "M", "J", "V", "S", "D"].enumerated() { put(letter, 0.10 + 0.13 * Double(index), 0.12) }
        // Décembre 2026 commence un mardi.
        for offset in 0..<35 {
            let number: Int = offset == 0 ? 30 : (offset <= 31 ? offset : offset - 31)
            put("\(number)", 0.10 + 0.13 * Double(offset % 7), 0.18 + 0.13 * Double(offset / 7))
        }
        put("9h-17h", 0.10, 0.21 + 0.13 * 3)
        put("14:00", 0.36, 0.21 + 0.13 * 3); put("22:00", 0.36, 0.23 + 0.13 * 3)
        put("8h-13h", 0.88, 0.21 + 0.13 * 4)
        put("Repos", 0.23, 0.21)
    }

    func testMonthCalendar() {
        putMonth(title: "Décembre 2026")
        let result = read()
        XCTAssertEqual(summary(result), ["21/12 09:00-17:00", "23/12 14:00-22:00", "03/01 08:00-13:00"])
        XCTAssertEqual(result.restDays.map { $0.day }, [makeDate(TestCalendar.utc, 2026, 12, 1, 0, 0)])
    }

    func testMonthCalendarWithoutTitleAsksToCheck() {
        putMonth(title: nil)
        let result = read()
        XCTAssertEqual(summary(result), ["21/12 09:00-17:00", "23/12 14:00-22:00", "03/01 08:00-13:00"])
        XCTAssertTrue(result.shifts.allSatisfy { $0.level != .high })
    }

    // MARK: - Tableaux d'équipe

    private func putTeamWeek(top: Double, first: Int, month: Int, tom: [String], nina: [String]) {
        for day in 0..<7 { put("\(week[day]) \(first + day)/\(month)", 0.25 + 0.11 * Double(day), top) }
        for (row, person) in [("Nina", nina), ("Tom", tom)].enumerated() {
            let y: Double = top + 0.05 + 0.05 * Double(row)
            put(person.0, 0.08, y)
            for (day, cell) in person.1.enumerated() where !cell.isEmpty { put(cell, 0.25 + 0.11 * Double(day), y) }
        }
    }

    func testTwoWeeksOnOnePage() {
        putTeamWeek(top: 0.10, first: 14, month: 12, tom: ["9h-17h", "", "", "", "R", "", ""], nina: ["R", "9h-17h", "", "", "", "", ""])
        putTeamWeek(top: 0.50, first: 21, month: 12, tom: ["", "14h-22h", "", "", "", "8h-13h", ""], nina: ["9h-17h", "", "", "", "", "", ""])
        let result = read()
        XCTAssertEqual(result.rowNames, ["Nina", "Tom"])
        XCTAssertEqual(summary(result), ["14/12 09:00-17:00", "22/12 14:00-22:00", "26/12 08:00-13:00"])
        XCTAssertEqual(summary(read(forced: 0)), ["15/12 09:00-17:00", "21/12 09:00-17:00"])
    }

    func testPeopleInColumns() {
        for (x, name) in [(0.35, "Nina"), (0.55, "Tom"), (0.75, "Karim")] { put(name, x, 0.08) }
        for day in 0..<5 { put("\(week[day]) \(21 + day)/12", 0.12, 0.14 + 0.06 * Double(day)) }
        put("9h-17h", 0.35, 0.14); put("14h-22h", 0.55, 0.14)
        put("6h-14h", 0.55, 0.26); put("Repos", 0.75, 0.26)
        XCTAssertEqual(summary(read()), ["21/12 14:00-22:00", "23/12 06:00-14:00"])
    }

    func testHeadersAndCellsGluedByTheReader() {
        page.append(OCRTextLine(text: "Lun 21 Mar 22 Mer 23 Jeu 24", minX: 0.22, minY: 0.10, width: 0.50, height: 0.016))
        put("Tom", 0.08, 0.20)
        page.append(OCRTextLine(text: "07:00-14:00 Repos", minX: 0.20, minY: 0.192, width: 0.23, height: 0.016))
        put("14:00-22:00", 0.67, 0.20)
        XCTAssertEqual(summary(read()), ["21/12 07:00-14:00", "24/12 14:00-22:00"])
    }

    // MARK: - En-tête abîmé

    private let staff: [(first: String, last: String, total: String, cells: [String])] = [
        ("Lina", "MOREL", "36h00 +1h00", ["07:00-14:00", "Repos", "07:00-13:00", "Repos", "06:00-14:00", "Repos", "07:00-14:00", "Repos",
                                         "Repos", "Repos", "06:00-14:00", "Repos", "Repos", "Repos"]),
        ("Hugo", "LEROUX", "28h00 -7h00", ["Repos", "14:00-22:00", "Repos", "14:00-22:00", "Repos", "14:00-22:00", "Repos", "14:00-18:00",
                                          "Repos", "Repos", "Repos", "Repos", "Repos", "Repos"]),
        ("Tom", "GARNIER", "35h00 +17h00", ["06:00-14:00", "Repos", "06:00-14:00", "Repos", "06:00-14:00", "Repos", "Repos", "14:00-20:00",
                                           "Repos", "Repos", "Repos", "Repos", "08:00-13:00", "Repos"]),
        ("Sarah", "BENALI", "31h00 -4h00", ["07:00-14:00", "Repos", "Repos", "14:00-22:00", "06:00-14:00", "Repos", "Repos", "14:00-22:00",
                                           "Repos", "Repos", "Repos", "Repos", "Repos", "Repos"])
    ]

    /// Tableau d'équipe, matin et après-midi, dont l'en-tête ne garde que les dates données.
    private func staffTable(dates: [String?], halves: Bool = true) {
        for (index, date) in dates.enumerated() {
            let x: Double = 0.165 + 0.1 * Double(index)
            if let date { put(date, x, 0.27) }
            if halves {
                put("Matin", x - 0.025, 0.29)
                put("Après-midi", x + 0.025, 0.29, height: 0.012)
            }
        }
        for (row, person) in staff.enumerated() {
            let y: Double = 0.33 + 0.045 * Double(row)
            put(person.first, 0.07, y, height: 0.011)
            put(person.last, 0.07, y + 0.011, height: 0.011)
            put(person.total, 0.07, y + 0.022, height: 0.011)
            for (index, cell) in person.cells.enumerated() {
                put(cell, 0.14 + 0.05 * Double(index), y + 0.003, height: 0.0085)
            }
        }
    }

    private let staffNames: [String] = ["Lina MOREL", "Hugo LEROUX", "Tom GARNIER", "Sarah BENALI"]
    private let tomWeek: [String] = ["28/12 06:00-14:00", "29/12 06:00-14:00", "30/12 06:00-14:00", "31/12 14:00-20:00", "03/01 08:00-13:00"]

    func testMissingHeaderDateKeepsItsColumn() {
        let all: [String] = ["28/12", "29/12", "30/12", "31/12", "01/01", "02/01", "03/01"]
        for missing in all.indices {
            page = []
            staffTable(dates: all.indices.map { $0 == missing ? nil : all[$0] })
            let result = read()
            XCTAssertEqual(result.rowNames, staffNames, "sans \(all[missing])")
            XCTAssertEqual(summary(result), tomWeek, "sans \(all[missing])")
            XCTAssertTrue(result.warnings.isEmpty, "sans \(all[missing]) : \(result.warnings)")
        }
    }

    func testMissingFirstAndLastDates() {
        staffTable(dates: [nil, "29/12", "30/12", "31/12", "01/01", "02/01", nil])
        XCTAssertEqual(read().rowNames, staffNames)
        XCTAssertEqual(summary(read()), tomWeek)
    }

    func testMissingDateWithoutHalfDayLabels() {
        staffTable(dates: [nil, "29/12", "30/12", "31/12", "01/01", "02/01", "03/01"], halves: false)
        XCTAssertEqual(read().rowNames, staffNames)
        XCTAssertEqual(summary(read()), tomWeek)
    }

    func testMisreadHeaderDateIsCorrectedByItsPlace() {
        for misread in ["20/12", "26/12", "23/12"] {
            page = []
            staffTable(dates: [misread, "29/12", "30/12", "31/12", "01/01", "02/01", "03/01"])
            XCTAssertEqual(summary(read()), tomWeek, misread)
        }
    }

    // MARK: - Qui je suis

    func testLearnsMyRowAndForgetsWhatMatchesSomeoneElse() {
        let rows: [String] = ["Tom GARNIER", "Tom LEROUX", "Sarah BENALI"]
        XCTAssertEqual(ScheduleTextParser.learnedNames(["Tom", "TG"], rowNames: rows, chosen: 0), ["Tom GARNIER", "TG"])
        XCTAssertEqual(ScheduleTextParser.learnedNames(["Sarah"], rowNames: rows, chosen: 0), ["Tom GARNIER"])
        XCTAssertEqual(ScheduleTextParser.learnedNames(["Tom"], rowNames: [""], chosen: 0), ["Tom"])
        XCTAssertEqual(ScheduleTextParser.learnedNames([], rowNames: rows, chosen: 9), [])
    }

    func testLearnedFullNameFindsPartialRows() {
        let mine: [String] = ["Tom GARNIER"]
        XCTAssertGreaterThanOrEqual(ScheduleTextParser.nameScore(rowName: "GARNIER", variants: mine), 0.8)
        XCTAssertGreaterThanOrEqual(ScheduleTextParser.nameScore(rowName: "Tom GARNI...", variants: mine), 0.8)
        XCTAssertLessThan(ScheduleTextParser.nameScore(rowName: "Tom LEROUX", variants: mine), 0.5)
        XCTAssertLessThan(ScheduleTextParser.nameScore(rowName: "Sarah BENALI", variants: mine), 0.5)
    }

    // MARK: - Heures mal lues

    func testRepairsMisreadTimes() {
        let cases: [(String, String)] = [
            ("O7:00-14:00", "07:00-14:00"), ("07:OO-l4:00", "07:00-14:00"), ("07;00-14:00", "07:00-14:00"),
            ("07:00 14:00", "07:00-14:00"), ("07:0014:00", "07:00-14:00"), ("9h00/17h00", "09:00-17:00"),
            ("09.00-17.30", "09:00-17:30"), ("0700-1400", "07:00-14:00"), ("07:00 → 14:00", "07:00-14:00"),
            ("7 : 00 - 14 : 00", "07:00-14:00")
        ]
        for (input, expected) in cases { XCTAssertEqual(ScheduleLineCleaner.repairTimes(input), expected, input) }
    }

    func testNeverTurnsOtherNumbersIntoTimes() {
        for text in ["01.12 - 07.12", "21/12 - 27/12", "06 12 34 56 78", "0612345678", "35h00 +17h00", "5h00 -13h00", "28/12/2026", "Semaine 48/2026"] {
            XCTAssertEqual(ScheduleLineCleaner.repairTimes(text), text)
        }
    }

    // MARK: - Ce qui n'est pas un planning

    func testReceiptIsNotASchedule() {
        left("Ticket de caisse", 0.1, 0.05)
        left("22/12/2026 14:32", 0.1, 0.10)
        left("Total 12,50 EUR", 0.1, 0.15)
        XCTAssertTrue(read().shifts.isEmpty)
        XCTAssertNotNil(read().failure)
    }

    func testChatWithoutHoursIsNotASchedule() {
        left("Tu bosses lundi ?", 0.1, 0.10)
        left("Oui je crois", 0.4, 0.14)
        XCTAssertTrue(read().shifts.isEmpty)
    }
}
