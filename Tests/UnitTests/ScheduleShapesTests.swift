import XCTest
@testable import PersonalLifeTracker

/// Formes de tableaux rencontrées dans les vrais plannings, avec des noms inventés : week-end seul, créneaux en rangées, codes, exports.
final class ScheduleShapesTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        c.locale = Locale(identifier: "fr_FR")
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()

    private let team: String = ";Lundi 28/12;Mardi 29/12;Mercredi 30/12\n"

    private func table(_ csv: String, _ names: [String] = ["Lina"], codes: [String: [ShiftTimeRange]] = [:]) -> ScheduleParseResult? {
        let reading = SpreadsheetPlanning.read(SpreadsheetSheet(csv: csv), names: names, now: makeDate(cal, 2026, 12, 23, 7, 0), calendar: cal, codes: codes)
        if case .table(let table) = reading { return table }
        return nil
    }

    private func shifts(_ csv: String, codes: [String: [ShiftTimeRange]] = [:]) -> [String] {
        return (table(csv, codes: codes)?.shifts ?? []).map { (s: ParsedShift) -> String in
            return "\(cal.component(.day, from: s.day)) \(Formatting.clock(minutesFromMidnight: s.startMinutes))-\(Formatting.clock(minutesFromMidnight: s.endMinutes % 1440))"
        }
    }

    /// Avant, les deux créneaux tombaient le dimanche.
    func testWeekendOnlyTeam() {
        let csv = ";Samedi 26/12;Dimanche 27/12\nNadia;9h-17h;Repos\nLina;13h-20h;9h-13h\nTom;Repos;14h-19h"
        XCTAssertEqual(shifts(csv), ["26 13:00-20:00", "27 09:00-13:00"])
        XCTAssertEqual(table(csv, [])?.failure, .nameNotFound)
        XCTAssertEqual(shifts(";Nadia;Lina;Tom\nSamedi 26/12;9h-17h;13h-20h;Repos\nDimanche 27/12;Repos;9h-13h;14h-19h"),
                       ["26 13:00-20:00", "27 09:00-13:00"])
    }

    func testNamesInsideTheCells() {
        XCTAssertEqual(shifts("Créneau;Lundi 28/12;Mardi 29/12;Mercredi 30/12\n9h-13h;Nadia, Lina;Tom;Lina\n13h-20h;Tom;Lina;Nadia + Tom"),
                       ["28 09:00-13:00", "29 13:00-20:00", "30 09:00-13:00"])
        XCTAssertEqual(shifts(team + "Caisse 9h-13h;Nadia;Tom;Lina\nRayon 14h-20h;Lina;Nadia;Tom"), ["28 14:00-20:00", "30 09:00-13:00"])
        // Heure par heure : un seul créneau continu.
        XCTAssertEqual(shifts(team + "8h-9h;Lina;;Tom\n9h-10h;Lina;Tom;Tom\n10h-11h;Lina;Tom;Lina\n11h-12h;;Tom;Lina"), ["28 08:00-11:00", "30 10:00-12:00"])
        XCTAssertEqual(table("Créneau;Lundi 28/12;Mardi 29/12\n9h-13h;Nadia et Lina;Tom", [])?.rowNames, ["Nadia", "Lina", "Tom"])
        XCTAssertEqual(ScheduleSlotReader.names("Lina, Tom B. + Karim (fermeture)\nRepos"), ["Lina", "Tom B", "Karim"])
    }

    func testCodesExplainedOnThePage() {
        XCTAssertEqual(shifts(team + "Lina;M;N;CP\nTom;N;M;M\nM : 6h-14h  S : 14h-22h  N : 22h-6h"), ["28 06:00-14:00", "29 22:00-06:00"])
        let cells = team + "Lina;M1;Soir;R\nTom;S;M1;M1\n;;;\nM1;6h-14h;;\nSoir;14h - 22h30;;"
        XCTAssertEqual(shifts(cells), ["28 06:00-14:00", "29 14:00-22:30"])
        XCTAssertEqual(table(cells)?.rowNames, ["Lina", "Tom"], "la légende n'est pas une personne")
    }

    /// Calendrier du mois avec un code par jour, comme à l'hôpital ou à l'usine.
    func testMonthFilledWithCodes() {
        var csv = "Janvier 2027\nLun;Mar;Mer;Jeu;Ven;Sam;Dim\n"
        let codes = ["M", "M", "S", "N", "R", "R", "R"]
        for week in 0..<5 {
            let days: [Int] = (0..<7).map { week * 7 + $0 - 3 }
            csv += days.map { (1...31).contains($0) ? "\($0)" : "" }.joined(separator: ";") + "\n"
            csv += days.enumerated().map { (1...31).contains($0.element) ? codes[$0.offset] : "" }.joined(separator: ";") + "\n"
        }
        let unknown = table(csv)
        XCTAssertEqual(unknown?.unreadable.count, 16)
        XCTAssertEqual(unknown?.shifts.count, 0)
        let known = shifts(csv + "M = 6h-14h;S = 14h-22h;N = 22h-6h")
        XCTAssertEqual(known.count, 16)
        XCTAssertEqual(known.first, "4 06:00-14:00")
        XCTAssertEqual(known.last, "28 22:00-06:00")
    }

    func testUnknownCodesAreAskedThenRemembered() throws {
        let csv = team + "Lina;M;S;M\nTom;S;M;M"
        XCTAssertEqual(table(csv)?.shifts.count, 0)
        XCTAssertEqual(table(csv)?.unreadable.map { $0.rawText }, ["M", "S", "M"])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ScheduleShapesTests"))
        defaults.removePersistentDomain(forName: "ScheduleShapesTests")
        ShiftCodes.save(["M": [ShiftTimeRange(startMinutes: 360, endMinutes: 840, crossesMidnight: false)],
                         "S": [ShiftTimeRange(startMinutes: 1320, endMinutes: 1800, crossesMidnight: true)]], defaults)
        XCTAssertEqual(shifts(csv, codes: ShiftCodes.saved(defaults)), ["28 06:00-14:00", "29 22:00-06:00", "30 06:00-14:00"])
        defaults.removePersistentDomain(forName: "ScheduleShapesTests")
    }

    func testCodeKeys() {
        XCTAssertEqual(ShiftCodes.key(" m1 "), "M1")
        XCTAssertEqual(ShiftCodes.key("Matin."), "MATIN")
        XCTAssertNil(ShiftCodes.key("9h-12h"))
        XCTAssertNil(ShiftCodes.key("35"))
        XCTAssertNil(ShiftCodes.key("Réunion de toute l'équipe"))
        XCTAssertNil(ShiftCodes.decode("840-360"))
    }

    /// « 8,5-12 » se lisait 5h-12h sans prévenir.
    func testDecimalHours() {
        XCTAssertEqual(shifts(team + "Lina;9-13;13.30-20;8,5-12\nTom;9-12;;"), ["28 09:00-13:00", "29 13:30-20:00", "30 08:30-12:00"])
        XCTAssertEqual(ScheduleTextParser.parseRanges(in: "8,25-12,75"), [ShiftTimeRange(startMinutes: 495, endMinutes: 765, crossesMidnight: false)])
    }

    func testExportWithDayAndHourInOneCell() {
        let csv = "Salarié;Début;Fin\nLina;28/12/2026 22:00:00;29/12/2026 06:00:00\nTom;28/12/2026 12:00;28/12/2026 20:00"
        let mine = EchCSVReader.read(csv, calendar: cal, now: makeDate(cal, 2026, 12, 23, 7, 0), names: ["Lina"])
        XCTAssertEqual(mine.events.map { $0.start }, [makeDate(cal, 2026, 12, 28, 22, 0)])
        XCTAssertEqual(mine.events.map { $0.end }, [makeDate(cal, 2026, 12, 29, 6, 0)])
        XCTAssertNil(EchCSVReader.parseDay("5-12", calendar: cal), "des heures, pas le 5 décembre")
    }
}
