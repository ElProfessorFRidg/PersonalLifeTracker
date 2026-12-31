import XCTest
@testable import PersonalLifeTracker

/// Plannings Excel : un vrai fichier .xlsx compressé (noms inventés), des tableaux .csv et des fichiers abîmés.
final class SpreadsheetPlanningTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        c.locale = Locale(identifier: "fr_FR")
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()

    private var now: Date { return makeDate(cal, 2026, 12, 23, 7, 0) }

    /// « S53 » : titre fusionné, lundi 28/12 au dimanche 03/01 en colonnes, trois personnes en rangées. « Archives » est masquée.
    private let workbook: Data = Data(base64Encoded:
        "UEsDBBQAAAAIAAAAIVyNLLqFWQAAAH4AAAAPAAAAeGwvd29ya2Jvb2sueG1ssynPL8pOys/PVqjIzckrtiqyVSpSsrMpzkhNLSmG0gp5ibmptkqORckZmWWp" +
        "xUoKxSWJJUCBjMyUlNQ8JYUiq8wUW6VEJX1U9cGmxjC5JJCcPsxQfZiddgBQSwMEFAAAAAgAAAAhXG6bcwhDAAAAiQAAABoAAAB4bC9fcmVscy93b3JrYm9v" +
        "ay54bWwucmVsc7MJSs1JLMnMzyvOyCwotrNB5ip4ptgqJSophCQWpaeW2CqV5xdlF2ekppYU64MpQ72K3BwlfSyaknBrMoJp0ke1GQBQSwMEFAAAAAgAAAAh" +
        "XNzvexg6AAAAVQAAABgAAAB4bC93b3Jrc2hlZXRzL3NoZWV0MS54bWyzKc8vyi7OSE0tsbMBUy6JJYl2NkX55QpFtkqGSnY2ySCGI4hVZmdoo19mZ6OfDMRA" +
        "FUASSYs+wiQAUEsDBBQAAAAIAAAAIVxism308wAAAFAEAAAYAAAAeGwvd29ya3NoZWV0cy9zaGVldDIueG1sfZRrDoIwEISvQnqBCrQopjRRntcwpGqixqQQ" +
        "vL48Yt1uYH+QlnwzS2dbqj5v++juxvRazUNx6S9a2fcnsBkLmVbtNDmFLOgz1o3vg94pPmjF2/EZdU4c/cTniAXdYh60SOKDcIaZ55hLnxeYJz4vMd/7vML8" +
        "4PMa89TnDeLpRuDYdScG3Qn9YmfIcCMgw00gfCXhqwhWEzWbdZ8XWLjAAogjFBgytHM5wQqxvfCSYBVk6CTUhK9ZZ15g6QJLII5RYLn9kVxuL64gWEnUrAhW" +
        "S2KH131LYA5+/pexN5Ob57MD88Ca63QPHJuQ8VEPRfx/iXwBUEsDBBQAAAAIAAAAIVyNSBcabAAAAN0AAAAUAAAAeGwvc2hhcmVkU3RyaW5ncy54bWyzKS4u" +
        "sbMpzrSzKbELyEnMy8vMS1coTs1NzMxLVTA1ttEHyuqDpCFK/BJTMhMVglCFi0AyPpkQwSIoPy9RwRkugmRCSH6ughO6sZYZuobmGeiiQakF+cXogobGGbpG" +
        "BhhqLYAmGCGJ6oP8BQBQSwMEFAAAAAgAAAAhXNFZwq9lAAAAsAAAAA0AAAB4bC9zdHlsZXMueG1ssykuqcxJDc5ITS2xs8krzXXLLSmGMRQglGeKrZKhmYmS" +
        "Qlp+UW5iiXN+SqqtUrSKromBc2wKEMQopKTo5+Yq6dvZ6MNNSE7NyYlIAzIq0pCMMQApQhEBGYwuZgRWpg83Qh/JjQBQSwECFAMUAAAACAAAACFcjSy6hVkA" +
        "AAB+AAAADwAAAAAAAAAAAAAAgAEAAAAAeGwvd29ya2Jvb2sueG1sUEsBAhQDFAAAAAgAAAAhXG6bcwhDAAAAiQAAABoAAAAAAAAAAAAAAIABhgAAAHhsL19y" +
        "ZWxzL3dvcmtib29rLnhtbC5yZWxzUEsBAhQDFAAAAAgAAAAhXNzvexg6AAAAVQAAABgAAAAAAAAAAAAAAIABAQEAAHhsL3dvcmtzaGVldHMvc2hlZXQxLnht" +
        "bFBLAQIUAxQAAAAIAAAAIVxism308wAAAFAEAAAYAAAAAAAAAAAAAACAAXEBAAB4bC93b3Jrc2hlZXRzL3NoZWV0Mi54bWxQSwECFAMUAAAACAAAACFcjUgX" +
        "GmwAAADdAAAAFAAAAAAAAAAAAAAAgAGaAgAAeGwvc2hhcmVkU3RyaW5ncy54bWxQSwECFAMUAAAACAAAACFc0VnCr2UAAACwAAAADQAAAAAAAAAAAAAAgAE4" +
        "AwAAeGwvc3R5bGVzLnhtbFBLBQYAAAAABgAGAI4BAADIAwAAAAA=") ?? Data()

    private func table(_ sheet: SpreadsheetSheet, _ names: [String]) -> ScheduleParseResult? {
        if case .table(let table) = SpreadsheetPlanning.read(sheet, names: names, now: now, calendar: cal) { return table }
        return nil
    }

    private func text(_ shift: ParsedShift) -> String {
        let c: DateComponents = cal.dateComponents([.day, .month], from: shift.day)
        return "\(c.day ?? 0)/\(c.month ?? 0) \(shift.startMinutes)-\(shift.endMinutes)"
    }

    func testReadsAnExcelWorkbook() throws {
        let sheets = SpreadsheetReader.sheets(workbook)
        XCTAssertEqual(sheets.map { $0.name }, ["S53"], "une feuille masquée ne se lit pas")
        let sheet = try XCTUnwrap(sheets.first)
        XCTAssertEqual(sheet.cells.first { $0.row == 2 }?.text, "lundi 28/12/2026")
        XCTAssertEqual(sheet.cells.first { $0.row == 1 }?.lastColumn, 8)
        let mine = try XCTUnwrap(table(sheet, ["Lina"]))
        XCTAssertEqual(mine.rowNames, ["Nadia R", "Lina C", "Tom B"])
        XCTAssertEqual(mine.shifts.map(text), ["28/12 780-1200", "29/12 780-1200", "1/1 480-720"])
        XCTAssertEqual(mine.restDays.count, 4)
    }

    func testAnUnknownNameNeverTakesAColleagueShift() throws {
        let sheet = try XCTUnwrap(SpreadsheetReader.sheets(workbook).first)
        let nobody = try XCTUnwrap(table(sheet, []))
        XCTAssertNil(nobody.chosenRowIndex)
        XCTAssertTrue(nobody.shifts.isEmpty)
        XCTAssertTrue(SpreadsheetPlanning.isTeamTable(sheet, names: [], now: now, calendar: cal))
    }

    func testStartAndEndInTwoColumnsPerDay() throws {
        let csv = """
        Semaine du 28/12/2026
        ;lundi 28/12/2026;;mardi 29/12/2026;;mercredi 30/12/2026;
        ;Début;Fin;Début;Fin;Début;Fin
        Nadia R;09:00;17:00;;;;
        Lina C;13:00;20:00;;;08:00;12:00
        """
        let sheet = SpreadsheetSheet(csv: csv)
        let mine = try XCTUnwrap(table(sheet, ["Lina"]))
        XCTAssertEqual(mine.rowNames, ["Nadia R", "Lina C"])
        XCTAssertEqual(mine.shifts.map(text), ["28/12 780-1200", "30/12 480-720"])
        XCTAssertTrue(try XCTUnwrap(table(sheet, [])).shifts.isEmpty)
    }

    /// Matin et après-midi, quatre colonnes par jour.
    func testTwoShiftsPerDayInFourColumns() throws {
        let csv = """
        ;lundi 28/12/2026;;;;mardi 29/12/2026;;;;mercredi 30/12/2026;;;
        ;Arrivée;Départ;Arrivée;Départ;Arrivée;Départ;Arrivée;Départ;Arrivée;Départ;Arrivée;Départ
        Nadia R;09:00;12:00;14:00;18:00;;;;;9h;12h;;
        Lina C;8h30;12h;14h;17h;;;13h;20h;;;;
        Tom B;;;;;9h;12h;;;10h;13h;14h;19h
        """
        let mine = try XCTUnwrap(table(SpreadsheetSheet(csv: csv), ["Lina"]))
        XCTAssertEqual(mine.shifts.map(text), ["28/12 510-720", "28/12 840-1020", "29/12 780-1200"])
    }

    func testOnlyTheWeeksToComeAreProposed() {
        func week(_ days: [String], name: String) -> SpreadsheetSheet {
            var sheet = SpreadsheetSheet(csv: "Nom;" + days.joined(separator: ";") + "\nNadia R;9h-17h;Repos;9h-13h\nLina C;Repos;14h-20h;8h-12h")
            sheet = SpreadsheetSheet(name: name, cells: sheet.cells)
            return sheet
        }
        let old = week(["lundi 07/12/2026", "mardi 08/12/2026", "mercredi 09/12/2026"], name: "S50")
        let next = week(["lundi 04/01/2027", "mardi 05/01/2027", "mercredi 06/01/2027"], name: "S1")
        let current = week(["lundi 21/12/2026", "mardi 22/12/2026", "mercredi 23/12/2026"], name: "S52")
        XCTAssertEqual(SpreadsheetPlanning.useful([old, next, current], names: ["Lina"], now: now, calendar: cal).map { $0.name }, ["S52", "S1"])
        XCTAssertEqual(SpreadsheetPlanning.useful([old], names: ["Lina"], now: now, calendar: cal).map { $0.name }, ["S50"])
        XCTAssertTrue(SpreadsheetPlanning.useful([SpreadsheetSheet(csv: "Budget;120\nCourses;45")], names: ["Lina"], now: now, calendar: cal).isEmpty)
    }

    func testListKeepsTheWeeksToCome() {
        let sheet = SpreadsheetSheet(csv: "Nom;Date;Début;Fin\nLina;02/11/2026;9h;12h\nLina;28/12/2026;9h;12h\nTom;28/12/2026;12h;18h")
        guard case .list(let mine) = SpreadsheetPlanning.read(sheet, names: ["Lina"], now: now, calendar: cal) else { return XCTFail("liste attendue") }
        XCTAssertEqual(mine.events.map { $0.start }, [makeDate(cal, 2026, 12, 28, 9, 0)])
        guard case .list(let unknown) = SpreadsheetPlanning.read(sheet, names: [], now: now, calendar: cal) else { return XCTFail("liste attendue") }
        XCTAssertEqual(unknown.people, ["Lina", "Tom"])
        XCTAssertTrue(unknown.events.isEmpty)
    }

    func testCellFormats() {
        XCTAssertEqual(SpreadsheetReader.format("[$-40C]dddd\\ dd/mm"), .date)
        XCTAssertEqual(SpreadsheetReader.format("jj/mm/aaaa"), .date)
        XCTAssertEqual(SpreadsheetReader.format("hh:mm"), .time)
        XCTAssertEqual(SpreadsheetReader.format("[h]:mm"), .duration)
        XCTAssertEqual(SpreadsheetReader.format("dd/mm/yyyy hh:mm"), .dateTime)
        XCTAssertEqual(SpreadsheetReader.format("mmmm yyyy"), .month)
        XCTAssertEqual(SpreadsheetReader.format("0.00\"h\""), .plain)
        XCTAssertEqual(SpreadsheetReader.format("General"), .plain)
    }

    func testQuotedCells() {
        XCTAssertEqual(SpreadsheetSheet(csv: "\"Nom, prénom\",\"9h\n12h\"\nLina,8h").cells.map { $0.text }, ["Nom, prénom", "9h\n12h", "Lina", "8h"])
    }

    /// Un téléchargement coupé ou abîmé ne fait jamais planter l'app.
    func testBrokenFilesAreRefused() {
        XCTAssertTrue(SpreadsheetReader.sheets(Data()).isEmpty)
        XCTAssertTrue(SpreadsheetReader.sheets(Data("pas un classeur".utf8)).isEmpty)
        let good: [UInt8] = [UInt8](workbook)
        XCTAssertTrue(SpreadsheetReader.sheets(Data(good.prefix(good.count / 2))).isEmpty)
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(n))
        }
        var count: Int = 0
        for _ in 0..<300 {
            var bytes: [UInt8] = good
            for _ in 0..<4 { bytes[next(bytes.count)] = UInt8(next(256)) }
            count += SpreadsheetReader.sheets(Data(bytes)).count
        }
        XCTAssertLessThanOrEqual(count, 600)
    }
}
