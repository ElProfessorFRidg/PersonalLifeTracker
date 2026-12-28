import XCTest
@testable import PersonalLifeTracker

/// À faire : une phrase, un jour, et un rappel qui tombe quand t'es libre. Un mardi 12 janvier 2027, 10 h.
final class TodosTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return at(12, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 1) -> Date { return makeDate(cal, 2027, month, day, hour, minute) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 18), end: at(12, 22)), ShiftFact(start: at(15, 9), end: at(15, 17)), ShiftFact(start: at(16, 9), end: at(16, 21))]
        return facts
    }

    private func read(_ line: String) -> Todo? { return Todos.read(line, now: now, calendar: cal) }

    private func ring(_ line: String) -> Date? { return read(line).flatMap { Todos.ring($0, facts: facts, now: now, calendar: cal) } }

    func testReadsTheDay() {
        let expected: [(line: String, text: String, day: Date?)] = [
            ("rappelle-moi de rendre les clés vendredi", "Rendre les clés", at(15, 0)), ("Rappelle moi d'appeler le patron demain", "Appeler le patron", at(13, 0)),
            ("payer le loyer le 5", "Payer le loyer", at(5, 0, month: 2)), ("n'oublie pas de renvoyer le colis avant samedi", "Renvoyer le colis", at(16, 0)),
            ("il faut que je déclare mes revenus le 14 avril", "Déclare mes revenus", at(14, 0, month: 4)), ("Changer l'ampoule", "Changer l'ampoule", nil),
            ("rendre le livre dans 3 jours", "Rendre le livre", at(15, 0)), ("inscription au permis 20/01", "Inscription au permis", at(20, 0)),
            ("ranger ma chambre ce week-end", "Ranger ma chambre", at(16, 0)), ("envoyer le dossier la semaine prochaine", "Envoyer le dossier", at(18, 0))
        ]
        for one in expected {
            XCTAssertEqual(read(one.line)?.text, one.text, one.line)
            XCTAssertEqual(read(one.line)?.day, one.day, one.line)
        }
    }

    func testReadsTheHourAndTheRepeat() {
        XCTAssertEqual(read("rappelle-moi d'appeler le médecin demain à 14h30")?.minutes, 14 * 60 + 30)
        XCTAssertEqual(read("rappelle-moi d'appeler le médecin demain à 14h30")?.text, "Appeler le médecin")
        XCTAssertEqual(read("sortir les poubelles ce soir")?.minutes, 19 * 60)
        XCTAssertEqual(read("appeler mamie demain matin à 8h")?.minutes, 8 * 60)
        XCTAssertEqual(read("rappelle-moi dans 20 min de sortir la pizza")?.minutes, 10 * 60 + 20)
        // Déjà passé aujourd'hui : demain.
        XCTAssertEqual(read("appeler le garage à 9h")?.day, at(13, 0))
        let weekly: Todo? = read("sortir les poubelles tous les lundis")
        XCTAssertEqual(weekly?.repeats, .week)
        XCTAssertEqual(weekly?.day, at(18, 0))
        let monthly: Todo? = read("payer le loyer le 5 de chaque mois")
        XCTAssertEqual(monthly?.repeats, .month)
        XCTAssertEqual(monthly?.day, at(5, 0, month: 2))
        XCTAssertEqual(monthly?.text, "Payer le loyer")
    }

    /// Le rappel évite le taf, et suit l'heure demandée quand il y en a une.
    func testRingsWhenYouAreFree() {
        XCTAssertEqual(ring("rendre les clés jeudi"), at(14, 10))
        XCTAssertEqual(ring("rendre les clés vendredi"), at(15, 17, 10))
        XCTAssertEqual(ring("rendre les clés samedi"), at(16, 8))
        XCTAssertEqual(ring("rendre les clés vendredi à 12h"), at(15, 12))
        XCTAssertEqual(ring("rendre les clés aujourd'hui"), at(12, 11))
        XCTAssertNil(ring("rendre les clés"))
    }

    func testCuesFollowThePlanning() {
        let badge: Todo? = read("rappelle-moi de demander mon planning en arrivant au taf")
        XCTAssertEqual(badge?.cue, .arriving)
        XCTAssertEqual(badge?.text, "Demander mon planning")
        XCTAssertEqual(ring("demander mon planning en arrivant au taf"), at(12, 18))
        XCTAssertEqual(ring("acheter du pain en sortant du taf"), at(12, 22))
        XCTAssertEqual(ring("rendre la tenue vendredi après le taf"), at(15, 17))
    }

    func testFinishing() {
        var data: TodosData = TodosData(items: [read("payer le loyer le 5 de chaque mois"), read("rendre les clés vendredi")].compactMap { $0 })
        data = Todos.finish(data.items[1].id, in: data, now: now, calendar: cal)
        XCTAssertEqual(Todos.open(data).map { $0.text }, ["Payer le loyer"])
        XCTAssertEqual(Todos.done(data).map { $0.text }, ["Rendre les clés"])
        // Ce qui revient repart au mois d'après.
        data = Todos.finish(data.items[0].id, in: data, now: at(5, 12, month: 2), calendar: cal)
        XCTAssertEqual(Todos.open(data).first?.day, at(5, 0, month: 3))
        XCTAssertEqual(Todos.tossed(data, now: at(5, 12, month: 2), calendar: cal), 1)
        XCTAssertTrue(Todos.done(Todos.trimmed(data, now: at(20, 12, month: 3))).isEmpty)
    }

    func testGroupsAndSentences() {
        var late: Todo = Todo(text: "Rendre le livre", day: at(11, 0), made: at(1, 9))
        let data: TodosData = TodosData(items: [Todo(text: "Changer l'ampoule", made: now), read("rendre les clés vendredi"), late, read("appeler le patron demain à 14h"),
                                                read("demander mon planning en arrivant au taf")].compactMap { $0 })
        XCTAssertEqual(Todos.groups(data, now: now, calendar: cal).map { $0.title }, ["En retard", "Demain", "Vendredi 15 janvier", "Au prochain taf", "Un jour"])
        XCTAssertEqual(Todos.nudge(data, now: now, calendar: cal)?.title, "Rendre le livre")
        late.day = nil
        XCTAssertNil(Todos.nudge(TodosData(items: [late]), now: now, calendar: cal))
        guard let keys = read("rendre les clés vendredi") else { return XCTFail("Lu") }
        XCTAssertEqual(Todos.summary(keys, facts: facts, now: now, calendar: cal), "Vendredi 15 janvier, rappel à 17:10")
        var overdue: Todo = keys
        overdue.day = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))
        XCTAssertEqual(Todos.summary(overdue, facts: facts, now: now, calendar: cal).components(separatedBy: "janvier").count, 2, "Le jour prévu s'écrit une fois")
        let rung: [ModuleReminder] = Todos.reminders(data, facts: facts, now: now, calendar: cal)
        XCTAssertEqual(rung.map { $0.title }, ["Demander mon planning", "Appeler le patron", "Rendre les clés"])
        XCTAssertEqual(rung.map { $0.isAsked }, [true, true, false])
    }

    /// Une journée pleine jusqu'à 23 h : le rappel passe avant, il ne se perd pas dans les heures calmes.
    func testAFullDayStillRings() {
        var full: AppFacts = AppFacts()
        full.shifts = [ShiftFact(start: at(15, 8), end: at(15, 17, 45), activity: .education), ShiftFact(start: at(15, 18), end: at(15, 23))]
        guard let keys = read("rendre les clés vendredi"), let bread = read("acheter du pain vendredi en sortant du taf") else { return XCTFail("Lu") }
        XCTAssertEqual(Todos.ring(keys, facts: full, now: now, calendar: cal), at(15, 7, 30))
        let rung: [ModuleReminder] = Todos.reminders(TodosData(items: [keys, bread]), facts: full, now: now, calendar: cal)
        XCTAssertEqual(rung.map { $0.date }, [at(15, 7, 30), at(15, 23)])
        XCTAssertEqual(rung.map { $0.isAsked }, [false, true], "La sortie à 23 h sonne quand même")
    }

    /// Les trois boutons sous le rappel.
    func testAnswersFromTheNotification() {
        guard let keys = read("rendre les clés mardi 12") else { return XCTFail("Lu") }
        let data: TodosData = TodosData(items: [keys])
        XCTAssertTrue(Todos.open(Todos.answered(Todos.doneActionID, id: keys.id, in: data, now: now, calendar: cal)).isEmpty)
        let hour: Todo? = Todos.answered(Todos.hourActionID, id: keys.id, in: data, now: at(12, 23, 30), calendar: cal).items.first
        XCTAssertEqual(hour?.day, at(13, 0))
        XCTAssertEqual(hour?.minutes, 30)
        XCTAssertEqual(Todos.answered(Todos.laterActionID, id: keys.id, in: data, now: now, calendar: cal).items.first?.day, at(13, 0))
        XCTAssertEqual(Todos.answered("autre", id: keys.id, in: data, now: now, calendar: cal), data)
    }

    /// Recherche, Siri et feuille du Planning : la phrase va au bon endroit.
    func testGoesToTheRightPlace() {
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas"], facts: facts, isRunning: false, now: now, calendar: cal) }
        guard case .todo? = wish("rappelle-moi de rendre les clés vendredi"), case .todo? = wish("rappelle-moi d'annuler mon abonnement le 20"), case .groceries? = wish("rappelle-moi d'acheter du pain"),
              case .homework? = wish("rappelle-moi le dm de maths jeudi"), case .moment? = wish("aller chez le dentiste jeudi 15h"), case .plan? = wish("Paul me remplace samedi"),
              case .plan? = wish("annule mon taf de samedi") else { return XCTFail("Une phrase part au mauvais endroit") }
        XCTAssertNil(QuickWish.forPlanning("rappelle-moi de changer l'ampoule", facts: facts, now: now, calendar: cal))
        XCTAssertNotNil(QuickWish.forPlanning("rendre les clés vendredi", facts: facts, now: now, calendar: cal))
        let answer: AskAnswer = AskRules.answer("j'ai quoi à faire ?", facts: facts, now: now, calendar: cal, todos: TodosData(items: [read("rendre les clés vendredi")].compactMap { $0 }), money: { _ in "" })
        XCTAssertEqual(answer.text, "Vendredi 15 janvier : Rendre les clés")
    }

    /// Le widget garde les dates : « demain » reste juste le lendemain.
    func testWidgetTasks() {
        guard let keys = read("rendre les clés jeudi 14 à 18h"), let ask = read("demander mon planning en arrivant au taf"), let bulb = read("changer l'ampoule") else { return XCTFail("Lu") }
        let tasks: [WidgetSnapshot.TodoLine] = WidgetSnapshotBuilder.tasks(TodosData(items: [bulb, keys, ask]), now: now, calendar: cal)
        XCTAssertEqual(tasks.count, 3)
        guard let task = tasks.first(where: { $0.id == keys.id }) else { return XCTFail("Perdu") }
        XCTAssertEqual(task.when(at: at(13, 9), calendar: cal), "Demain 18:00")
        XCTAssertEqual(task.when(at: at(14, 9), calendar: cal), "Aujourd'hui 18:00")
        XCTAssertEqual(task.when(at: at(15, 9), calendar: cal), "En retard")
        XCTAssertEqual(tasks.first(where: { $0.id == ask.id })?.when(at: now, calendar: cal), "En arrivant au taf")
        XCTAssertNil(tasks.first(where: { $0.id == bulb.id })?.when(at: now, calendar: cal))
    }

    /// « Anniv de Léa samedi » : un jour J, sans chiffre.
    func testBigDayWithAWeekday() {
        func big(_ line: String) -> (String, Date)? {
            guard case .bigDay(let name, let date)? = QuickWish.read(line, categories: [], facts: facts, isRunning: false, now: now, calendar: cal) else { return nil }
            return (name, date)
        }
        XCTAssertEqual(big("anniv de Léa samedi")?.0, "Anniv de Léa")
        XCTAssertEqual(big("anniv de Léa samedi")?.1, cal.date(byAdding: .day, value: (7 - cal.component(.weekday, from: now) + 7) % 7, to: cal.startOfDay(for: now)))
        XCTAssertEqual(big("concert demain soir")?.1, cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)))
        XCTAssertEqual(big("bac blanc du 1er au 5 février")?.0, "Bac blanc")
        XCTAssertEqual(big("bac blanc du 1er au 5 février").map { cal.component(.day, from: $0.1) }, 1)
        XCTAssertNil(big("je bosse samedi"))
        XCTAssertNil(big("concert samedi ?"))
    }

    /// Dans la recherche, seulement ce qui demande vraiment à être rappelé.
    func testTypedAnywhere() {
        for line in ["rappelle-moi de rendre les clés vendredi", "payer le loyer le 5", "je dois appeler la banque demain", "faut que je renvoie le colis", "note : demander mes dispos de mars", "note de rappeler Karim samedi"] {
            XCTAssertNotNil(Todos.typed(line, now: now, calendar: cal), line)
        }
        for line in ["je dois bosser samedi", "je dois finir à quelle heure", "changer", "faire mes heures ?", "samedi 14h 18h", "je dois 20 € à Paul", "je finis à 15h jeudi", "combien je gagne demain", "note : rupture de lait"] {
            XCTAssertNil(Todos.typed(line, now: now, calendar: cal), line)
        }
    }
}
