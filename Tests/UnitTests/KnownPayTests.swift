import XCTest
@testable import PersonalLifeTracker

/// Ce que l'app sait doit se voir : pause payée, majoration à choisir, fichier de paie complet.
final class KnownPayTests: XCTestCase {
    private let cal: Calendar = {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        return c
    }()

    private func day(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)) ?? Date()
    }

    /// Le fichier du dépôt, lu tel quel : le bundle n'existe pas partout où ces tests tournent.
    private var foodPack: ConventionPack {
        let root: URL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data: Data = (try? Data(contentsOf: root.appendingPathComponent("App/Resources/reference/convention_directory.json"))) ?? Data()
        let all: [ConventionPack] = (try? JSONDecoder().decode([ConventionPack].self, from: data)) ?? []
        return all.first { $0.idcc == "2216" } ?? ConventionPack(id: "x", name: "x", summary: "", sourceNote: "", rules: ConventionRules())
    }

    func testThePaidBreakOfTheConventionIsOfferedOnce() {
        let pack: ConventionPack = foodPack
        XCTAssertEqual(pack.premiums.map { $0.name }, ["Pause payée"])
        XCTAssertEqual(PackPremium.missing(pack.premiums, in: []).count, 1)
        let mine: PayPremium = PayPremium(employerKey: "k", name: "pause payee")
        XCTAssertTrue(PackPremium.missing(pack.premiums, in: [mine]).isEmpty)
    }

    func testThePaidBreakAddsFivePercent() {
        guard let one = foodPack.premiums.first?.premium(for: "k") else { return XCTFail("La pause payée a disparu du pack") }
        let paid: PremiumsResult = PayRules.premiums([one], periodStart: day(11, 1), periodEnd: day(12, 1), intervals: [], segments: [], grossBaseCents: 40_000, calendar: cal)
        XCTAssertEqual(paid.grossCents, 2_000)
        XCTAssertTrue(paid.notCounted.isEmpty)
    }

    func testAPremiumWithoutSourceIsRefused() {
        var pack: ConventionPack = foodPack
        pack.premiums = [PackPremium(name: "Pause payée", percent: 5, note: nil, source: "")]
        XCTAssertFalse(ConventionPackValidator.validate(pack).isEmpty)
    }

    func testAWorkedSundayWaitsForYourChoice() {
        let pack: ConventionPack = foodPack
        let sunday: Date = day(11, 22)
        XCTAssertEqual(OpenRates.waiting(days: [sunday], rules: pack.rules, pack: pack, calendar: cal), [.sunday])
        XCTAssertTrue(OpenRates.waiting(days: [day(11, 23)], rules: pack.rules, pack: pack, calendar: cal).isEmpty)
        let nothing: ConventionRules = OpenRates.nothing(.sunday, in: pack.rules)
        XCTAssertTrue(OpenRates.waiting(days: [sunday], rules: nothing, pack: pack, calendar: cal).isEmpty)
        XCTAssertTrue(ConventionPackValidator.validate(rules: nothing).isEmpty)
    }

    func testAWorkedHolidayWaitsForYourChoice() {
        let pack: ConventionPack = foodPack
        // Mercredi 11 novembre.
        XCTAssertEqual(OpenRates.waiting(days: [day(11, 11)], rules: pack.rules, pack: pack, calendar: cal), [.publicHoliday])
        XCTAssertTrue(OpenRates.waiting(days: [day(5, 1)], rules: pack.rules, pack: pack, calendar: cal).isEmpty)
        let picked: ConventionRules = OpenRates.nothing(.publicHoliday, in: pack.rules)
        XCTAssertTrue(OpenRates.waiting(days: [day(11, 11)], rules: picked, pack: pack, calendar: cal).isEmpty)
    }

    func testNothingWaitsWithoutChoices() {
        let pack: ConventionPack = ConventionPack(id: "x", name: "x", summary: "", sourceNote: "", rules: ConventionRules())
        XCTAssertTrue(OpenRates.waiting(days: [day(11, 22), day(11, 11)], rules: pack.rules, pack: pack, calendar: cal).isEmpty)
    }

    func testTheFileHasTheTotalOfTheScreen() throws {
        let result: PayMonthResult = PayCalculator.month(year: 2026, month: 11, sessions: [PaySessionInput(start: day(11, 22, 9), end: day(11, 22, 13))],
                                                         rates: [PayRateEntry(effectiveDate: day(11, 1), hourlyGross: 10)], base: .fullHours,
                                                         netRatio: PayMath.decimal(0.8), now: day(11, 30), calendar: cal)
        let total: PayExportTotal = PayExportTotal(extras: [PayExportExtra(label: "Majoration, dimanche", seconds: 14_400, cents: 1_200),
                                                            PayExportExtra(label: "Prime, Pause payée (brut)", seconds: nil, cents: 260)],
                                                   grossCents: 5_460, netCents: 4_368)
        let doc: PayExportDocument = PayExport.makeDocument(result: result, total: total, currencyCode: "EUR", exportedAt: day(11, 30), calendar: cal)
        let lines: [String] = PayExport.csv(doc).components(separatedBy: PayExport.csvLineBreak)
        XCTAssertTrue(lines.contains("Majoration, dimanche;4,00;12,00"))
        XCTAssertTrue(lines.contains("Prime, Pause payée (brut);;2,60"))
        XCTAssertTrue(lines.contains("Brut estimé total;54,60"))
        XCTAssertEqual(try PayExport.decodeJSON(PayExport.encodeJSON(doc)).extras, total.extras)
    }

    func testAnOldFileStillOpens() throws {
        let result: PayMonthResult = PayCalculator.month(year: 2026, month: 11, sessions: [], rates: [], base: .exact,
                                                         netRatio: PayMath.decimal(0.8), now: day(11, 30), calendar: cal)
        let doc: PayExportDocument = PayExport.makeDocument(result: result, currencyCode: "EUR", exportedAt: day(11, 30), calendar: cal)
        let old: Data = try PayExport.encodeJSON(doc)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("extras"))
        XCTAssertNil(try PayExport.decodeJSON(old).extras)
    }
}
