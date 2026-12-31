import XCTest
@testable import PersonalLifeTracker

/// Emplois du temps inventés, dessinés comme sur les captures : textes placés, cases colorées ou encadrées.
final class TimetablePhotoReaderTests: XCTestCase {
    private let width: Int = 600
    private let height: Int = 1000
    private let days: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi"]

    /// 8 h en haut de la grille (y = 0,10), 18 h en bas (0,90).
    private func y(_ hour: Double) -> Double { return 0.10 + (hour - 8) * 0.08 }
    private func x(_ day: Int) -> Double { return 0.12 + Double(day - 1) * 0.17 }

    private func text(_ value: String, midX: Double, midY: Double, width: Double = 0.10, height: Double = 0.012) -> OCRTextLine {
        return OCRTextLine(text: value, minX: midX - width / 2, minY: midY - height / 2, width: width, height: height)
    }

    private func axis(_ hours: [Double], shift: Double = 0) -> [OCRTextLine] {
        return hours.map { (h: Double) -> OCRTextLine in
            let minutes: Int = Int((h * 60).rounded())
            return text("\(minutes / 60)h" + String(format: "%02d", minutes % 60), midX: 0.05, midY: y(h) + shift, width: 0.05)
        }
    }

    private func dayTitles(_ names: [String]? = nil) -> [OCRTextLine] {
        return (names ?? days).enumerated().map { text($0.element, midX: x($0.offset + 1) + 0.085, midY: 0.07) }
    }

    private struct Block {
        let day: Int
        let from: Double
        let to: Double
        var part: ClosedRange<Double> = 0...1
        var color: (UInt8, UInt8, UInt8) = (250, 220, 160)
    }

    private func image(_ blocks: [Block], bordered: Bool = false) -> PixelGrid? {
        var rgb: [UInt8] = [UInt8](repeating: 255, count: width * height * 3)
        for b in blocks {
            let left: Int = Int((x(b.day) + 0.17 * b.part.lowerBound) * Double(width))
            let right: Int = Int((x(b.day) + 0.17 * b.part.upperBound) * Double(width))
            let top: Int = Int(y(b.from) * Double(height))
            let bottom: Int = Int(y(b.to) * Double(height))
            for row in top..<bottom {
                for column in left..<right {
                    let isEdge: Bool = row == top || row == bottom - 1 || column == left || column == right - 1
                    let color: (UInt8, UInt8, UInt8) = isEdge ? (120, 120, 120) : (bordered ? (255, 255, 255) : b.color)
                    let i: Int = (row * width + column) * 3
                    rgb[i] = color.0
                    rgb[i + 1] = color.1
                    rgb[i + 2] = color.2
                }
            }
        }
        return PixelGrid(width: width, height: height, rgb: rgb)
    }

    private func inside(_ b: Block, _ lines: [String]) -> [OCRTextLine] {
        let middle: Double = (y(b.from) + y(b.to)) / 2
        let center: Double = x(b.day) + 0.17 * (b.part.lowerBound + b.part.upperBound) / 2
        return lines.enumerated().map { (i: Int, value: String) -> OCRTextLine in
            text(value, midX: center, midY: middle + (Double(i) - Double(lines.count - 1) / 2) * 0.016,
                 width: min(0.13, 0.15 * (b.part.upperBound - b.part.lowerBound)))
        }
    }

    private func summary(_ found: [TimetablePhotoCourse]) -> [String] {
        return found.map { (f: TimetablePhotoCourse) -> String in
            let c: SchoolCourse = f.course
            return "\(c.weekday) \(Formatting.clock(minutesFromMidnight: c.startMinutes))-\(Formatting.clock(minutesFromMidnight: c.endMinutes)) \(c.subject)"
                + (c.week == "all" ? "" : " \(c.week)") + (f.isSure ? "" : " ?")
        }
    }

