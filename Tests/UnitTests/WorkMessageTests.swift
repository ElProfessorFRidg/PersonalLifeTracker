import XCTest
@testable import PersonalLifeTracker

final class WorkMessageTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 12, day, hour, minute) }

    private func known(_ shifts: [ShiftFact], sessions: [SessionFact] = [], now: Date) -> WorkMessageFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = shifts
        facts.sessions = sessions
        return WorkMessageFacts.make(facts: facts, boss: "Karim", me: "Léa", now: now, calendar: cal)
    }

    private func text(_ kind: WorkMessageKind, _ facts: WorkMessageFacts, formal: Bool = false, now: Date) -> String {
        return WorkMessage.text(kind, facts: facts, formal: formal, delay: 10, day: at(26, 0), now: now, calendar: cal)
    }

    func testLateSaysWhenYouArrive() {
        let shift: ShiftFact = ShiftFact(start: at(17, 14), end: at(17, 19))
        // Le retard part du créneau, commencé ou pas : dix minutes de retard, c'est 14 h 10.
        XCTAssertEqual(text(.late, known([shift], now: at(17, 13, 40)), now: at(17, 13, 40)),
                       "Salut Karim,\nJe vais avoir 10 min de retard, j'arrive vers 14:10. Pardon pour l'attente !")
        XCTAssertTrue(text(.late, known([shift], now: at(17, 14, 5)), formal: true, now: at(17, 14, 5)).contains("j'arriverai vers 14:10"))
        XCTAssertEqual(known([shift], now: at(17, 13, 40)).likely(now: at(17, 13, 40), calendar: cal), .late)
    }

    func testTransportSaysThePriceAndTheShare() {
        var facts: WorkMessageFacts = known([], now: at(17, 9))
        XCTAssertFalse(text(.transport, facts, now: at(17, 9)).contains("€"))
        facts.passCents = 7300
        facts.refundCents = 3129
        let message: String = text(.transport, facts, formal: true, now: at(17, 9)).replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertTrue(message.contains("à 73 € par mois") || message.contains("à 73,00 € par mois"), message)
        XCTAssertTrue(message.contains("31,29 € par mois"), message)
    }

    func testAdvanceSaysTheHoursAlreadyDone() {
        let done: SessionFact = SessionFact(start: at(16, 14), end: at(16, 19))
        XCTAssertEqual(text(.advance, known([], sessions: [done], now: at(17, 9)), now: at(17, 9)).replacingOccurrences(of: "\u{00A0}", with: " "),
                       "Salut Karim,\nEst-ce que je pourrais avoir un acompte sur ma paie de décembre ? J'ai déjà fait 5 h ce mois-ci. Merci !")
        XCTAssertFalse(text(.advance, known([], now: at(17, 9)), now: at(17, 9)).contains("déjà"))
    }

    func testLeaveNamesItsDates() {
        let now: Date = at(17, 9)
        var facts: AppFacts = AppFacts()
        facts.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 2, 10, 0, 0), endDay: makeDate(cal, 2027, 2, 15, 0, 0), kind: "paid")]
        var mine: WorkMessageFacts = WorkMessageFacts.make(facts: facts, boss: "Karim", me: "Léa", now: now, calendar: cal)
        XCTAssertEqual(text(.leave, mine, now: now), "Salut Karim,\nEst-ce que je pourrais avoir mes congés du 10 au 15 février ? Dis-moi si ça te va. Merci !")
        mine.leaveLast = mine.leaveFirst
        XCTAssertTrue(text(.leave, mine, formal: true, now: now).contains("mes congés payés le mercredi 10 février. Pourriez-vous"))
        // Rien de noté : une semaine entière, dans un mois.
        XCTAssertTrue(text(.leave, known([], now: now), now: now).contains("du 18 au 24 janvier"))
    }

    func testStartedShiftWithASessionIsNotLate() {
        let today: ShiftFact = ShiftFact(start: at(17, 14), end: at(17, 19)), next: ShiftFact = ShiftFact(start: at(18, 9), end: at(18, 12))
        let session: SessionFact = SessionFact(activity: .work, start: at(17, 13, 58), end: nil, placeID: nil)
        XCTAssertEqual(known([next, today], sessions: [session], now: at(17, 14, 30)).shift, next)
        XCTAssertEqual(known([next, today], now: at(17, 14, 30)).shift, today)
    }

    func testSickNamesTheShift() {
        let facts: WorkMessageFacts = known([ShiftFact(start: at(18, 9), end: at(18, 12))], now: at(17, 20))
        XCTAssertTrue(text(.sick, facts, now: at(17, 20)).contains("venir demain de 09:00 à 12:00."))
        XCTAssertFalse(text(.sick, known([], now: at(17, 20)), now: at(17, 20)).contains("demain"))
    }

    func testPlanningAndPayNameTheirDates() {
        // Jeudi 17 : la semaine du 21 n'a rien.
        let facts: WorkMessageFacts = known([ShiftFact(start: at(18, 9), end: at(18, 12))], now: at(17, 20))
        XCTAssertTrue(text(.schedule, facts, now: at(17, 20)).contains("le planning de la semaine du 21 décembre ?"))
        XCTAssertTrue(text(.pay, facts, now: at(17, 20)).contains("ma paie de novembre."))
        var october: WorkMessageFacts = facts
        october.month = makeDate(cal, 2026, 10, 1, 0, 0)
        october.monthMinutes = 90
        XCTAssertTrue(text(.missingHours, october, formal: true, now: at(17, 20)).contains("ma paie d'octobre. J'ai noté 1 h 30."))
        XCTAssertTrue(text(.pay, october, formal: true, now: at(17, 20)).hasSuffix("\nLéa"))
    }

    func testEveryMessageReadsWell() {
        for facts in [known([], now: at(17, 9)), known([ShiftFact(start: at(17, 14), end: at(17, 19))], now: at(17, 9))] {
            for kind in WorkMessageKind.allCases {
                for formal in [true, false] {
                    let line: String = text(kind, facts, formal: formal, now: at(17, 9))
                    XCTAssertFalse(line.contains("  ") || line.contains(" .") || line.contains(" ,") || line.contains("0 h"), line)
                    XCTAssertFalse(line.contains("\u{2014}"), line)
                    XCTAssertEqual(line.hasPrefix("Bonjour,"), formal, line)
                    if formal { XCTAssertNil(line.range(of: "\\b(tu|te|ton|ta)\\b", options: .regularExpression), line) }
                }
            }
        }
    }

    func testSiriAsksOnce() throws {
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: "WorkMessageTests"))
        defer { defaults.removePersistentDomain(forName: "WorkMessageTests") }
        WorkMessageAsk.save("sick", defaults: defaults)
        XCTAssertEqual(WorkMessageAsk.take(defaults: defaults), .sick)
        XCTAssertNil(WorkMessageAsk.take(defaults: defaults))
        WorkMessageAsk.save("inconnu", defaults: defaults)
        XCTAssertNil(WorkMessageAsk.take(defaults: defaults))
    }

    func testMinimumWageMessageNamesTheGap() {
        var facts: WorkMessageFacts = known([], now: at(16, 9))
        (facts.rateCents, facts.smicCents, facts.gapCents) = (1200, 1251, 820)
        XCTAssertEqual(facts.likely(now: at(16, 9), calendar: cal), .minimum)
        let polite: String = text(.minimum, facts, formal: true, now: at(16, 9))
        XCTAssertTrue(polite.contains("12,00\u{00A0}€ brut de l'heure, alors que le SMIC est à 12,51\u{00A0}€"), polite)
        XCTAssertTrue(polite.contains("il manque 8,20\u{00A0}€ brut"), polite)
        facts.gapCents = 0
        XCTAssertFalse(text(.minimum, facts, formal: false, now: at(16, 9)).contains("il manque"))
    }

    func testInternshipMessageNamesTheMinimum() {
        var facts: WorkMessageFacts = known([], now: at(17, 9))
        facts.internCents = 450
        XCTAssertTrue(text(.internship, facts, formal: true, now: at(17, 9)).replacingOccurrences(of: "\u{00A0}", with: " ").contains("obligatoire, au moins 4,50 € de l'heure."))
    }

    /// Exemple de service-public F16734 : 147 h, 140 h et 154 h en 2026, 1 984,50 € en tout.
    func testInternPayFollowsTheOfficialExample() {
        var stage: ContractFact = ContractFact(kind: .stage, start: makeDate(cal, 2026, 1, 1, 0, 0), end: makeDate(cal, 2026, 3, 31, 0, 0), weeklyHours: 35)
        var facts: AppFacts = AppFacts()
        facts.contracts = [stage]
        for (month, days) in [(1, 21), (2, 20), (3, 22)] {
            facts.sessions += (1...days).map { SessionFact(start: makeDate(cal, 2026, month, $0, 9, 0), end: makeDate(cal, 2026, month, $0, 16, 0)) }
        }
        let now: Date = makeDate(cal, 2026, 3, 31, 18, 0)
        let pay: InternPay = InternPay.of(stage, facts: facts, now: now, calendar: cal)
        XCTAssertEqual([pay.doneMinutes, pay.doneCents, pay.monthCents], [441 * 60, 198_450, 69_300])
        XCTAssertTrue(pay.isDue)
        // Deux mois pile : rien d'obligatoire. Un jour de plus : si.
        facts.sessions = []
        stage.end = makeDate(cal, 2026, 2, 28, 0, 0)
        XCTAssertFalse(InternPay.of(stage, facts: facts, now: now, calendar: cal).isDue)
        stage.end = makeDate(cal, 2026, 3, 1, 0, 0)
        XCTAssertTrue(InternPay.of(stage, facts: facts, now: now, calendar: cal).isDue)
        XCTAssertEqual([2025, 2026, 2027].map { InternPay.rateCents(on: makeDate(cal, $0, 6, 1, 0, 0), calendar: cal) }, [435, 450, 450])
        facts.contracts = [ContractFact(kind: .apprentissage, start: makeDate(cal, 2026, 1, 1, 0, 0))]
        XCTAssertNil(InternPay.current(facts, now: now, calendar: cal))
    }

    func testInternshipKeepsTheWholeGross() throws {
        let name: String = "intern-ratio-tests"
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        PayPreferences.followInternship(true, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), 1)
        PayPreferences.followInternship(false, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), PayPreferences.defaultNetRatio)
        // Un ratio réglé à la main ne bouge jamais.
        defaults.set(0.82, forKey: PayPreferences.Key.netRatio)
        PayPreferences.followInternship(true, defaults: defaults)
        PayPreferences.followInternship(false, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), 0.82)
    }

    /// L'heure pendant le taf, le jour après, et le sujet passe devant une fois l'arrêt noté.
    func testAccidentSaysWhen() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2026, 12, 26, 15, 20)
        var facts: AppFacts = AppFacts()
        func read(_ at: Date) -> WorkMessageFacts { return WorkMessageFacts.make(facts: facts, boss: "", me: "", now: at, calendar: cal) }
        func say(_ at: Date) -> String { return WorkMessage.text(.accident, facts: read(at), formal: false, delay: 0, day: at, now: at, calendar: cal) }
        XCTAssertTrue(say(now).contains("J'ai eu un accident au taf. Tu peux"))
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2026, 12, 26, 14, 0), end: nil)]
        XCTAssertTrue(say(now).contains("au taf aujourd'hui vers 15:20."))
        facts.sessions[0].end = makeDate(cal, 2026, 12, 26, 15, 30)
        XCTAssertTrue(say(makeDate(cal, 2026, 12, 26, 18, 0)).contains("au taf aujourd'hui."))
        XCTAssertTrue(say(makeDate(cal, 2026, 12, 27, 9, 0)).contains("au taf hier."))
        XCTAssertNotEqual(read(now).likely(now: now, calendar: cal), .accident)
        facts.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 12, 26, 0, 0), endDay: makeDate(cal, 2026, 12, 28, 0, 0), kind: "accident")]
        XCTAssertEqual(read(now).likely(now: now, calendar: cal), .accident)
    }

    /// Ce que la phrase dit déjà entre dans le message : le jour, les minutes, les dates.
    func testWhatYouSaidIsInTheMessage() {
        let now: Date = at(15, 9)
        func said(_ text: String) -> WorkMessageSaid { return WorkMessageSaid.read(text, now: now, calendar: cal) }
        XCTAssertEqual(said("Je peux pas venir samedi").day, at(19, 0))
        XCTAssertEqual(said("J'aurai 25 min de retard").delay, 25)
        XCTAssertEqual(said("Je suis en retard d'une demi-heure").delay, 30)
        XCTAssertNil(said("Je suis malade").day)
        XCTAssertEqual(said("Je veux partir en vacances du 3 au 10 août ?").leave, DateInterval(start: makeDate(cal, 2027, 8, 3, 0, 0), end: makeDate(cal, 2027, 8, 10, 0, 0)))
        XCTAssertEqual(said("Je veux partir en vacances en août").leave, DateInterval(start: makeDate(cal, 2027, 8, 2, 0, 0), end: makeDate(cal, 2027, 8, 8, 0, 0)))
        XCTAssertNil(said("C'est quand les vacances ?").leave)
        let shifts: [ShiftFact] = [ShiftFact(start: at(16, 14), end: at(16, 19)), ShiftFact(start: at(19, 9), end: at(19, 13))]
        var facts: WorkMessageFacts = known(shifts, now: now)
        facts.shift = said("Malade, je viendrai pas samedi").shift(in: shifts, calendar: cal) ?? facts.shift
        XCTAssertTrue(text(.sick, facts, now: now).contains("samedi 19 décembre de 09:00 à 13:00"), text(.sick, facts, now: now))
    }

    /// Le message se voit sans descendre : peu de sujets, et le choisi toujours là.
    func testTopicsStayShort() {
        let first = WorkMessage.topics(likely: .sick, shown: .sick, arrived: nil, special: [.minimum], showsAll: false)
        XCTAssertEqual(first.list, [.sick, .minimum, .late, .dayOff, .schedule])
        XCTAssertGreaterThan(first.hidden, 5)
        XCTAssertEqual(WorkMessage.topics(likely: .sick, shown: .leave, arrived: .leave, special: [], showsAll: false).list, [.leave])
        XCTAssertEqual(WorkMessage.topics(likely: .sick, shown: .internship, arrived: nil, special: [], showsAll: false).list.first, .internship)
        let all = WorkMessage.topics(likely: .sick, shown: .sick, arrived: .sick, special: [], showsAll: true)
        XCTAssertEqual(all.hidden, 0)
        XCTAssertEqual(all.list.count, Set(all.list).count)
    }
}
