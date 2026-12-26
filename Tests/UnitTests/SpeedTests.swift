import XCTest
@testable import PersonalLifeTracker

/// Les raccourcis pris pour aller plus vite donnent exactement les mêmes réponses.
final class SpeedTests: XCTestCase {
    private var paris: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }

    func testMinuteStartMatchesTheCalendar() {
        let base: TimeInterval = 796_000_000
        for i in 0..<3000 {
            // Deux ans, changements d'heure compris, avec des fractions de seconde.
            let date: Date = Date(timeIntervalSinceReferenceDate: base + Double(i) * 21_137.37)
            let minute = SessionDurations.minute(of: date, calendar: paris)
            XCTAssertEqual(minute.start, paris.dateInterval(of: .minute, for: date)?.start)
            XCTAssertEqual(minute.ofDay, SessionDurations.minuteOfDay(date, calendar: paris))
        }
    }

    func testHolidaysAreTheSameTwice() {
        let first: [PublicHoliday] = SchoolCalendarRules.publicHolidays(year: 2027, calendar: paris)
        XCTAssertEqual(first.count, 11)
        XCTAssertEqual(first.map { $0.day }, SchoolCalendarRules.publicHolidays(year: 2027, calendar: paris).map { $0.day })
        var tokyo: Calendar = paris
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertNotEqual(first.map { $0.day }, SchoolCalendarRules.publicHolidays(year: 2027, calendar: tokyo).map { $0.day })
    }

    /// Un vieux planning ne change ni la bande des jours ni les dates.
    func testOldShiftsDoNotChangeTheDaysAhead() {
        let now: Date = paris.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!
        let near: [ShiftFact] = (0..<12).map { shift(now, $0) }
        let old: [ShiftFact] = (3..<300).map { shift(now, -$0) }
        let small: UpcomingInput = UpcomingInput(now: now, calendar: paris, planned: near)
        let big: UpcomingInput = UpcomingInput(now: now, calendar: paris, planned: old.reversed() + near)
        XCTAssertEqual(UpcomingRules.days(small), UpcomingRules.days(big))
        XCTAssertEqual(UpcomingRules.events(small), UpcomingRules.events(big))
        XCTAssertTrue(UpcomingRules.days(big).allSatisfy { $0.workMinutes == 180 })
    }

    /// La semaine calculée seule dit la même chose que dans le contrat entier.
    func testOneWeekMatchesTheWholeContract() {
        let start: Date = paris.date(from: DateComponents(year: 2026, month: 2, day: 11))!
        let end: Date = paris.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let now: Date = paris.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!
        let contract: HoursContractInput = HoursContractInput(weeklyMinutes: 780, start: start, end: end)
        for offset in 0..<330 where offset % 3 != 0 {
            let monday: Date = ContractHoursBalance.weekStart(of: paris.date(byAdding: .day, value: offset - 14, to: start)!, calendar: paris)
            let week: DateInterval = DateInterval(start: monday, end: ContractHoursBalance.addDays(7, to: monday, calendar: paris))
            let work: Date = monday.addingTimeInterval(Double(offset % 6) * 86_400 + 36_000)
            let sessions: [HoursSessionInput] = [HoursSessionInput(start: work, end: work.addingTimeInterval(18_000), minutes: 300)]
            let whole: WeekBalance? = ContractHoursBalance.report(contract: contract, sessions: sessions, planned: [], today: week.end, rule: .unknown,
                                                                  calendar: paris).weeks.first(where: { $0.weekStart == monday })
            let expected: HoursWeekTarget? = whole.flatMap { $0.quotaMinutes > 0 && $0.isComparable
                ? HoursWeekTarget(minutes: $0.quotaMinutes, isLackExcused: $0.isLackExcused) : nil }
            XCTAssertEqual(ContractHoursBalance.target(contract: contract, week: week, sessions: sessions, now: now, calendar: paris), expected)
        }
    }

    func testNumbersKeepTheirUnit() {
        XCTAssertEqual(DonneesText.kept("Jeudi 24 décembre, 7 h 35"), "Jeudi 24\u{00A0}décembre, 7\u{00A0}h\u{00A0}35")
        XCTAssertEqual(DonneesText.kept("Détection, à 12 m près"), "Détection, à 12\u{00A0}m près")
        XCTAssertEqual(DonneesText.kept("Encore 1 637,20 € brut"), "Encore 1 637,20\u{00A0}€ brut")
        XCTAssertEqual(DonneesText.kept("environ 20 min)."), "environ 20\u{00A0}min).")
        XCTAssertEqual(DonneesText.kept("Rien de prévu"), "Rien de prévu")
        XCTAssertEqual(DonneesText.kept("Départ à 16:30. 1 session à confirmer"), "Départ à 16:30. 1\u{00A0}session à confirmer")
        XCTAssertEqual(DonneesText.kept("correspondance 4 sur 5"), "correspondance 4\u{00A0}sur\u{00A0}5")
        XCTAssertEqual(DonneesText.kept("Libre dès samedi 21:00 et dimanche"), "Libre dès samedi 21:00 et dimanche")
        XCTAssertEqual(DonneesText.kept("Le 4 et le 5 à pied"), "Le 4 et le 5 à pied")
        XCTAssertEqual(DonneesText.kept("Quelle question ?"), "Quelle question\u{00A0}?")
        XCTAssertEqual(DonneesText.kept("Choisis « Toujours »"), "Choisis «\u{00A0}Toujours\u{00A0}»")
        XCTAssertEqual(DonneesText.kept(""), "")
    }

    @MainActor
    func testMemoOnlyWorksWhenSomethingChanges() {
        let memo: Memo<Int, String> = Memo()
        var runs: Int = 0
        func read(_ key: Int) -> String { return memo(key) { runs += 1; return "\(key)" } }
        XCTAssertEqual(read(1), "1")
        XCTAssertEqual(read(1), "1")
        XCTAssertEqual(runs, 1)
        XCTAssertEqual(read(2), "2")
        XCTAssertEqual(runs, 2)
    }

    @MainActor
    func testMemoForgetsWhenWhatItReadChanges() async throws {
        let source: MemoPulse = MemoPulse()
        let memo: Memo<Int, Int> = Memo()
        XCTAssertEqual(memo(0) { source.beats }, 0)
        source.beats = 7
        for _ in 0..<20 { await Task.yield() }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(memo(0) { source.beats }, 7)
    }

    func testWritingAFileOrASettingIsNoticed() {
        let before: Int = DataRevision.shared.current
        let folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        JSONFileStore<Int>(fileName: "x.json", directory: folder).save(3)
        XCTAssertGreaterThan(DataRevision.shared.current, before)
        try? FileManager.default.removeItem(at: folder)
    }

    private func shift(_ now: Date, _ offset: Int) -> ShiftFact {
        let day: Date = paris.date(byAdding: .day, value: offset, to: paris.startOfDay(for: now))!
        let start: Date = paris.date(bySettingHour: 18, minute: 0, second: 0, of: day)!
        return ShiftFact(start: start, end: start.addingTimeInterval(3 * 3600), activity: .work)
    }

    /// Gardé tant que la clé est la même, refait dès qu'une donnée ou le moment change.
    func testKeptRunsAgainOnlyForAnotherKey() {
        let kept: Kept<SlowKey, Int> = Kept()
        var runs: Int = 0
        var facts: AppFacts = AppFacts()
        let calendar: Calendar = Calendar(identifier: .gregorian)
        let start: Date = Date(timeIntervalSinceReferenceDate: 900 * 1000)
        func ask(_ seconds: Double) -> Int {
            return kept(SlowKey(facts, now: start.addingTimeInterval(seconds), every: 900, calendar: calendar)) {
                runs += 1
                return runs
            }
        }
        XCTAssertEqual(ask(0), 1)
        XCTAssertEqual(ask(899), 1)
        XCTAssertEqual(ask(900), 2)
        facts.sessions = [SessionFact(start: start, end: start.addingTimeInterval(3600))]
        XCTAssertEqual(ask(901), 3)
        XCTAssertEqual(ask(902), 3)
    }

    func testSourceNamesStayWhole() {
        XCTAssertEqual(DonneesText.wholeSource("Arrêt maladie (service-public F3053)"), "Arrêt maladie (service\u{2011}public\u{00A0}F3053)")
        XCTAssertEqual(DonneesText.wholeSource("Légifrance"), "Légifrance")
        XCTAssertTrue(DonneesText.kept("Source : L3123-29 : +10 % jusqu'à 1/10").contains("+10\u{00A0}%"))
    }
}
