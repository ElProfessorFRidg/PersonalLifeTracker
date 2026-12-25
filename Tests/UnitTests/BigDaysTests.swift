import XCTest
@testable import PersonalLifeTracker

/// Le jour J. 2026-11-16 est un lundi.
private extension BigDay {
    func moved(to date: Date) -> BigDay {
        var copy: BigDay = self
        copy.date = date
        return copy
    }
}

final class BigDaysTests: XCTestCase {
    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        c.firstWeekday = 2
        return c
    }

    private func at(_ d: Int, _ h: Int = 0) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h)) ?? Date(timeIntervalSince1970: 0)
    }

    private var now: Date { return at(16, 10) }

    private func big(_ name: String, _ d: Int) -> BigDay { return BigDay(id: name, name: name, date: at(d)) }

    func testTheNextOneComesFirstThenThePast() {
        let data: BigDaysData = BigDaysData(days: [big("Loin", 28), big("Vieux", 2), big("Hier", 15), big("Aujourd'hui", 16)])
        XCTAssertEqual(BigDays.ordered(data, now: now, calendar: cal).map { $0.name }, ["Aujourd'hui", "Loin", "Hier", "Vieux"])
        XCTAssertEqual(BigDays.next(data, now: now, calendar: cal)?.name, "Aujourd'hui")
        XCTAssertNil(BigDays.next(BigDaysData(days: [big("Hier", 15)]), now: now, calendar: cal))
        XCTAssertEqual([0, 1, 12, -1, -3].map { BigDays.when($0) }, ["Aujourd'hui", "Demain", "Dans 12 jours", "Hier", "Il y a 3 jours"])
    }

    /// Une page la première fois, puis une par jour passé, cinq au plus.
    func testPagesFallSinceTheLastVisit() {
        XCTAssertEqual(BigDays.pages(seen: nil, left: 12), [13, 12])
        XCTAssertEqual(BigDays.pages(seen: 12, left: 12), [12])
        XCTAssertEqual(BigDays.pages(seen: 14, left: 12), [14, 13, 12])
        XCTAssertEqual(BigDays.pages(seen: 60, left: 12), [17, 16, 15, 14, 13, 12])
        XCTAssertEqual(BigDays.pages(seen: 3, left: 12), [12])
        XCTAssertEqual(BigDays.pages(seen: 1, left: -1), [1, 0, -1])
    }

    func testTheNamePicksTheDrawing() {
        XCTAssertEqual(BigDays.guess("Concert de Zaho"), "music.note")
        XCTAssertEqual(BigDays.guess("Mon PERMIS"), "car.fill")
        XCTAssertEqual(BigDays.guess("Noël"), "gift.fill")
        XCTAssertEqual(BigDays.guess("Décodeur"), "star.fill")
        XCTAssertEqual(BigDays.symbol(BigDay(name: "Concert", date: now, symbol: "tent.fill")), "tent.fill")
        XCTAssertTrue(BigDays.symbols.contains(BigDays.guess("Bac")))
    }

    func testWhatStandsInBetween() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(16, 8), end: at(16, 9)), ShiftFact(start: at(17, 14), end: at(17, 18)), ShiftFact(start: at(18, 9), end: at(18, 10), activity: .personal),
                        ShiftFact(start: at(19, 14), end: at(19, 17)), ShiftFact(start: at(20, 18), end: at(20, 22))]
        // Du mardi 17 au jeudi 19 : deux jours de taf, un libre. Le vendredi 20 tombe sur un créneau.
        let info: BigDays.Before = BigDays.before(big("Concert", 20), facts: facts, now: now, calendar: cal)
        XCTAssertEqual(info.shifts, 2)
        XCTAssertEqual(info.minutes, 420)
        XCTAssertEqual(info.freeDays, 1)
        XCTAssertEqual(info.clash?.start, at(20, 18))
        XCTAssertEqual(BigDays.nudge(BigDaysData(days: [big("Concert", 20)]), facts: facts, now: now, calendar: cal)?.message, "Tu bosses ce jour-là, 18:00 à 22:00")
        facts.leaves = [LeaveFact(startDay: at(20), endDay: at(20))]
        XCTAssertNil(BigDays.before(big("Concert", 20), facts: facts, now: now, calendar: cal).clash)
        XCTAssertNil(BigDays.nudge(BigDaysData(days: [big("Concert", 20)]), facts: facts, now: now, calendar: cal))
        XCTAssertEqual(BigDays.nudge(BigDaysData(days: [big("Concert", 19)]), facts: AppFacts(), now: now, calendar: cal)?.message, "Dans 3 jours")
        XCTAssertNil(BigDays.nudge(BigDaysData(days: [big("Concert", 14)]), facts: facts, now: now, calendar: cal))
    }

    func testTheGridCoversWholeWeeks() {
        XCTAssertEqual(BigDays.grid(big("A", 20), now: now, calendar: cal).count, 7)
        let two: [Date] = BigDays.grid(big("A", 23), now: now, calendar: cal)
        XCTAssertEqual(two.count, 14)
        XCTAssertEqual(two.first, at(16))
        XCTAssertEqual(two.last, at(29))
        XCTAssertEqual(BigDays.grid(big("A", 16), now: now, calendar: cal), [])
        XCTAssertEqual(BigDays.grid(big("A", 60), now: now, calendar: cal), [])
    }

    /// Le widget compte lui-même : un jour passé disparaît sans ouvrir l'app.
    func testTheWidgetKeepsCounting() {
        let data: BigDaysData = BigDaysData(days: [big("Permis", 25), big("Concert", 18), big("Vieux", 2)])
        var snapshot: WidgetSnapshot = WidgetSnapshotBuilder.build(facts: AppFacts(), moduleEnabled: true, showPlace: false,
                                                                   bigDays: WidgetSnapshotBuilder.bigDays(data, now: now, calendar: cal), now: now, calendar: cal)
        XCTAssertEqual(snapshot.bigDays(at: now, calendar: cal).map { $0.name }, ["Concert", "Permis"])
        XCTAssertEqual(snapshot.bigDays(at: at(18, 23), calendar: cal).map { $0.left(at: at(18, 23), calendar: cal) }, [0, 7])
        XCTAssertEqual(snapshot.bigDays(at: at(19), calendar: cal).map { $0.symbol }, ["car.fill"])
        snapshot.bigDays = nil
        XCTAssertEqual(snapshot.bigDays(at: now, calendar: cal), [])
    }

    func testAskingWhen() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(17, 14), end: at(17, 18)), ShiftFact(start: at(25, 18), end: at(25, 22))]
        func ask(_ text: String) -> String {
            return AskRules.answer(text, facts: facts, now: now, calendar: cal, bigDays: [big("Concert de Jul", 20), big("Concert de Zaho", 28), big("Permis", 25)], money: { "\($0)" }).text
        }
        XCTAssertEqual(ask("c'est quand le concert ?"), "Concert de Jul : vendredi 20 novembre, dans 4 jours. 4 h de taf d'ici là.")
        XCTAssertTrue(ask("combien de jours avant le concert de zaho").hasPrefix("Concert de Zaho : samedi 28 novembre, dans 12 jours."))
        XCTAssertEqual(ask("le permis c'est quand"), "Permis : mercredi 25 novembre, dans 9 jours. Tu bosses ce jour-là, 18:00 à 22:00.")
        XCTAssertFalse(ask("je bosse quand ?").contains("Concert"))
    }

    func testTheHomeShowsItTwoWeeksAhead() {
        let input: UpcomingInput = UpcomingInput(now: now, calendar: cal, bigDays: [big("Concert", 18), big("Loin", 30).moved(to: at(30).addingTimeInterval(86_400)), big("Vieux", 2)])
        let events: [UpcomingEvent] = UpcomingRules.events(input).filter { $0.kind == .bigDay }
        XCTAssertEqual(events.map { $0.title }, ["Concert"])
        XCTAssertEqual(events.first?.symbol, "music.note")
    }

    func testTheEveningBefore() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(20, 18), end: at(20, 22))]
        let list: [ModuleReminder] = BigDays.reminders(BigDaysData(days: [big("Concert", 20), big("Permis", 25), big("Aujourd'hui", 16)]), facts: facts, now: now, calendar: cal)
        XCTAssertEqual(list.map { $0.date }, [at(19, 18), at(24, 18)])
        XCTAssertEqual(list.map { $0.title }, ["Demain : Concert", "Demain : Permis"])
        XCTAssertEqual(list.map { $0.body }, ["Tu bosses ce jour-là de 18:00 à 22:00", "Rien d'autre au planning."])
    }
}
