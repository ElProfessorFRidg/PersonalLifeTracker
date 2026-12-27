import XCTest
@testable import PersonalLifeTracker

/// La période de paie : dite d'une phrase, puis suivie par ce qui s'envoie.
final class HoursToSendTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func at(_ year: Int, _ month: Int, _ day: Int) -> Date { return makeDate(calendar, year, month, day, 10, 0) }

    func testThePeriodIsSaidInOneSentence() {
        for text in ["ma paie va du 21 au 20", "ma période de paie c'est du 21 au 20", "les heures sont comptées du 21 au 20", "la paie s'arrête le 20"] {
            XCTAssertEqual(HoursToSend.closingDay(text), 20, text)
        }
        XCTAssertEqual(HoursToSend.closingDay("je suis payé du 26 au 25"), 25)
        XCTAssertEqual(HoursToSend.closingDay("ma paie va du 1er au 31"), 0)
        for other in ["combien d'heures du 21 au 20", "ma paie du 21 décembre au 20 janvier", "ma paie va du 5 au 20", "je suis payé le 5", "ma paie va du 21 au 20 ?", "congé payé du 21 au 25"] {
            XCTAssertNil(HoursToSend.closingDay(other), other)
        }
        XCTAssertEqual(HoursToSend.closingTitle(20), "Paie du 21 au 20")
    }

    func testTheFirstOfTheMonthSendsTheMonthBefore() {
        let january: DateInterval = HoursToSend.interval(now: at(2027, 1, 1), closingDay: 0, calendar: calendar)
        XCTAssertEqual(january.start, makeDate(calendar, 2026, 12, 1, 0, 0))
        XCTAssertEqual(january.end, makeDate(calendar, 2027, 1, 1, 0, 0))
        XCTAssertNil(HoursToSend.span(january, calendar: calendar))
        XCTAssertEqual(HoursToSend.interval(now: at(2027, 1, 12), closingDay: 0, calendar: calendar).start, makeDate(calendar, 2027, 1, 1, 0, 0))
        for (day, expected) in [(1, true), (2, false), (15, false), (29, false), (30, true), (31, true)] {
            XCTAssertEqual(HoursToSend.isTime(now: at(2027, 1, day), closingDay: 0, calendar: calendar), expected, "\(day)")
        }
    }

    func testAPeriodThatEndsOnThe20th() {
        let period: DateInterval = HoursToSend.interval(now: at(2027, 1, 20), closingDay: 20, calendar: calendar)
        XCTAssertEqual(period.start, makeDate(calendar, 2026, 12, 21, 0, 0))
        XCTAssertEqual(period.end, makeDate(calendar, 2027, 1, 21, 0, 0))
        XCTAssertEqual(HoursToSend.span(period, calendar: calendar), "du 21 au 20")
        XCTAssertTrue(HoursToSend.isTime(now: at(2027, 1, 20), closingDay: 20, calendar: calendar))
        XCTAssertFalse(HoursToSend.isTime(now: at(2027, 1, 31), closingDay: 20, calendar: calendar))
    }

    /// La proposition de l'Accueil suit la même période.
    func testTheHomeSuggestionFollowsThePeriod() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 20)]
        facts.sessions = [makeDate(calendar, 2026, 12, 18, 10, 0), makeDate(calendar, 2026, 12, 28, 10, 0), makeDate(calendar, 2027, 1, 12, 10, 0)].map { SessionFact(start: $0, end: $0.addingTimeInterval(4 * 3600)) }
        func pick(_ closing: Int, _ now: Date) -> SmartPick? {
            return SmartPicks.list(spot: .home, facts: facts, nudges: [], context: SmartContext(active: [], closingDay: closing), now: now, calendar: calendar).first { $0.moduleID == "proof_pack" }
        }
        XCTAssertEqual(pick(20, at(2027, 1, 20))?.title, "Tes heures du 21 au 20")
        XCTAssertEqual(pick(20, at(2027, 1, 20))?.reason.hasPrefix("8"), true)
        XCTAssertNil(pick(0, at(2027, 1, 20)))
        XCTAssertEqual(pick(0, at(2027, 1, 1))?.title, "Tes heures de décembre")
    }

    /// Le 1er janvier, Bilans s'ouvre sur décembre et sur 2026.
    func testTheRecapOpensOnWhatIsFilled() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [3, 10, 18].map { makeDate(calendar, 2026, 12, $0, 10, 0) }.map { SessionFact(start: $0, end: $0.addingTimeInterval(4 * 3600)) }
        XCTAssertEqual(BilansStats.opening(isYear: false, facts: facts, now: at(2027, 1, 1), calendar: calendar), -1)
        XCTAssertEqual(BilansStats.opening(isYear: true, facts: facts, now: at(2027, 1, 1), calendar: calendar), -1)
        XCTAssertEqual(BilansStats.opening(isYear: false, facts: facts, now: at(2026, 12, 20), calendar: calendar), 0)
        XCTAssertEqual(BilansStats.opening(isYear: false, facts: facts, now: at(2027, 3, 1), calendar: calendar), 0)
    }

    /// La fin d'un contrat se note d'une phrase, si elle est complète.
    func testTheEndOfAContractIsSaid() {
        let now: Date = at(2027, 1, 13)
        let cdd: ContractFact = ContractFact(kind: .cdd, start: at(2026, 9, 1), end: at(2027, 1, 31), weeklyHours: 13, hourlyGross: nil)
        func end(_ text: String, _ contract: ContractFact? = nil) -> Date? { return JobSaying.contractEnd(text, contract: contract ?? cdd, now: now, calendar: calendar) }
        for text in ["Mon contrat finit le 28 février", "mon contrat se termine le 28/02", "Mon CDD est prolongé jusqu'au 28 février 2027", "J'ai été prolongé jusqu'au 28 février", "Mon contrat va jusqu'au 28 février"] {
            XCTAssertEqual(end(text), makeDate(calendar, 2027, 2, 28, 0, 0), text)
        }
        XCTAssertEqual(end("Mon contrat est renouvelé jusqu'au 1er juin"), makeDate(calendar, 2027, 6, 1, 0, 0))
        XCTAssertNil(end("Mon contrat finit le 5 janvier"))
        XCTAssertEqual(end("Mon contrat finit le 5 juillet"), makeDate(calendar, 2027, 7, 5, 0, 0))
        for text in ["Mon contrat finit quand ?", "Mon contrat finit vendredi", "Mon contrat finit le 30 février", "Mon contrat finit dans 3 mois", "Mon contrat finit à 18h"] { XCTAssertNil(end(text), text) }
        XCTAssertNil(end("Mon contrat finit le 28 février", ContractFact(kind: .cdi, start: at(2026, 9, 1), end: nil, weeklyHours: 13, hourlyGross: nil)))
    }

    /// « Je bosse pas la semaine prochaine » enlève tous les créneaux de cette semaine, et d'elle seule.
    func testAWholeWeekLeavesThePlanning() {
        let now: Date = at(2027, 1, 13)
        var facts: AppFacts = AppFacts()
        facts.shifts = [14, 18, 20, 26].map { ShiftFact(id: UUID(), start: makeDate(calendar, 2027, 1, $0, 14, 0), end: makeDate(calendar, 2027, 1, $0, 18, 0), activity: .work) }
        func removed(_ text: String) -> [Int]? {
            return PlanChange.read(text, facts: facts, now: now, calendar: calendar)?.shifts.map { calendar.component(.day, from: $0.start) }
        }
        XCTAssertEqual(removed("Je bosse pas la semaine prochaine"), [18, 20])
        XCTAssertEqual(removed("Repos la semaine prochaine"), [18, 20])
        XCTAssertEqual(removed("Le resto est fermé demain"), [14])
        XCTAssertNil(removed("Repos la semaine prochaine ?"))
        XCTAssertNil(removed("Le resto est fermé samedi"))
    }

    /// Enlever un créneau de trop coûte cher : chaque phrase vise exactement ses jours, ou rien.
    func testOnlyTheNamedDaysLeave() {
        let now: Date = at(2027, 1, 13)
        var facts: AppFacts = AppFacts()
        facts.shifts = [13, 14, 16, 18, 19, 20, 23, 26].map { ShiftFact(id: UUID(), start: makeDate(calendar, 2027, 1, $0, 14, 0), end: makeDate(calendar, 2027, 1, $0, 18, 0), activity: .work) }
        let wanted: [(String, [Int])] = [
            ("Je bosse pas la semaine prochaine sauf samedi", [18, 19, 20]),
            ("Je bosse pas la semaine prochaine mais je bosse samedi", [18, 19, 20]),
            ("Je bosse pas mardi la semaine prochaine", [19]),
            ("Je travaille pas demain ni samedi", [14, 16]),
            ("Le resto est fermé mercredi prochain", [20]),
            ("Le magasin sera fermé du 18 au 20 janvier", [18, 19, 20])
        ]
        for one in wanted {
            XCTAssertEqual(PlanChange.read(one.0, facts: facts, now: now, calendar: calendar)?.shifts.map { calendar.component(.day, from: $0.start) }, one.1, one.0)
        }
        for text in ["Ma banque est fermée samedi", "Le lycée est fermé demain", "J'ai fermé samedi", "Je bosse pas samedi matin", "Je bosse pas beaucoup la semaine prochaine", "On ouvre pas avant 10h samedi"] {
            XCTAssertNil(PlanChange.read(text, facts: facts, now: now, calendar: calendar), text)
        }
    }

    func testASickDayAndASwappedDay() {
        let now: Date = at(2027, 1, 13)
        var facts: AppFacts = AppFacts()
        facts.shifts = [14, 16, 18, 20].map { ShiftFact(id: UUID(), start: makeDate(calendar, 2027, 1, $0, 14, 0), end: makeDate(calendar, 2027, 1, $0, 18, 0), activity: .work) }
        func day(_ date: Date) -> Int { return calendar.component(.day, from: date) }
        // « Depuis lundi » regarde derrière, jusqu'à aujourd'hui.
        let since: LeaveWish? = LeaveWish.read("Je suis malade depuis lundi", now: now, calendar: calendar)
        XCTAssertEqual(since.map { [day($0.first), day($0.last)] }, [11, 13])
        XCTAssertEqual(LeaveWish.read("Samedi off", now: now, calendar: calendar)?.kind, .other)
        XCTAssertNil(LeaveWish.read("Je suis pas malade demain", now: now, calendar: calendar))
        // Un arrêt ne supprime pas le créneau.
        let sick: QuickWish? = QuickWish.read("Je vais pas bosser demain je suis malade", categories: [], facts: facts, isRunning: false, now: now, calendar: calendar)
        guard case .leave(let leave)? = sick else { return XCTFail("\(String(describing: sick))") }
        XCTAssertEqual([day(leave.first), day(leave.last)], [14, 14])
        XCTAssertEqual(leave.kind, .sick)
        for text in ["J'échange samedi contre dimanche", "Je fais dimanche à la place de samedi"] {
            let change: PlanChange? = PlanChange.read(text, facts: facts, now: now, calendar: calendar)
            XCTAssertEqual(change?.shifts.map { day($0.start) }, [16], text)
            XCTAssertEqual(change?.moved, DateInterval(start: makeDate(calendar, 2027, 1, 17, 14, 0), end: makeDate(calendar, 2027, 1, 17, 18, 0)), text)
        }
        XCTAssertEqual(PlanChange.read("Supprime mon planning de la semaine prochaine", facts: facts, now: now, calendar: calendar)?.shifts.map { day($0.start) }, [18, 20])
        XCTAssertEqual(PlanChange.read("Pas de taf samedi finalement", facts: facts, now: now, calendar: calendar)?.shifts.map { day($0.start) }, [16])
        XCTAssertNil(PlanChange.read("Supprime tout mon planning", facts: facts, now: now, calendar: calendar))
        XCTAssertEqual(BigDays.read("Je suis en vacances dans 3 semaines", now: now, calendar: calendar)?.name, "Vacances")
    }

    /// Corriger le passé vise la bonne session, ou rien : cours et taf le même jour, moitié de journée, plusieurs jours.
    func testAPastCorrectionAimsAtTheRightSession() {
        let now: Date = at(2027, 1, 13)
        var facts: AppFacts = AppFacts()
        func session(_ activity: ActivityType, _ day: Int, _ start: Int, _ end: Int) -> SessionFact {
            return SessionFact(activity: activity, start: makeDate(calendar, 2027, 1, day, start, 0), end: makeDate(calendar, 2027, 1, day, end, 0))
        }
        // Le taf le matin, les cours l'après-midi : la dernière session n'est pas la bonne.
        facts.sessions = [session(.work, 12, 8, 12), session(.education, 12, 14, 18)]
        func read(_ text: String) -> VoiceChange? {
            guard case .change(let change)? = AskReading.correction(text, facts: facts, now: now, calendar: calendar) else { return nil }
            return change
        }
        for text in ["J'ai pas bossé hier", "J'ai pas bossé hier matin"] {
            XCTAssertEqual(read(text)?.sessionID, facts.sessions[0].id, text)
            XCTAssertEqual(read(text)?.action, .delete, text)
        }
        XCTAssertEqual(read("J'ai bossé 5h hier")?.sessionID, facts.sessions[0].id)
        XCTAssertEqual(read("J'ai pas eu cours hier")?.sessionID, facts.sessions[1].id)
        for text in ["J'ai pas bossé hier soir", "J'ai pas bossé la semaine dernière", "Supprime tout sauf hier", "Supprime toutes mes sessions"] { XCTAssertNil(read(text), text) }
        XCTAssertEqual(read("Rallonge ma session d'hier de 30 min")?.action, .setEnd(makeDate(calendar, 2027, 1, 12, 18, 30)))
        XCTAssertEqual(read("J'ai bossé de 22h à 6h cette nuit")?.action, .create(start: makeDate(calendar, 2027, 1, 12, 22, 0), end: makeDate(calendar, 2027, 1, 13, 6, 0), activity: .work))
    }

    /// Un taux à zéro ne divise rien.
    func testAFreeInternshipHasNoRatePerMinute() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(kind: .stage, start: at(2026, 9, 1), weeklyHours: 35, hourlyGross: 0)]
        let answer: AskAnswer = AskRules.answer("combien je gagne à la minute", facts: facts, now: at(2027, 1, 13), calendar: calendar, money: { "\($0)" })
        XCTAssertFalse(answer.text.isEmpty)
    }
}
