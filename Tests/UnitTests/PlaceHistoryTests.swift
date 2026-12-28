import XCTest
@testable import PersonalLifeTracker

/// Fiche d'un lieu : ses semaines en barres, et toutes ses sessions rangées par mois.
final class PlaceHistoryTests: XCTestCase {
    private let cal: Calendar = {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        c.locale = Locale(identifier: "fr_FR")
        return c
    }()

    private func at(_ month: Int, _ day: Int, _ hour: Int = 8) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)) ?? Date.distantPast
    }

    private func item(_ month: Int, _ day: Int, hours: Int = 5, isCounted: Bool = true) -> PlaceHistoryItem {
        return PlaceHistoryItem(id: UUID(), start: at(month, day), seconds: hours * 3600, isCounted: isCounted)
    }

    func testSessionsAreGroupedByMonthNewestFirst() {
        let old: PlaceHistoryItem = item(11, 30)
        let mid: PlaceHistoryItem = item(12, 12, hours: 8)
        let waiting: PlaceHistoryItem = item(12, 28, hours: 8, isCounted: false)
        let months: [PlaceMonth] = PlaceHistory.months([mid, waiting, old], calendar: cal)
        XCTAssertEqual(months.map { $0.start }, [at(12, 1, 0), at(11, 1, 0)])
        XCTAssertEqual(months.map { $0.seconds }, [8 * 3600, 5 * 3600])
        XCTAssertEqual(months.first?.ids, [waiting.id, mid.id])
        XCTAssertEqual(PlaceHistory.months([], calendar: cal), [])
    }

    func testWeeksStartAtTheFirstOneWorked() {
        let items: [PlaceHistoryItem] = [item(12, 12, hours: 8), item(12, 19, hours: 8), item(12, 20), item(12, 27), item(12, 28, hours: 8)]
        let weeks: [PlaceWeek] = PlaceHistory.weeks(items, now: at(12, 28, 21), calendar: cal)
        XCTAssertEqual(weeks.map { $0.start }, [at(12, 7, 0), at(12, 14, 0), at(12, 21, 0), at(12, 28, 0)])
        XCTAssertEqual(weeks.map { $0.seconds / 3600 }, [8, 13, 5, 8])
    }

    func testUsualLengthNeedsThreeOtherSessions() {
        let mine: PlaceHistoryItem = item(12, 28, hours: 9)
        let others: [PlaceHistoryItem] = [item(12, 12, hours: 8), item(12, 20), item(12, 27)]
        XCTAssertNil(PlaceHistory.usualSeconds(Array(others.prefix(2)) + [mine], besides: mine.id))
        XCTAssertEqual(PlaceHistory.usualSeconds(others + [mine], besides: mine.id), 5 * 3600)
        // Une session oubliée ouverte toute une nuit ne change pas l'habitude ; une session à confirmer ne compte pas.
        XCTAssertEqual(PlaceHistory.usualSeconds(others + [item(12, 26, hours: 20), mine], besides: mine.id), Int(6.5 * 3600))
        XCTAssertEqual(PlaceHistory.usualSeconds(others + [item(12, 26, hours: 20, isCounted: false)], besides: mine.id), 5 * 3600)
    }

    /// La fiche disait 13 h 49 et la liste 12 h 35 : la session en cours manquait dans la liste.
    func testTheSessionInProgressIsInTheTotalsOnly() {
        let running: PlaceHistoryItem = PlaceHistoryItem(id: UUID(), start: at(12, 28, 18), seconds: 3600, isCounted: true, isRunning: true)
        let done: [PlaceHistoryItem] = [item(12, 12), item(12, 20), item(12, 27)]
        XCTAssertEqual(PlaceHistory.months(done + [running], calendar: cal).map { $0.seconds }, [16 * 3600])
        XCTAssertEqual(PlaceHistory.weeks(done + [running], now: at(12, 28, 21), calendar: cal).last?.seconds, 3600)
        XCTAssertEqual(PlaceHistory.usualSeconds(done + [running], besides: UUID()), 5 * 3600)
    }

    func testOneWeekAloneShowsNoChart() {
        XCTAssertEqual(PlaceHistory.weeks([item(12, 28)], now: at(12, 28, 21), calendar: cal), [])
        XCTAssertEqual(PlaceHistory.weeks([item(12, 28), item(12, 20, isCounted: false)], now: at(12, 28, 21), calendar: cal), [])
        // Une semaine sans rien au milieu reste, à zéro.
        XCTAssertEqual(PlaceHistory.weeks([item(12, 28), item(12, 12)], now: at(12, 28, 21), calendar: cal).map { $0.seconds / 3600 }, [5, 0, 0, 5])
    }
}
