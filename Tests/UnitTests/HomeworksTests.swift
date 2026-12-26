import XCTest
@testable import PersonalLifeTracker

/// Les devoirs. 2026-11-16 est un lundi.
final class HomeworksTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private let subjects: [String] = ["Mathématiques", "Histoire-Géo", "Anglais", "Physique-Chimie", "SVT"]
    private var now: Date { return at(16, 16, 30) }

    private func at(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date { return makeDate(cal, 2026, 11, d, h, m) }

    private func read(_ line: String) -> Homeworks.Reading { return Homeworks.read(line, subjects: subjects, now: now, calendar: cal) }

    private func slot(_ subject: String, _ d: Int, _ from: Int, _ to: Int) -> ClassSlot {
        return ClassSlot(subject: subject, start: at(d, from), end: at(d, to), placeUID: nil)
    }

    private func item(_ subject: String, _ d: Int, minutes: Int = 30) -> Homework { return Homework(id: subject, subject: subject, text: "ex 1", due: at(d), minutes: minutes) }

    func testOneLineIsEnough() {
        XCTAssertEqual(read("maths ex 12 p 45 pour jeudi"), Homeworks.Reading(subject: "Mathématiques", due: at(19), text: "ex 12 p 45"))
        XCTAssertEqual(read("Anglais : vocabulaire demain"), Homeworks.Reading(subject: "Anglais", due: at(17), text: "vocabulaire"))
        XCTAssertEqual(read("hist DM pour le 27"), Homeworks.Reading(subject: "Histoire-Géo", due: at(27), text: "DM"))
        XCTAssertEqual(read("svt pour lundi prochain schéma"), Homeworks.Reading(subject: "SVT", due: at(23), text: "schéma"))
        XCTAssertEqual(read("physique compte rendu pour le 4 décembre").due, makeDate(cal, 2026, 12, 4, 0, 0))
        XCTAssertEqual(read("chimie pour vendredi 20").due, at(20))
        XCTAssertEqual(read("anglais oral pour 12/01").due, makeDate(cal, 2027, 1, 12, 0, 0))
        XCTAssertEqual(read("anglais fiche pour après-demain").due, at(18))
        XCTAssertEqual(read("oral d'anglais dans 2 semaines"), Homeworks.Reading(subject: "Anglais", due: at(30), text: "oral d'anglais"))
        XCTAssertEqual(read("contrôle de maths le 4 décembre 9h 12h").due, makeDate(cal, 2026, 12, 4, 0, 0))
        XCTAssertEqual(read("anglais fiche dans une semaine").due, at(23))
    }

    func testASpokenLineIsAWholeHomework() {
        let classes: [ClassSlot] = [slot("Anglais", 16, 15, 16), slot("Mathématiques", 18, 8, 9), slot("Anglais", 20, 9, 10)]
        func said(_ line: String) -> Homework? { return Homeworks.make(line, classes: classes, items: [], extra: ["Philo"], now: now, calendar: cal) }
        XCTAssertEqual(said("maths exercice 12").map { [$0.title, "\($0.due == at(18))"] }, ["Mathématiques, exercice 12", "true"])
        XCTAssertEqual(said("philo lire le texte pour demain").map { [$0.title, "\($0.due == at(17))"] }, ["Philo, lire le texte", "true"])
        // Sans matière : le cours dont tu sors.
        XCTAssertEqual(said("apprendre la page 12").map { [$0.title, "\($0.due == at(20))"] }, ["Anglais, apprendre la page 12", "true"])
        XCTAssertNil(Homeworks.make("  ", classes: [], items: [], now: now, calendar: cal))
        XCTAssertEqual(said("maths exercice 12").map { IntentDialogs.homeworkAdded($0, now: now, calendar: cal) }, "C'est noté : Mathématiques, exercice 12. \(Homeworks.dueText(at(18), now: now, calendar: cal)).")
    }

    func testWhatIsNotADateNorASubjectStays() {
        XCTAssertEqual(read("ex 3/4 et 5"), Homeworks.Reading(subject: nil, due: nil, text: "ex 3/4 et 5"))
        XCTAssertNil(read("anglais résumé pour 3 pages").due)
        XCTAssertEqual(read("réviser les maths"), Homeworks.Reading(subject: "Mathématiques", due: nil, text: "réviser les maths"))
        XCTAssertNil(read("exposé").subject)
        XCTAssertEqual(read(""), Homeworks.Reading())
    }

    func testTheTimetableGuessesTheRest() {
        let classes: [ClassSlot] = [slot("Anglais", 16, 14, 15), slot("Mathématiques", 16, 15, 16), slot("Mathématiques", 18, 8, 9), slot("Mathématiques", 18, 14, 15), slot("Mathématiques", 23, 8, 9)]
        XCTAssertEqual(Homeworks.currentSubject(classes: classes, now: now), "Mathématiques")
        XCTAssertNil(Homeworks.currentSubject(classes: classes, now: at(16, 21)))
        XCTAssertEqual(Homeworks.nextClasses("Mathématiques", classes: classes, now: now, calendar: cal), [at(18), at(23)])
        XCTAssertEqual(Homeworks.guessedDue("Mathématiques", classes: classes, now: now, calendar: cal), at(18))
        XCTAssertEqual(Homeworks.guessedDue("SVT", classes: classes, now: now, calendar: cal), at(17))
        XCTAssertEqual(Homeworks.subjects(classes: classes, items: [item("SVT", 18)]), ["Mathématiques", "Anglais", "SVT"])
    }

    func testEachOneGetsItsOwnMoment() {
        let shifts: [ShiftFact] = [ShiftFact(start: at(16, 17), end: at(16, 21))]
        let classes: [ClassSlot] = [slot("Anglais", 17, 8, 12), slot("Anglais", 17, 13, 17)]
        let moments: [String: DateInterval] = Homeworks.moments([item("Anglais", 17), item("Maths", 18), item("SVT", 18, minutes: 60)], shifts: shifts, classes: classes,
                                                                now: now, calendar: cal)
        // Ce soir est pris par le taf : rien avant demain, et ça se dit.
        XCTAssertNil(moments["Anglais"])
        XCTAssertEqual(moments["Maths"], DateInterval(start: at(17, 12, 15), end: at(17, 12, 45)))
        XCTAssertEqual(moments["SVT"], DateInterval(start: at(17, 17, 15), end: at(17, 18, 15)))
        XCTAssertEqual(Homeworks.momentText(DateInterval(start: at(17, 17, 15), end: at(17, 18, 15)), now: now, calendar: cal), "Demain, 17:15 à 18:15")
    }

    func testThePile() {
        var data: HomeworkData = HomeworkData(items: [item("SVT", 20), item("Anglais", 17), item("Maths", 17)])
        XCTAssertEqual(Homeworks.open(data).map { $0.id }, ["Anglais", "Maths", "SVT"])
        data.items[1].doneAt = now
        XCTAssertEqual(Homeworks.open(data).map { $0.id }, ["Maths", "SVT"])
        XCTAssertEqual(Homeworks.done(data).map { $0.id }, ["Anglais"])
        XCTAssertEqual(Homeworks.trimmed(data, now: now.addingTimeInterval(31 * 86_400)).items.count, 2)
        XCTAssertEqual(Homeworks.dueText(at(15), now: now, calendar: cal), "En retard")
        XCTAssertEqual(Homeworks.dueText(at(17), now: now, calendar: cal), "Demain")
        XCTAssertEqual(Homeworks.dueText(at(19), now: now, calendar: cal), "Jeudi 19 novembre")
    }

    func testTheEveningBefore() {
        let data: HomeworkData = HomeworkData(items: [item("Anglais", 18), item("Maths", 18, minutes: 45), item("SVT", 27)])
        XCTAssertNil(Homeworks.nudge(data: data, now: now, calendar: cal))
        let nudge: ModuleNudge? = Homeworks.nudge(data: data, now: at(17, 18), calendar: cal)
        XCTAssertEqual(nudge?.title, "2 devoirs pour demain")
        XCTAssertEqual(nudge?.message, "Anglais, Maths")
        XCTAssertEqual(Homeworks.nudge(data: data, now: at(18, 7), calendar: cal)?.title, "2 devoirs pour aujourd'hui")
        // Le 17, taf de 12 h à 16 h : le rappel tombe quand la place se libère.
        let shifts: [ShiftFact] = [ShiftFact(start: at(17, 12), end: at(17, 16))]
        let list: [ModuleReminder] = Homeworks.reminders(data, shifts: shifts, classes: [], now: now, calendar: cal)
        XCTAssertEqual(list.map { $0.date }, [at(17, 16, 15), at(26, 16)])
        XCTAssertEqual(list.first?.title, "2 devoirs pour demain")
        XCTAssertEqual(list.first?.body, "Anglais, Maths. 1 h 15 en tout.")
        // Toute la soirée au taf : 18 h, quand même.
        let full: [ShiftFact] = [ShiftFact(start: at(17, 9), end: at(17, 21))]
        XCTAssertEqual(Homeworks.reminders(data, shifts: full, classes: [], now: now, calendar: cal).first?.date, at(17, 18))
    }

    func testAskingAndTheHomeCard() {
        let list: [Homework] = Homeworks.open(HomeworkData(items: [item("Anglais", 17), item("Maths", 17), item("SVT", 19)]))
        func ask(_ text: String) -> String { return AskRules.answer(text, facts: AppFacts(), now: now, calendar: cal, homework: list, money: { "\($0)" }).text }
        XCTAssertEqual(ask("j'ai quoi comme devoirs demain ?"), "2 devoirs pour demain : Anglais, ex 1 ; Maths, ex 1.")
        XCTAssertEqual(ask("mes devoirs de maths"), "1 devoir en Maths. Demain : Maths, ex 1.")
        XCTAssertEqual(ask("j'ai quoi à rendre mercredi ?"), "Rien à rendre pour mercredi 18 novembre.")
        XCTAssertEqual(ask("mes devoirs"), "3 devoirs. Demain : Anglais, ex 1. Demain : Maths, ex 1. Jeudi 19 novembre : SVT, ex 1.")
        var input: UpcomingInput = UpcomingInput(now: now, calendar: cal)
        input.homework = list + [item("Philo", 27)]
        let events: [UpcomingEvent] = UpcomingRules.events(input).filter { $0.kind == .homework }
        XCTAssertEqual(events.map { $0.title }, ["2 devoirs", "1 devoir"])
        XCTAssertEqual(events.map { $0.detail }, ["Anglais, Maths", "SVT, ex 1"])
        XCTAssertEqual(OutilsValues.homework(HomeworkData(items: list), now: now, calendar: cal)?.caption, "Demain, Anglais")
        XCTAssertNil(OutilsValues.homework(HomeworkData(), now: now, calendar: cal))
    }
}