    func testColoredGridWithTextInTheMiddleOfLongBlocks() {
        let maths = Block(day: 1, from: 8, to: 10)
        let sport = Block(day: 2, from: 13.5, to: 16.5, color: (170, 220, 180))
        let physics = Block(day: 5, from: 10, to: 11, color: (180, 200, 250))
        let lines = dayTitles() + axis([8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18])
            + inside(maths, ["MATHEMATIQUES", "MARTIN P.", "salle 12"]) + inside(sport, ["EDUCATION PHYSIQUE ET SPORTIVE", "GYMNASE"])
            + inside(physics, ["PHYSIQUE-CHIMIE", "LABO 3"])
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines, pixels: image([maths, sport, physics]))),
                       ["1 08:00-10:00 Mathématiques", "2 13:30-16:30 EPS", "5 10:00-11:00 Physique-chimie"])
    }

    func testAdjacentBlocksOnWhiteWithBordersAnd55MinuteSlots() {
        let slots: [Double] = [8, 8 + 55.0 / 60, 9 + 50.0 / 60, 10 + 5.0 / 60, 11, 11 + 55.0 / 60]
        let a = Block(day: 3, from: slots[0], to: slots[1])
        let b = Block(day: 3, from: slots[1], to: slots[2])
        let c = Block(day: 3, from: slots[3], to: slots[5])
        let lines = dayTitles() + axis(slots, shift: 0.006) + inside(a, ["ANGLAIS LV1", "B. TEST"]) + inside(b, ["Philosophie"]) + inside(c, ["ESPAGNOL LV2"])
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines, pixels: image([a, b, c], bordered: true))),
                       ["3 08:00-08:55 Anglais LV1", "3 08:55-09:50 Philosophie", "3 10:05-11:55 Espagnol LV2"])
    }

    func testTwoHalfGroupsSideBySideAndWeeks() {
        let left = Block(day: 4, from: 14, to: 15, part: 0...0.5)
        let right = Block(day: 4, from: 14, to: 16, part: 0.5...1, color: (170, 220, 180))
        let lines = dayTitles() + axis([8, 10, 12, 14, 16, 18]) + inside(left, ["SVT", "Sem. A"]) + inside(right, ["Latin", "Q2"])
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines, pixels: image([left, right]))),
                       ["4 14:00-16:00 Latin B", "4 14:00-15:00 SVT A"])
    }

    func testHoursWrittenInTheCellsNeedNoImage() {
        let lines = dayTitles(["lun. 04/01", "mar. 05/01", "mer. 06/01", "jeu. 07/01", "ven. 08/01"])
            + [text("08:00 - 09:00", midX: 0.20, midY: 0.20), text("FRANCAIS", midX: 0.20, midY: 0.216), text("Prof. absent", midX: 0.20, midY: 0.232),
               text("13h30 à 15h30", midX: 0.88, midY: 0.55), text("Arts plastiques", midX: 0.88, midY: 0.566),
               text("12:00 - 13:00", midX: 0.88, midY: 0.45), text("Demi-pension", midX: 0.88, midY: 0.466)]
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines)), ["1 08:00-09:00 Français", "5 13:30-15:30 Arts plastiques"])
    }

    func testDayTitlesReadAsOneLineAndOneMissing() {
        let row = OCRTextLine(text: "lundi     mardi     mercredi  jeudi", minX: 0.17, minY: 0.06, width: 0.58, height: 0.012)
        let friday = Block(day: 5, from: 9, to: 11)
        let monday = Block(day: 1, from: 9, to: 10)
        let lines = [row] + axis([8, 9, 10, 11, 12]) + inside(friday, ["SES"]) + inside(monday, ["Histoire-Géographie"])
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines, pixels: image([friday, monday]))),
                       ["1 09:00-10:00 Histoire-géographie", "5 09:00-11:00 SES"])
    }

    func testWithoutImageTheHoursAroundTheTextAreAGuess() {
        let lines = dayTitles() + axis([8, 9, 10, 11, 12]) + [text("Musique", midX: 0.20, midY: y(9.5))]
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines)), ["1 09:00-10:00 Musique ?"])
    }

    func testDaysAsRowsHoursAcross() {
        func at(_ hour: Double) -> Double { return 0.15 + (hour - 8) * 0.08 }
        var lines: [OCRTextLine] = days.enumerated().map { text($0.element, midX: 0.06, midY: 0.2 + Double($0.offset) * 0.15) }
        lines += [8, 10, 12, 14, 16, 18].map { text("\($0)h", midX: at(Double($0)), midY: 0.08, width: 0.03) }
        lines += [text("Chimie", midX: at(9), midY: 0.35, width: 0.08), text("Amphi B", midX: at(9), midY: 0.366, width: 0.08)]
        var rgb: [UInt8] = [UInt8](repeating: 255, count: width * height * 3)
        for row in Int(0.30 * Double(height))..<Int(0.40 * Double(height)) {
            for column in Int(at(8) * Double(width))..<Int(at(10) * Double(width)) {
                rgb[(row * width + column) * 3] = 150
            }
        }
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines, pixels: PixelGrid(width: width, height: height, rgb: rgb))), ["2 08:00-10:00 Chimie"])
    }

    func testOneDayList() {
        let lines = [text("mardi 5 janvier", midX: 0.5, midY: 0.05, width: 0.4),
                     text("8h00", midX: 0.08, midY: 0.12, width: 0.08), text("MATHEMATIQUES", midX: 0.5, midY: 0.12, width: 0.3), text("MARTIN P.", midX: 0.5, midY: 0.14, width: 0.3),
                     text("10h00", midX: 0.08, midY: 0.20, width: 0.08), text("ANGLAIS LV1", midX: 0.5, midY: 0.20, width: 0.3),
                     text("11h00", midX: 0.08, midY: 0.28, width: 0.08)]
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines)), ["2 08:00-10:00 Mathématiques", "2 10:00-11:00 Anglais LV1"])
    }

    func testSeveralDaysStacked() {
        let lines = [text("Lundi", midX: 0.12, midY: 0.05), text("8h-10h Maths", midX: 0.3, midY: 0.08, width: 0.3),
                     text("10h15 - 12h15 Physique", midX: 0.3, midY: 0.11, width: 0.3),
                     text("Jeudi", midX: 0.12, midY: 0.2), text("14h à 16h", midX: 0.3, midY: 0.23, width: 0.2), text("Philosophie", midX: 0.3, midY: 0.25, width: 0.2)]
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines)),
                       ["1 08:00-10:00 Maths", "1 10:15-12:15 Physique", "4 14:00-16:00 Philosophie"])
    }

    func testTellsATimetableFromAWorkSchedule() {
        let school = dayTitles() + [text("MATHEMATIQUES", midX: 0.2, midY: 0.3), text("SVT", midX: 0.4, midY: 0.3), text("Anglais LV1", midX: 0.6, midY: 0.3)]
        let work = dayTitles() + [text("REPOS", midX: 0.2, midY: 0.3), text("9h-17h", midX: 0.4, midY: 0.3), text("Musique", midX: 0.6, midY: 0.3)]
        XCTAssertTrue(TimetablePhotoReader.looksLikeTimetable(school))
        XCTAssertFalse(TimetablePhotoReader.looksLikeTimetable(work))
    }

    func testAWorkScheduleOrAPlainTextGivesNothing() {
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: [text("Bonjour, à lundi", midX: 0.5, midY: 0.5)])), [])
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: dayTitles() + [text("Camille", midX: 0.05, midY: 0.3), text("REPOS", midX: 0.2, midY: 0.3)])), [])
    }

    func testWeeksCAndD() {
        let lines = [text("Lundi", midX: 0.12, midY: 0.05), text("8h-9h Chimie", midX: 0.3, midY: 0.08, width: 0.3), text("Sem. C", midX: 0.3, midY: 0.095),
                     text("10h-11h SVT", midX: 0.3, midY: 0.14, width: 0.3), text("(D)", midX: 0.3, midY: 0.155),
                     text("Jeudi", midX: 0.12, midY: 0.3), text("14h-15h Latin semaine c", midX: 0.3, midY: 0.33, width: 0.3)]
        XCTAssertEqual(summary(TimetablePhotoReader.read(lines: lines)), ["1 08:00-09:00 Chimie C", "1 10:00-11:00 SVT D", "4 14:00-15:00 Latin C"])
    }

    func testRoomsAndBuildingsAreNotWeekC() {
        let lines = [text("Lundi", midX: 0.12, midY: 0.05), text("8h-9h Chimie", midX: 0.3, midY: 0.08, width: 0.3), text("C204", midX: 0.3, midY: 0.095),
                     text("10h-11h SVT", midX: 0.3, midY: 0.14, width: 0.3), text("Bât C", midX: 0.3, midY: 0.155),
                     text("14h-15h Latin", midX: 0.3, midY: 0.2, width: 0.3), text("Bât.", midX: 0.3, midY: 0.215), text("C", midX: 0.3, midY: 0.23),
                     text("16h-17h Musique", midX: 0.3, midY: 0.3, width: 0.3), text("Semaine d'accueil", midX: 0.3, midY: 0.315, width: 0.3)]
        let found = TimetablePhotoReader.read(lines: lines)
        XCTAssertEqual(found.map { $0.course.week }, ["all", "all", "all", "all"])
        XCTAssertEqual(found.map { $0.course.room }, ["C204", "Bât C", "Bât. C", nil])
    }

    // MARK: Salle

    func testReadsTheRoom() {
        let cases: [String: String] = ["Salle B204": "B204", "salle n° 12": "12", "Amphi A": "Amphi A", "Labo 2": "Labo 2", "M. LEROY - C12": "C12",
                                       "Mme MOREAU - Atelier 1": "Atelier 1", "B204": "B204", "[A101]": "A101", "104": "104", "GYMNASE": "Gymnase"]
        for (text, room) in cases { XCTAssertEqual(TimetablePhotoReader.room(text)?.room, room, text) }
        for text in ["ANGLAIS LV1", "TD Algo gr. 3", "M. DURAND", "TSTI2D1", "Salle", "2I2D", "Mme PETIT"] { XCTAssertNil(TimetablePhotoReader.room(text), text) }
        XCTAssertEqual(TimetablePhotoReader.room("M. LEROY - C12")?.rest, "M. LEROY")
    }

    func testDayListKeepsTheRoomAndIsATimetable() {
        let page: [OCRTextLine] = [
            text("jeudi 17 septembre", midX: 0.5, midY: 0.05, width: 0.4), text("08:00 - 09:55", midX: 0.15, midY: 0.12, width: 0.2),
            text("HISTOIRE-GEO", midX: 0.2, midY: 0.14, width: 0.3), text("M. LEROY - C12", midX: 0.2, midY: 0.16, width: 0.3),
            text("10:10 - 12:00", midX: 0.15, midY: 0.22, width: 0.2), text("FRANCAIS", midX: 0.2, midY: 0.24, width: 0.3)
        ]
        let found = TimetablePhotoReader.read(lines: page)
        XCTAssertEqual(found.map { $0.course.subject }, ["Histoire-géo", "Français"])
        XCTAssertEqual(found.map { $0.course.room }, ["C12", nil])
        XCTAssertTrue(TimetablePhotoReader.looksLikeTimetable(page))
    }

    /// Les emplois du temps déjà enregistrés n'ont pas de salle : ils se relisent.
    func testTimetablesSavedBeforeRoomsStillLoad() throws {
        let old = Data("{\"courses\":[{\"id\":\"6F9619FF-8B86-D011-B42D-00C04FC964FF\",\"subject\":\"Maths\",\"weekday\":1,\"startMinutes\":480,\"endMinutes\":540,\"week\":\"all\"}],\"cancelled\":[]}".utf8)
        let timetable = try JSONDecoder().decode(SchoolTimetable.self, from: old)
        XCTAssertEqual(timetable.courses.first?.subject, "Maths")
        XCTAssertNil(timetable.courses.first?.room)
    }
}
