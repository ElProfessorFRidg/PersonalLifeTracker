import XCTest
@testable import PersonalLifeTracker

/// Ce qu'on dit en plein service. Session depuis 9 h, prévue jusqu'à 17 h, il est 14 h 20.
final class DuringShiftTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 9, 14, 20) }

    private var facts: AppFacts {
        var one: AppFacts = AppFacts()
        one.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 20, hourlyGross: 10)]
        one.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 9, 9, 0), end: nil)]
        one.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 9, 9, 0), end: makeDate(cal, 2027, 1, 9, 17, 0)), ShiftFact(start: makeDate(cal, 2027, 1, 11, 17, 0), end: makeDate(cal, 2027, 1, 11, 21, 0))]
        return one
    }

    private func said(_ line: String, _ facts: AppFacts? = nil) -> String {
        return DuringShift.said(line, facts: facts ?? self.facts, now: now, calendar: cal)
    }

    private func read(_ line: String) -> AskReading {
        return AskReading.read(line, facts: facts, categories: ArgentExpensesData.defaultCategories, subjects: [], now: now, calendar: cal)
    }

    private func ask(_ line: String) -> AskAnswer {
        return AskRules.answer(line, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testMinutesAgoBecomeAnHour() {
        XCTAssertEqual(said("j'ai fini y a 20 min"), "j'ai fini à 14h00")
        XCTAssertEqual(said("j'ai débauché il y a 1h05"), "j'ai débauché à 13h15")
        XCTAssertEqual(said("il y a un quart d'heure j'ai fini"), "j'ai fini à 14h05")
        XCTAssertEqual(said("je suis arrivé il y a une demi-heure", AppFacts()), "je suis arrivé à 13h50")
        XCTAssertEqual(said("il y a 3 ans j'ai commencé"), "il y a 3 ans j'ai commencé")
        guard case .correction(.change(let change)) = read("j'ai fini y a 20 min") else { return XCTFail("doit se corriger") }
        XCTAssertEqual(change.action, .setEnd(makeDate(cal, 2027, 1, 9, 14, 0)))
    }

    func testStoppingAndLeaving() {
        XCTAssertEqual(said("stop 14h"), "j'ai fini à 14h")
        XCTAssertEqual(said("arrête à 16h"), "je finis à 16h")
        XCTAssertEqual(said("on me laisse partir à 16h"), "je finis à 16h")
        XCTAssertEqual(said("je pars à 16h", AppFacts()), "je pars à 16h", "sans session, c'est le départ de chez toi")
        XCTAssertEqual(said("je pars à 16h ?"), "je pars à 16h ?")
    }

    func testOneMoreHourMovesThePlannedEnd() {
        XCTAssertEqual(said("je fais une heure de plus"), "je finis à 18h00")
        XCTAssertEqual(said("je reste 30 min de plus ce soir"), "je finis à 17h30")
        XCTAssertEqual(said("je pars 1h plus tôt"), "je finis à 16h00")
        guard case .wish(.plan(let change)) = read("je fais une heure de plus") else { return XCTFail("le créneau bouge") }
        XCTAssertEqual(change.moved?.end, makeDate(cal, 2027, 1, 9, 18, 0))
    }

    func testPauses() {
        XCTAssertEqual(read("je prends 20 min de pause"), .wish(.pause(isOver: false)))
        guard case .correction(.change(let change)) = read("j'ai pris 20 min de pause") else { return XCTFail("elle vient de finir") }
        XCTAssertEqual(change.action, .pause(start: makeDate(cal, 2027, 1, 9, 14, 0), end: now))
    }

    func testNotWork() {
        guard case .correction(.choose(_, let choices)) = read("c'était pas du taf") else { return XCTFail("demande ce que c'était") }
        XCTAssertEqual(choices.map { $0.summary }, ["Perso", "Cours", "Courses", "Rien, supprime-la"])
        guard case .correction(.change(let change)) = read("c'est des cours en fait") else { return XCTFail("change l'activité") }
        XCTAssertEqual(change.action, .activity(.education))
    }

    func testMoneyOfAnotherEnd() {
        XCTAssertEqual(ask("combien si je reste jusqu'à 20h").text, "30 € brut de plus, pour 3 h.")
        XCTAssertEqual(ask("si je pars à 16h je perds combien").text, "10 € brut de moins, pour 1 h.")
        XCTAssertEqual(ask("combien j'aurai fait ce soir").text, "8 h aujourd'hui.")
        XCTAssertEqual(ask("j'ai gagné combien là").text, ask("combien j'ai gagné aujourd'hui").text)
        XCTAssertEqual(ask("je suis au taf").text, "C'est noté depuis 09:00.")
        XCTAssertTrue(ask("et après ?").text.hasPrefix("Lundi 11 janvier"))
        XCTAssertEqual(ask("message pour un congé").message, .leave)
    }

    /// Ce qui se raconte, sans session en cours. Mercredi 13 janvier, 15 h 30.
    func testToldThings() {
        var calm: AppFacts = AppFacts()
        calm.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 19, 17, 0), end: makeDate(cal, 2027, 1, 19, 21, 0))]
        calm.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 1, 14, 0, 0), endDay: makeDate(cal, 2027, 1, 16, 0, 0))]
        calm.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 12, 17, 0), end: makeDate(cal, 2027, 1, 12, 21, 0))]
        let day: Date = makeDate(cal, 2027, 1, 13, 15, 30)
        func answer(_ line: String) -> AskAnswer { return AskRules.answer(line, facts: calm, now: day, calendar: cal, money: { "\(Int($0)) €" }) }
        XCTAssertEqual(answer("je suis pas dispo mardi soir").moduleID, "shift_swaps", "il est prévu ce soir-là")
        XCTAssertEqual(answer("je suis pas dispo vendredi").moduleID, "blocked_periods")
        XCTAssertEqual(answer("j'ai fait la fermeture hier").text, "C'est noté, de 17:00 à 21:00.")
        XCTAssertEqual(answer("j'ai bossé dimanche alors que c'était pas prévu").example, "j'ai bossé dimanche de 14h à 18h")
        XCTAssertEqual(answer("je rentre de vacances quand").text, "Samedi 16 janvier au soir.")
        XCTAssertEqual(answer("j'ai pas cours vendredi").text, "Aucun cours noté vendredi 15 janvier, et pas de taf non plus.")
        XCTAssertEqual(answer("j'ai reçu ma fiche de paie").moduleID, "payslip_check")
        XCTAssertEqual(answer("super journée").example, "note : bonne journée")
        XCTAssertEqual(answer("j'ai sport à quelle heure").moduleID, "appointments")
    }

    func testPricesWithoutTheRightWord() {
        let day: Date = makeDate(cal, 2027, 1, 13, 15, 30)
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ArgentExpensesData.defaultCategories, isRunning: false, now: day, calendar: cal) }
        XCTAssertEqual(wish("j'ai dépensé 12 hier"), .expense(cents: 1200, category: nil, day: makeDate(cal, 2027, 1, 12, 12, 0)))
        XCTAssertEqual(wish("navigo 90,80"), .expense(cents: 9080, category: "Transport"))
        guard case .subscription(.add(let own)) = wish("free 19,99") else { return XCTFail("un abonnement") }
        XCTAssertEqual(own.cents, 1999)
    }

    /// Une période bloquée compte quand tu demandes si t'es libre, et quand l'app cherche un trou.
    func testBlockedTimesAreNotFree() {
        let day: Date = makeDate(cal, 2027, 1, 13, 15, 30)
        var block: HorBlock = HorBlock(startDay: makeDate(cal, 2027, 1, 1, 0, 0), endDay: makeDate(cal, 2027, 2, 28, 0, 0))
        block.weekdays = [1]
        block.startMinute = 18 * 60
        block.endMinute = 20 * 60
        block.reason = "Kiné"
        func answer(_ line: String) -> AskAnswer { return AskRules.answer(line, facts: AppFacts(), now: day, calendar: cal, blocks: [block], money: { "\($0)" }) }
        XCTAssertEqual(answer("je suis libre mardi soir ?").text, "Tu l'as bloqué de 18:00 à 20:00 : Kiné.")
        XCTAssertNotEqual(answer("je suis libre mardi matin ?").moduleID, "blocked_periods")
        XCTAssertNotEqual(answer("je suis libre mercredi soir ?").moduleID, "blocked_periods")
        let own: [ShiftFact] = HorBlockedRules.ownTimes([block], from: day, days: 14, calendar: cal)
        XCTAssertEqual(own.map { $0.start }, [makeDate(cal, 2027, 1, 19, 18, 0), makeDate(cal, 2027, 1, 26, 18, 0)])
        block.reason = "Révisions du bac"
        XCTAssertTrue(HorBlockedRules.ownTimes([block], from: day, days: 14, calendar: cal).isEmpty, "bloqué pour réviser")
        block.reason = ""
        block.startMinute = nil
        XCTAssertTrue(HorBlockedRules.ownTimes([block], from: day, days: 14, calendar: cal).isEmpty, "une journée sans taf reste à toi")
    }

    /// Ce que d'autres fonctions gardent : échanges, temps en plus, blocages, seuil fiscal, jours de stage.
    func testAnswersFromWhatOtherToolsKeep() {
        let day: Date = makeDate(cal, 2027, 1, 13, 15, 30)
        var facts: AppFacts = AppFacts()
        var kept: AskKeptData = AskKeptData()
        func answer(_ line: String, _ blocks: [HorBlock] = []) -> String { return AskRules.answer(line, facts: facts, now: day, calendar: cal, blocks: blocks, kept: kept, money: { "\(Int($0)) €" }).text }
        kept.swaps = []
        XCTAssertEqual(answer("qui me doit un créneau ?"), "Personne te doit de créneau.")
        XCTAssertEqual(answer("j'ai un échange en cours ?"), "Aucun échange en cours.")
        kept.swaps = [EchSwap(date: makeDate(cal, 2027, 1, 5, 9, 0), person: "Lina", direction: .took, minutes: 240),
                      EchSwap(date: makeDate(cal, 2027, 1, 8, 9, 0), person: "Sam", direction: .gave, minutes: 180, dueDate: makeDate(cal, 2027, 1, 16, 0, 0))]
        XCTAssertEqual(answer("qui me doit un créneau ?"), "Lina te doit 4 h.")
        XCTAssertEqual(answer("à qui je dois un service ?"), "Tu dois 3 h à Sam, avant samedi 16 janvier.")
        kept.extra = [CTExtraEntry(date: day, label: "Briefing", minutes: 20, paid: "no"), CTExtraEntry(date: day, label: "Briefing", minutes: 15, paid: "yes")]
        XCTAssertEqual(answer("combien d'heures en plus pas payées ?"), "20 min pas payées en tout.")
        kept.tax = { (120_000, 569_200) }
        XCTAssertEqual(answer("je suis imposable ?"), "Non, il te reste 4492 € avant le seuil étudiant.")
        kept.tax = { (600_000, 569_200) }
        XCTAssertEqual(answer("je suis imposable ?"), "T'es au-dessus du seuil étudiant de 308 €.")
        var block: HorBlock = HorBlock(startDay: makeDate(cal, 2027, 1, 1, 0, 0), endDay: makeDate(cal, 2027, 2, 28, 0, 0), startMinute: 18 * 60, endMinute: 20 * 60)
        block.weekdays = [1]
        block.reason = "Kiné"
        XCTAssertEqual(answer("j'ai quoi de bloqué ?", [block]), "Kiné : mardi 19 janvier, de 18:00 à 20:00.")
        facts.contracts = [ContractFact(kind: .stage, start: makeDate(cal, 2027, 1, 4, 0, 0), end: makeDate(cal, 2027, 1, 29, 0, 0), weeklyHours: 35)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 11, 9, 0), end: makeDate(cal, 2027, 1, 11, 17, 0))]
        XCTAssertEqual(answer("combien de jours de stage il me reste ?"), "Il te reste 12 jours, jusqu'à vendredi 29 janvier.")
        XCTAssertEqual(answer("combien de jours de stage j'ai fait ?"), "1 jour fait.")
    }

    /// La recherche trouve ce que tu as noté ailleurs que dans tes heures, ce qui reste à faire d'abord.
    func testSearchFindsWhatYouNoted() {
        let day: Date = makeDate(cal, 2027, 1, 13, 15, 30)
        var all: NotedSource = NotedSource()
        all.todos = [Todo(text: "Appeler le kiné", made: day, doneAt: day), Todo(text: "Payer le kiné", day: makeDate(cal, 2027, 1, 14, 0, 0), made: day)]
        all.expenses = [ArgentExpense(date: day, cents: 2_500, category: "Santé", note: "Kiné")]
        all.contacts = [CTContact(name: "Lina", role: "Responsable", phone: "0600000000")]
        all.subscriptions = [Subscription(name: "Netflix", cents: 799, made: day)]
        all.groceries = [GroceryItem(name: "Lait"), GroceryItem(name: "Kiwis", isTaken: true)]
        let index: BLSearchIndex = BLSearchIndex(NotedSearch.items(all, money: { "\($0 / 100) €" }, calendar: cal))
        XCTAssertEqual(index.search("kiné").map { $0.title }, ["Payer le kiné", "Appeler le kiné", "Kiné"])
        XCTAssertEqual(index.search("kiné").first?.subtitle, "À faire, jeudi 14 janvier")
        XCTAssertEqual(index.search("lina").first?.subtitle, "Responsable, 0600000000")
        XCTAssertEqual(index.search("netflix").first?.kind, .noted("subscriptions"))
        XCTAssertEqual(index.search("abonnement").count, 1)
        XCTAssertTrue(index.search("kiwis").isEmpty, "déjà dans le caddie")
    }

    /// Un retard annoncé compte une fois par créneau, et « combien de retards » le sait.
    func testOneDelayPerShift() {
        let day: Date = makeDate(cal, 2027, 1, 13, 15, 30)
        let shift: ShiftFact = ShiftFact(start: makeDate(cal, 2027, 1, 13, 16, 0), end: makeDate(cal, 2027, 1, 13, 20, 0))
        var delays: [QuoDelay] = QuoDelayRules.noting(QuoDelay(date: day, shiftStart: shift.start), in: [])
        delays = QuoDelayRules.noting(QuoDelay(date: day, cause: "Trafic", shiftStart: shift.start), in: delays)
        XCTAssertEqual(delays.map { $0.cause }, ["Trafic"])
        XCTAssertTrue(QuoDelayRules.isNoted(shift, in: delays))
        delays = QuoDelayRules.noting(QuoDelay(date: day), in: QuoDelayRules.noting(QuoDelay(date: day), in: delays))
        XCTAssertEqual(delays.count, 3, "sans créneau, on ne sait pas si c'est le même")
        let answer: AskAnswer = AskRules.answer("j'ai été en retard combien de fois ?", facts: AppFacts(), now: day, calendar: cal, kept: AskKeptData(delays: delays), money: { "\($0)" })
        XCTAssertEqual(answer.text, "3 retards notés ce mois-ci.")
        XCTAssertEqual(QuoDelayRules.message(cause: "Panne", arrival: nil, formal: false, calendar: cal), "Salut, je vais être en retard à cause d'une panne.")
    }

    /// « Dur » dans une note de journée vaut une journée difficile marquée, sans compter deux fois.
    func testAHardNoteIsARoughDay() {
        let day: Date = makeDate(cal, 2027, 1, 13, 0, 0)
        func note(_ day: Date, _ mood: String?) -> DayNote {
            return DayNote(id: UUID(), day: day, text: "Rush", tags: [], sessionUID: nil, createdAt: day, updatedAt: day, mood: mood)
        }
        let notes: [DayNote] = [note(day, "Dur"), note(makeDate(cal, 2027, 1, 14, 0, 0), "Dur"), note(makeDate(cal, 2027, 1, 15, 0, 0), "Bien")]
        let marked: [RoughDay] = [RoughDay(date: makeDate(cal, 2027, 1, 13, 21, 0))]
        XCTAssertEqual(RoughDayStore.count(marked, notes: notes, inMonthOf: day, calendar: cal), 2)
        XCTAssertTrue(RoughDayStore.isRough(makeDate(cal, 2027, 1, 14, 20, 0), marked: 0, notes: notes, calendar: cal))
        XCTAssertFalse(RoughDayStore.isRough(makeDate(cal, 2027, 1, 15, 20, 0), marked: 0, notes: notes, calendar: cal))
    }

    /// « Charge à venir » s'ouvre sur une semaine qui a un planning.
    func testLoadOpensOnAWeekWithShifts() {
        let now: Date = makeDate(cal, 2027, 1, 13, 12, 0)
        func shift(_ day: Int) -> ShiftFact { return ShiftFact(start: makeDate(cal, 2027, 1, day, 16, 0), end: makeDate(cal, 2027, 1, day, 20, 0)) }
        XCTAssertEqual(HorLoadRules.opening(shifts: [shift(15), shift(19)], now: now, calendar: cal), 1)
        XCTAssertEqual(HorLoadRules.opening(shifts: [shift(15)], now: now, calendar: cal), 0)
        XCTAssertEqual(HorLoadRules.opening(shifts: [shift(12), shift(26)], now: now, calendar: cal), 2)
        XCTAssertEqual(HorLoadRules.opening(shifts: [shift(12)], now: now, calendar: cal), 1)
    }

    /// Ce qu'on écrit sur une session se retrouve dans les notes de journée, sans les phrases écrites par l'app.
    func testSessionNotesAreInTheDayNotes() {
        func session(_ day: Int, _ note: String) -> SessionFact {
            var one: SessionFact = SessionFact(start: makeDate(cal, 2027, 1, day, 16, 0), end: makeDate(cal, 2027, 1, day, 20, 0))
            one.note = note
            return one
        }
        let auto: String = DayNotesRules.automatic[0]
        let sessions: [SessionFact] = [session(11, "Livraison en retard"), session(12, ""), session(13, auto), session(14, "Rush. \(auto)"), session(15, "Signal : Wi-Fi")]
        let notes: [DayNote] = DayNotesRules.fromSessions(sessions, calendar: cal)
        XCTAssertEqual(notes.map { $0.text }, ["Livraison en retard", "Rush."])
        XCTAssertEqual(notes.first?.sessionUID, sessions[0].id)
        XCTAssertEqual(DayNotesRules.search(notes, query: "livraison").count, 1)
        XCTAssertEqual(DayNotesRules.groupedByDay(notes, calendar: cal).count, 2)
    }
}
