import XCTest
@testable import PersonalLifeTracker

/// Mes rendez-vous : une phrase devient un moment au planning, avec son rappel.
final class AppointmentsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return at(12, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    private func moment(_ day: Int, _ hour: Int, _ name: String, minutes: Int = 60, source: String = Appointments.source) -> ShiftFact {
        return ShiftFact(start: at(day, hour), end: at(day, hour).addingTimeInterval(Double(minutes) * 60), activity: .personal, source: source, note: name)
    }

    private func facts(_ jobs: [String]) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.employers = jobs.map { EmployerFact(id: UUID(), name: $0) }
        return facts
    }

    private func read(_ line: String, jobs: [String] = []) -> String {
        guard case .moment(let one)? = QuickWish.read(line, categories: ["Repas", "Transport"], subjects: ["Maths"], facts: facts(jobs), isRunning: false, now: now, calendar: cal) else { return "rien" }
        let c: DateComponents = cal.dateComponents([.month, .day], from: one.start)
        return "\(one.name), \(c.day ?? 0)/\(c.month ?? 0), \(Appointments.hours(one.start, one.end, calendar: cal))"
    }

    func testASentenceBecomesAMoment() {
        XCTAssertEqual(read("dentiste jeudi 15h"), "Dentiste, 14/1, 15:00 à 16:00")
        XCTAssertEqual(read("Rappelle-moi le rdv dentiste jeudi à 15h30"), "Rdv dentiste, 14/1, 15:30 à 16:30")
        XCTAssertEqual(read("resto avec Léa samedi 20h"), "Resto avec Léa, 16/1, 20:00 à 22:00")
        XCTAssertEqual(read("ciné ce soir 21h"), "Ciné, 12/1, 21:00 à 23:30")
        XCTAssertEqual(read("coiffeur le 14 à 9 h 30"), "Coiffeur, 14/1, 09:30 à 10:30")
        XCTAssertEqual(read("vaccin 20/03 11h"), "Vaccin, 20/3, 11:00 à 12:00")
        XCTAssertEqual(read("médecin après-demain 9h"), "Médecin, 14/1, 09:00 à 10:00")
        XCTAssertEqual(read("réunion mardi 9h"), "Réunion, 19/1, 09:00 à 10:00")
    }

    /// Avant, « foot mardi 18h 20h » partait au planning comme du taf.
    func testTwoHoursAreOnlyPersonalWhenTheWordSaysSo() {
        XCTAssertEqual(read("foot mardi 18h-20h"), "Foot, 12/1, 18:00 à 20:00")
        XCTAssertEqual(read("samedi 14h 18h avec Léa"), "Avec Léa, 16/1, 14:00 à 18:00")
        for line in ["samedi 14h 18h", "caisse samedi 14h 18h", "je bosse samedi 14h 18h", "taf samedi 14h", "maths jeudi 14h", "je suis libre samedi 14h", "samedi 14h", "dentiste jeudi", "j'ai fini hier à 21h",
                     "concert le 12 mars", "resto 15 €"] { XCTAssertEqual(read(line), "rien", line) }
        XCTAssertEqual(read("Super U samedi 14h", jobs: ["Super U"]), "rien")
    }

    func testWhatIsMissingIsSaid() {
        XCTAssertEqual(PersonalMoment.missing("dentiste"), "Il manque le jour et l'heure")
        XCTAssertEqual(PersonalMoment.missing("dentiste jeudi"), "Il manque l'heure")
        XCTAssertEqual(PersonalMoment.missing("dentiste 15h"), "Il manque le jour")
        XCTAssertNil(PersonalMoment.missing("dentiste jeudi 15h"))
    }

    func testReminders() {
        let list: [ShiftFact] = [moment(14, 15, "Dentiste"), moment(15, 8, "Train"), moment(16, 9, "Révision"), moment(17, 9, "Entretien", source: "job_hunt")]
        let soon: [ModuleReminder] = Appointments.reminders(list, lead: .hour, now: now, calendar: cal)
        XCTAssertEqual(soon.map { $0.date }, [at(14, 14), at(14, 18, 30)], "Trop tôt le matin : la veille au soir")
        XCTAssertEqual(soon.map { $0.body }, ["À 15:00.", "Demain à 08:00."])
        XCTAssertEqual(Appointments.reminders(list, lead: .eve, now: now, calendar: cal).map { $0.date }, [at(13, 18, 30), at(14, 18, 30)])
        XCTAssertTrue(Appointments.reminders(list, lead: .none, now: now, calendar: cal).isEmpty)
    }

    func testWorkOnTopIsSaidEarly() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [moment(12, 18, "Sport"), moment(14, 15, "Dentiste")]
        XCTAssertEqual(Appointments.nudge(facts: facts, now: now, calendar: cal)?.message, "Aujourd'hui à 18:00")
        facts.shifts.append(ShiftFact(start: at(14, 14), end: at(14, 18)))
        XCTAssertEqual(Appointments.nudge(facts: facts, now: now, calendar: cal)?.message, "Jeudi 14 janvier, ton taf tombe dessus")
        facts.leaves = [LeaveFact(startDay: at(14, 0), endDay: at(14, 0), kind: "paid")]
        XCTAssertEqual(Appointments.nudge(facts: facts, now: now, calendar: cal)?.title, "Sport", "En congé, le créneau ne gêne plus")
    }

    func testAskingAndShowing() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [moment(14, 15, "Dentiste")]
        func ask(_ text: String) -> String { return AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\($0)" }).text }
        XCTAssertEqual(ask("c'est quand mon prochain rdv ?"), "Dentiste, jeudi 14 janvier à 15:00.")
        XCTAssertEqual(ask("c'est quand le dentiste ?"), "Dentiste, 15:00 : jeudi 14 janvier, dans 2 jours.")
        XCTAssertEqual(OutilsValues.appointment(facts.shifts, now: now, calendar: cal), OutilsValue(text: "2 jours", caption: "Dentiste", activity: nil))
        let events: [UpcomingEvent] = UpcomingRules.events(UpcomingInput(now: now, calendar: cal, planned: facts.shifts))
        XCTAssertEqual(events.filter { $0.kind == .moment }.map { $0.title }, ["Dentiste"])
        XCTAssertEqual(Appointments.when(facts.shifts[0], now: at(14, 14, 20), calendar: cal), "Dans 40 min")
        XCTAssertEqual(QuoBriefRules.sentence(day: at(14, 0), facts: facts, calendar: cal), "Dentiste 15:00 à 16:00.")
    }

    /// Foot chaque semaine : deux fois visibles, la suite repliée, et tout s'arrête d'une phrase.
    func testARepeatedMomentFoldsAndStops() throws {
        let foots: [ShiftFact] = [13, 20, 27].map { moment($0, 18, "Foot") } + [moment(28, 18, "Foot"), moment(31, 18, "Foot")]
        let dentist: ShiftFact = moment(22, 15, "Dentiste")
        let list: [ShiftFact] = Appointments.upcoming(foots + [dentist], now: now)
        func names(_ opened: Set<String>, clash: UUID? = nil) -> [String] {
            return Appointments.lines(list, opened: opened) { $0.id == clash }.map { (line: Appointments.Line) -> String in
                switch line {
                case .one(let one): return "\(one.note) \(cal.component(.day, from: one.start))"
                case .more(let name, let count, let last): return "\(name) +\(count) \(cal.component(.day, from: last))"
                }
            }
        }
        XCTAssertEqual(names([]), ["Foot 13", "Foot 20", "Foot +3 31", "Dentiste 22"])
        XCTAssertEqual(names(["foot"]).count, 6)
        XCTAssertEqual(names([], clash: foots[2].id), ["Foot 13", "Foot 20", "Foot +2 31", "Dentiste 22", "Foot 27"])
        var known: AppFacts = AppFacts()
        known.shifts = list + [ShiftFact(start: at(16, 14), end: at(16, 18), activity: .work)]
        for line in ["annule tous les foot", "Annule tous les foots", "j'arrête le foot", "plus de foot"] {
            let change: PlanChange = try XCTUnwrap(PlanChange.read(line, facts: known, now: now, calendar: cal), line)
            XCTAssertEqual(change.shifts.count, 5, line)
            XCTAssertEqual(change.title(calendar: cal), "Foot, 5 fois, jusqu'au dimanche 31 janvier")
        }
        XCTAssertEqual(PlanChange.read("annule le foot", facts: known, now: now, calendar: cal)?.shifts.count, 1)
        for line in ["plus de pain", "j'arrête Netflix", "plus de dentiste", "j'arrête le taf"] { XCTAssertNil(PlanChange.read(line, facts: known, now: now, calendar: cal), line) }
    }
}
