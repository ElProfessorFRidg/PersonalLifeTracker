import XCTest
@testable import PersonalLifeTracker

/// La liste « Life Tracker » de Rappels et « À faire ». Un dimanche 27 décembre 2026, 20 h.
final class PhoneRemindersTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2026, 12, 27, 20, 0) }
    private func day(_ day: Int) -> Date { return makeDate(cal, 2026, 12, day, 0, 0) }

    private func phone(_ id: String = "a", _ title: String = "Laver la serpillière", on date: Date? = nil, at minutes: Int? = nil, done: Bool = false, rings: Bool = false) -> PhoneReminder {
        return PhoneReminder(id: id, title: title, day: date, minutes: minutes, isDone: done, rings: rings)
    }

    private func merge(_ list: [PhoneReminder], _ data: TodosData) -> PhoneReminders.Change {
        return PhoneReminders.merge(list, into: data, now: now, calendar: cal)
    }

    /// Liste suivie, avec ces rappels déjà arrivés.
    private func followed(_ list: [PhoneReminder]) -> TodosData {
        var data: TodosData = TodosData()
        data.phone = [:]
        return merge(list, data).data
    }

    func testNothingMovesWhenNotFollowed() {
        let data: TodosData = TodosData()
        XCTAssertEqual(merge([phone()], data), PhoneReminders.Change(data: data))
    }

    func testANewReminderArrivesOnce() {
        let list: [PhoneReminder] = [phone(on: day(28), at: 9 * 60, rings: true), phone("b", "Déjà fait", done: true)]
        let data: TodosData = followed(list)
        XCTAssertEqual(data.items.map { $0.text }, ["Laver la serpillière"])
        XCTAssertEqual(data.items.first?.day, day(28))
        XCTAssertEqual(data.items.first?.minutes, 540)
        XCTAssertEqual(Todos.groups(data, now: now, calendar: cal).map { $0.title }, ["Demain"])
        let again: PhoneReminders.Change = merge(list, data)
        XCTAssertEqual(again.data, data)
        XCTAssertEqual(again.edits, [])
    }

    func testCheckedInTheAppIsCheckedOnThePhone() {
        let one: PhoneReminder = phone(on: day(28))
        var data: TodosData = followed([one])
        data = Todos.finish(data.items[0].id, in: data, now: now, calendar: cal)
        XCTAssertEqual(merge([one], data).edits, [phone(on: day(28), done: true)])
    }

    func testCheckedOnThePhoneIsCheckedInTheApp() {
        let data: TodosData = followed([phone()])
        let change: PhoneReminders.Change = merge([phone(done: true)], data)
        XCTAssertEqual(change.data.items.first?.doneAt, now)
        XCTAssertEqual(change.data.tosses.count, 1)
        XCTAssertEqual(change.edits, [])
        // Décochée dans Rappels : elle revient.
        XCTAssertNil(merge([phone()], change.data).data.items.first?.doneAt)
    }

    func testAnEditGoesTheOtherWay() {
        let one: PhoneReminder = phone(on: day(28), at: 540, rings: true)
        var data: TodosData = followed([one])
        data.items[0] = Todos.postponed(data.items[0], now: day(28), calendar: cal)
        let change: PhoneReminders.Change = merge([one], data)
        XCTAssertEqual(change.edits, [phone(on: day(29), at: 540, rings: true)])
        // Rappels a pris la nouvelle date : plus rien à envoyer.
        let after: PhoneReminders.Change = merge(change.edits, change.data)
        XCTAssertEqual(after.edits, [])
        XCTAssertEqual(after.data.items.first?.day, day(29))
    }

    func testThePhoneWinsWhenBothMoved() {
        var data: TodosData = followed([phone(on: day(28))])
        data.items[0].text = "Autre texte"
        let change: PhoneReminders.Change = merge([phone("a", "Texte de Rappels", on: day(30))], data)
        XCTAssertEqual(change.data.items.first?.text, "Texte de Rappels")
        XCTAssertEqual(change.data.items.first?.day, day(30))
        XCTAssertEqual(change.edits, [])
    }

    func testDeletedOnEitherSide() {
        let one: PhoneReminder = phone()
        var data: TodosData = followed([one])
        data.items.append(Todo(text: "À moi", made: now))
        XCTAssertEqual(merge([], data).data.items.map { $0.text }, ["À moi"])
        data.items.removeFirst()
        XCTAssertEqual(merge([one], data).edits, [phone(done: true)])
        XCTAssertEqual(merge([one], data).data.items.map { $0.text }, ["À moi"])
    }

    /// Un rappel qui se répète avance tout seul une fois coché : la chose revient, sans être recochée en boucle.
    func testARepeatingReminderComesBack() {
        let one: PhoneReminder = phone(on: day(28))
        var data: TodosData = followed([one])
        data = Todos.finish(data.items[0].id, in: data, now: now, calendar: cal)
        data = merge([one], data).data
        let next: PhoneReminders.Change = merge([phone(on: makeDate(cal, 2027, 1, 4, 0, 0))], data)
        XCTAssertEqual(next.edits, [])
        XCTAssertNil(next.data.items.first?.doneAt)
        XCTAssertEqual(next.data.items.first?.day, makeDate(cal, 2027, 1, 4, 0, 0))
    }

    /// Fichier perdu puis liste suivie à nouveau : rien n'est coché dans Rappels.
    func testALostFileNeverChecksThePhone() {
        var lost: TodosData = TodosData()
        lost.phone = [:]
        let change: PhoneReminders.Change = merge([phone()], lost)
        XCTAssertEqual(change.edits, [])
        XCTAssertEqual(change.data.items.count, 1)
    }

    func testItRingsOnlyOnce() {
        var data: TodosData = followed([phone(on: day(28), at: 540, rings: true), phone("b", "Sans alarme", on: day(28), at: 600)])
        XCTAssertEqual(Todos.reminders(data, facts: AppFacts(), now: now, calendar: cal).map { $0.title }, ["Sans alarme"])
        // Liste plus suivie : l'app reprend la main.
        data.phone = nil
        XCTAssertEqual(Todos.reminders(data, facts: AppFacts(), now: now, calendar: cal).count, 2)
    }

    func testAnOldFileStillOpens() throws {
        let old: Data = Data(#"{"items":[{"id":"x","text":"Rendre les clés","repeats":"never","made":0}],"tosses":[]}"#.utf8)
        let data: TodosData = try JSONDecoder().decode(TodosData.self, from: old)
        XCTAssertEqual(data.items.first?.text, "Rendre les clés")
        XCTAssertNil(data.phone)
    }
}
