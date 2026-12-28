import XCTest
@testable import PersonalLifeTracker

/// Lundi 16 novembre 2026 en UTC. Toutes les valeurs attendues sont calculées à la main.
final class AccueilMotsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func input(_ now: Date) -> MotsInput {
        return MotsInput(now: now, calendar: cal)
    }

    private func taf(_ start: Date, _ end: Date) -> AccueilSlot {
        return AccueilSlot(start: start, end: end, activity: .work)
    }

    // MARK: Prénom

    /// Rien au planning, mais c'est ton jour : l'Accueil ne dit pas que la journée est à toi.
    func testUsualShiftBeatsNothing() {
        var i: MotsInput = input(nov16(8, 0))
        i.usual = ShiftFact(start: nov16(9, 0), end: nov16(15, 0), activity: .work)
        XCTAssertEqual(AccueilMots.moment(i), .usual(at: "09:00", day: nil))
        i.usual = ShiftFact(start: nov17(9, 0), end: nov17(15, 0), activity: .work)
        XCTAssertEqual(AccueilMots.moment(i), .usual(at: "09:00", day: "demain"))
        i.usual = nil
        XCTAssertEqual(AccueilMots.moment(i), .nothing)
    }

    func testFirstNameIsReadNextToAFamilyNameInCapitals() {
        XCTAssertEqual(FirstName.guess(planning: "DUPONT Léa"), FirstName.Guess(name: "Léa", isSure: true))
        XCTAssertEqual(FirstName.guess(planning: "LD, jean-marc MARTIN"), FirstName.Guess(name: "Jean-marc", isSure: true))
    }

    /// Un mot seul peut être un nom de famille : proposé en grisé, jamais dit tout haut.
    func testLoneWordIsOnlyAHint() {
        XCTAssertEqual(FirstName.guess(planning: "Léa"), FirstName.Guess(name: "Léa", isSure: false))
        XCTAssertEqual(FirstName.guess(planning: "DUPONT"), FirstName.Guess(name: "Dupont", isSure: false))
        XCTAssertNil(FirstName.shown(typed: "", planning: "DUPONT"))
        XCTAssertEqual(FirstName.shown(typed: "", planning: "DUPONT Léa"), "Léa")
        XCTAssertEqual(FirstName.shown(typed: "  zoé ", planning: "DUPONT Léa"), "Zoé")
    }

    func testInitialsAreNotAName() {
        XCTAssertNil(FirstName.guess(planning: "LD"))
        XCTAssertNil(FirstName.guess(planning: "L. D., LMD"))
        XCTAssertNil(FirstName.guess(planning: ""))
    }

    // MARK: Bonjour

    /// Du 1er janvier 2001 au 16 novembre 2026 : 9 450 jours, divisible par 3.
    func testHelloFollowsTheHour() {
        XCTAssertEqual(AccueilMots.dayNumber(nov16(8, 0), calendar: cal), 9450)
        XCTAssertEqual(AccueilMots.hello(name: "Léa", now: nov16(8, 0), calendar: cal), "Bonjour Léa")
        XCTAssertEqual(AccueilMots.hello(name: "Léa", now: nov16(18, 0), calendar: cal), "Bonsoir Léa")
        XCTAssertEqual(AccueilMots.hello(name: "Léa", now: nov16(4, 59), calendar: cal), "Bonsoir Léa")
        XCTAssertEqual(AccueilMots.hello(name: "Léa", now: makeDate(cal, 2026, 11, 18, 9, 0), calendar: cal), "Salut Léa")
        XCTAssertEqual(AccueilMots.hello(name: nil, now: nov16(8, 0), calendar: cal), "Bonjour")
    }

    // MARK: Moment

    /// La nuit du 31 : au taf à minuit, et le compte à rebours sinon.
    func testNewYearsEve() {
        var i: MotsInput = input(makeDate(cal, 2027, 1, 1, 0, 5))
        i.running = SessionFact(activity: .work, start: makeDate(cal, 2026, 12, 31, 20, 0))
        i.plannedEnd = makeDate(cal, 2027, 1, 1, 4, 0)
        XCTAssertEqual(AccueilMots.moment(i), .newYearShift(year: 2027, end: "04:00"))
        i.plannedEnd = makeDate(cal, 2027, 1, 1, 0, 0)
        XCTAssertEqual(AccueilMots.moment(i), .overdue)
        XCTAssertEqual(AccueilMots.moment(input(makeDate(cal, 2026, 12, 31, 23, 36))), .fete("2027 dans 24 min. Demain, c'est férié.", hasShift: false))
        XCTAssertEqual(AccueilMots.moment(input(makeDate(cal, 2026, 12, 31, 20, 0))), .fete("Bonne fin d'année ! Demain, c'est férié.", hasShift: false))
    }

    func testDeepNightSendsYouToBed() {
        var i: MotsInput = input(nov16(1, 30))
        i.next = taf(nov16(9, 45), nov16(18, 0))
        i.isBetweenServices = true
        XCTAssertEqual(AccueilMots.moment(i), .deepNight(at: "09:45"))
        i.next = taf(nov16(3, 0), nov16(9, 0))
        XCTAssertNotEqual(AccueilMots.moment(i), .deepNight(at: "03:00"))
    }

    func testLaterTodayGivesTheWaitToFiveMinutes() {
        var i: MotsInput = input(nov16(14, 48))
        i.next = taf(nov16(18, 0), nov16(21, 0))
        XCTAssertEqual(AccueilMots.moment(i), .later(minutes: 190, at: "18:00", activity: .work))
        i.now = nov16(17, 15)
        XCTAssertEqual(AccueilMots.moment(i), .soon(minutes: 45))
        // Le midi déjà fait : c'est une coupure.
        i.isBetweenServices = true
        XCTAssertEqual(AccueilMots.moment(i), .soon(minutes: 45))
        i.now = nov16(14, 48)
        XCTAssertEqual(AccueilMots.moment(i), .split(minutes: 190, at: "18:00"))
    }

    func testRunningSessionCountsDownToThePlannedEnd() {
        var i: MotsInput = input(nov16(18, 5))
        i.running = SessionFact(start: nov16(18, 0), end: nil)
        i.plannedEnd = nov16(21, 0)
        XCTAssertEqual(AccueilMots.moment(i), .started)
        i.now = nov16(19, 0)
        XCTAssertEqual(AccueilMots.moment(i), .remaining(minutes: 120, end: "21:00", isPastHalf: false))
        i.now = nov16(20, 40)
        XCTAssertEqual(AccueilMots.moment(i), .remaining(minutes: 20, end: "21:00", isPastHalf: true))
        i.now = nov16(21, 0)
        XCTAssertEqual(AccueilMots.moment(i), .overdue)
        i.isPaused = true
        XCTAssertEqual(AccueilMots.moment(i), .paused)
    }

    func testRunningWithoutAPlannedEndNeverPromisesOne() {
        var i: MotsInput = input(nov16(19, 0))
        i.running = SessionFact(start: nov16(18, 0), end: nil)
        XCTAssertEqual(AccueilMots.moment(i), .running(since: "18:00"))
        i.running = SessionFact(activity: .shopping, start: nov16(18, 0), end: nil)
        XCTAssertEqual(AccueilMots.moment(i), .errand(since: "18:00"))
    }

    func testEarlyStartTomorrowIsToldTheEveningBefore() {
        var i: MotsInput = input(nov16(20, 30))
        i.next = taf(nov17(7, 0), nov17(12, 0))
        i.doneMinutes = 240
        XCTAssertEqual(AccueilMots.moment(i), .earlyTomorrow(at: "07:00"))
        i.now = nov16(19, 30)
        XCTAssertEqual(AccueilMots.moment(i), .done(minutes: 240, gap: nil))
        i.doneMinutes = 0
        XCTAssertEqual(AccueilMots.moment(i), .tomorrow(at: "07:00", activity: .work))
    }

    func testFreeDaysAreCountedFromToday() {
        var i: MotsInput = input(nov16(10, 0))
        i.next = taf(makeDate(cal, 2026, 11, 20, 18, 0), makeDate(cal, 2026, 11, 20, 21, 0))
        XCTAssertEqual(AccueilMots.moment(i), .free(days: 4, until: "vendredi"))
        i.next = taf(makeDate(cal, 2026, 12, 1, 18, 0), makeDate(cal, 2026, 12, 1, 21, 0))
        XCTAssertEqual(AccueilMots.moment(i), .free(days: 15, until: "le 1er décembre"))
    }

    /// Un arrêt maladie n'est pas des vacances, et un congé d'un autre type ne se commente pas.
    func testSickLeaveIsNeverAHoliday() {
        var i: MotsInput = input(nov16(10, 0))
        i.leave = LeaveFact(startDay: nov16(0, 0), endDay: nov17(0, 0), kind: "paid")
        XCTAssertEqual(AccueilMots.moment(i), .leave(daysLeft: 2))
        i.leave = LeaveFact(startDay: nov16(0, 0), endDay: nov17(0, 0), kind: "sick")
        XCTAssertEqual(AccueilMots.moment(i), .sick)
        i.leave = LeaveFact(startDay: nov16(0, 0), endDay: nov17(0, 0), kind: "other")
        XCTAssertEqual(AccueilMots.moment(i), .away)
        for text in AccueilMots.variants(.sick, now: i.now, calendar: cal) + AccueilMots.variants(.away, now: i.now, calendar: cal) {
            XCTAssertFalse(text.lowercased().contains("profit"), text)
        }
    }

    /// Un créneau resté au planning pendant un congé payé n'appelle pas à y aller.
    func testLeaveCoversAShiftLeftInThePlanning() {
        let slot: AccueilSlot = taf(nov16(18, 0), nov16(21, 0))
        var i: MotsInput = input(nov16(10, 0))
        i.leave = LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0), kind: "paid")
        i.next = slot
        XCTAssertEqual(AccueilMots.moment(i), .leave(daysLeft: 1))
        i.now = nov16(18, 30)
        i.idle = .missed(slot, from: nov16(18, 0))
        i.next = nil
        XCTAssertEqual(AccueilMots.moment(i), .leave(daysLeft: 1))
    }

    func testChristmasAndTheJobAnniversary() {
        var i: MotsInput = input(makeDate(cal, 2026, 12, 25, 10, 0))
        XCTAssertEqual(AccueilMots.phrase(i), "Joyeux Noël !")
        i.next = taf(makeDate(cal, 2026, 12, 25, 18, 0), makeDate(cal, 2026, 12, 25, 21, 0))
        XCTAssertEqual(AccueilMots.phrase(i), "Joyeux Noël ! Et courage pour tout à l'heure.")
        var j: MotsInput = input(nov16(10, 0))
        j.contract = ContractFact(start: makeDate(cal, 2024, 11, 16, 0, 0), employerName: "Épicerie")
        XCTAssertEqual(AccueilMots.phrase(j), "2 ans chez Épicerie aujourd'hui, bravo !")
        j.contract = ContractFact(start: nov16(0, 0), employerName: "Épicerie")
        XCTAssertEqual(AccueilMots.moment(j), .nothing)
    }

    // MARK: Veille de férié

    /// Jeudi 24 décembre 2026, 17:44, rien au planning ni demain : la phrase dit que demain est férié.
    func testChristmasEveSaysTomorrowIsAHoliday() {
        let i: MotsInput = input(makeDate(cal, 2026, 12, 24, 17, 44))
        let list: [String] = AccueilMots.variants(AccueilMots.moment(i), now: i.now, calendar: cal)
        XCTAssertTrue(list.allSatisfy { $0.contains("Demain, c'est férié.") }, list.joined(separator: " / "))
    }

    /// Mercredi 10 novembre 2027, veille du 11.
    func testHolidayEveChangesWithThePlanning() {
        var i: MotsInput = input(makeDate(cal, 2027, 11, 10, 19, 0))
        XCTAssertEqual(AccueilMots.moment(i), .holidayTomorrow(at: nil))
        i.next = taf(makeDate(cal, 2027, 11, 11, 10, 0), makeDate(cal, 2027, 11, 11, 15, 0))
        XCTAssertEqual(AccueilMots.moment(i), .holidayTomorrow(at: "10:00"))
        XCTAssertNotEqual(AccueilMots.moment(input(makeDate(cal, 2027, 11, 9, 19, 0))), .holidayTomorrow(at: nil))
    }

    // MARK: Phrases

    func testPhraseStaysAllDayAndChangesTheNextOne() {
        var seen: [String] = []
        for offset in 0..<5 {
            let day: Date = cal.date(byAdding: .day, value: offset, to: nov16(9, 0))!
            let morning: String = AccueilMots.phrase(input(day))
            XCTAssertEqual(morning, AccueilMots.phrase(input(day.addingTimeInterval(3600))))
            seen.append(morning)
        }
        XCTAssertEqual(Set(seen).count, 5)
    }

    func testTheEveningHasItsOwnPhraseOnACalmDay() {
        for offset in 0..<5 {
            let day: Date = cal.date(byAdding: .day, value: offset, to: nov16(9, 0))!
            let evening: Date = day.addingTimeInterval(11 * 3600)
            XCTAssertNotEqual(AccueilMots.phrase(input(day)), AccueilMots.phrase(input(evening)))
            XCTAssertNotEqual(AccueilMots.phrase(input(evening)), AccueilMots.phrase(input(day.addingTimeInterval(24 * 3600))))
        }
    }

    func testTheEveningSpeaksOfTheEvening() {
        for moment in [MotsMoment.nothing, .tomorrow(at: "17:00", activity: .work), .leave(daysLeft: 1)] {
            for text in AccueilMots.variants(moment, now: nov16(21, 0), calendar: cal) { XCTAssertFalse(text.lowercased().contains("journée"), text) }
        }
    }

    /// Vendredi 20 novembre au soir, congé dès lundi : plus rien avant, c'est déjà les vacances.
    func testLeaveStartsWithTheLastShift() {
        var i: MotsInput = input(makeDate(cal, 2026, 11, 20, 21, 30))
        i.nextLeave = LeaveFact(startDay: makeDate(cal, 2026, 11, 23, 0, 0), endDay: makeDate(cal, 2026, 11, 29, 0, 0), kind: "paid")
        i.doneMinutes = 240
        XCTAssertEqual(AccueilMots.moment(i), .leaveAhead(days: 7, from: "lundi"))
        i.now = makeDate(cal, 2026, 11, 22, 21, 30)
        XCTAssertEqual(AccueilMots.moment(i), .leaveAhead(days: 7, from: "demain"))
        i.now = makeDate(cal, 2026, 11, 20, 21, 30)
        i.next = taf(makeDate(cal, 2026, 11, 21, 9, 0), makeDate(cal, 2026, 11, 21, 13, 0))
        XCTAssertNotEqual(AccueilMots.moment(i), .leaveAhead(days: 7, from: "lundi"), "Encore un samedi de taf")
    }

    func testAFinishedContractGetsAWordNotOldHabits() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), end: nov16(0, 0), weeklyHours: 14)]
        facts.sessions = (0..<10).map { (week: Int) -> SessionFact in
            let day: Date = cal.date(byAdding: .day, value: -7 * week, to: makeDate(cal, 2026, 11, 14, 9, 0)) ?? nov16(9, 0)
            return SessionFact(start: day, end: day.addingTimeInterval(8 * 3600))
        }.reversed()
        let after: Date = makeDate(cal, 2026, 11, 17, 10, 0)
        let found: FinishedContract? = FinishedContract.last(facts, now: after, calendar: cal)
        XCTAssertEqual(found?.days, 1)
        XCTAssertEqual(found?.minutes, 80 * 60)
        XCTAssertTrue(Lexique.lines(facts: facts, now: after, calendar: cal).isEmpty)
        XCTAssertFalse(Lexique.lines(facts: facts, now: makeDate(cal, 2026, 11, 14, 20, 0), calendar: cal).isEmpty, "Contrat en cours")
        // Encore du taf prévu, ou un autre contrat : rien n'est fini.
        var busy: AppFacts = facts
        busy.shifts = [ShiftFact(start: makeDate(cal, 2026, 11, 20, 9, 0), end: makeDate(cal, 2026, 11, 20, 12, 0))]
        XCTAssertNil(FinishedContract.last(busy, now: after, calendar: cal))
        facts.contracts.append(ContractFact(start: makeDate(cal, 2026, 10, 1, 0, 0), weeklyHours: 5))
        XCTAssertNil(FinishedContract.last(facts, now: after, calendar: cal))
    }

    /// 17 h après une journée de cours : la journée n'a pas été « à toi ».
    func testAfterClassesTheDayWasNotFree() {
        let slots: [AccueilSlot] = [AccueilSlot(start: nov16(8, 0), end: nov16(12, 0), activity: .education), AccueilSlot(start: nov16(13, 0), end: nov16(17, 0), activity: .education)]
        XCTAssertFalse(AccueilRules.isAfterClasses(slots, now: nov16(12, 30), calendar: cal))
        XCTAssertTrue(AccueilRules.isAfterClasses(slots, now: nov16(17, 5), calendar: cal))
        XCTAssertFalse(AccueilRules.isAfterClasses([AccueilSlot(start: nov16(8, 0), end: nov16(12, 0), activity: .work)], now: nov16(17, 5), calendar: cal))
        var i: MotsInput = MotsInput(now: nov16(17, 5), calendar: cal)
        i.next = AccueilSlot(start: nov17(8, 0), end: nov17(12, 0), activity: .education)
        i.isAfterClasses = true
        XCTAssertEqual(AccueilMots.moment(i), .classesOver(isLastOfWeek: false))
        i.doneMinutes = 480
        XCTAssertNotEqual(AccueilMots.moment(i), .classesOver(isLastOfWeek: false), "Cours comptés : le total suffit")
    }

    /// Le dernier service d'un contrat : dit le jour même, avant et pendant, jamais si le planning s'arrête bien avant la fin.
    func testTheLastServiceOfAContractGetsAWord() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(kind: .saisonnier, start: makeDate(cal, 2026, 9, 1, 0, 0), end: makeDate(cal, 2026, 11, 18, 0, 0), weeklyHours: 35)]
        facts.shifts = (12...16).map { ShiftFact(start: makeDate(cal, 2026, 11, $0, 14, 0), end: makeDate(cal, 2026, 11, $0, 20, 0)) }
        XCTAssertEqual(FinishedContract.lastService(facts, now: nov16(10, 0), calendar: cal), facts.shifts.last)
        XCTAssertNil(FinishedContract.lastService(facts, now: makeDate(cal, 2026, 11, 15, 10, 0), calendar: cal), "La veille")
        var i: MotsInput = MotsInput(now: nov16(10, 0), calendar: cal)
        i.lastService = facts.shifts.last
        i.next = AccueilSlot(start: nov16(14, 0), end: nov16(20, 0), activity: .work)
        XCTAssertEqual(AccueilMots.moment(i), .lastService(at: "14:00", isRunning: false))
        i.now = nov16(16, 0)
        i.next = nil
        i.running = SessionFact(start: nov16(14, 0), end: nil)
        i.plannedEnd = nov16(20, 0)
        XCTAssertEqual(AccueilMots.moment(i), .lastService(at: "20:00", isRunning: true))
        let after: Date = nov16(21, 0)
        i = MotsInput(now: after, calendar: cal)
        i.finished = FinishedContract.afterLastService(facts, now: after, calendar: cal)
        i.doneMinutes = 360
        XCTAssertEqual(AccueilMots.moment(i), .contractOver(minutes: 0, isEarly: true))
        XCTAssertTrue(AccueilMots.lines(AccueilMots.moment(i), i).contains("Dernier service fait. Range le badge, bien joué."))
        XCTAssertEqual(i.finished?.isAfterLastService, true)
        XCTAssertTrue(Lexique.lines(facts: facts, now: after, calendar: cal).isEmpty)
        XCTAssertNil(FinishedContract.afterLastService(facts, now: nov16(10, 0), calendar: cal))
        facts.contracts[0].end = makeDate(cal, 2027, 2, 1, 0, 0)
        XCTAssertNil(FinishedContract.lastService(facts, now: nov16(10, 0), calendar: cal), "Planning pas encore rempli")
        facts.contracts[0].end = makeDate(cal, 2026, 11, 18, 0, 0)
        facts.contracts.append(ContractFact(start: makeDate(cal, 2026, 11, 19, 0, 0), weeklyHours: 35))
        XCTAssertNil(FinishedContract.lastService(facts, now: nov16(10, 0), calendar: cal), "Un contrat prend la suite")
    }

    func testAFirstDayIsNotADayLikeAnother() {
        let shop: UUID = UUID()
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: nov16(0, 0), weeklyHours: 14, employerID: shop)]
        facts.shifts = [17, 21].map { ShiftFact(start: makeDate(cal, 2026, 11, $0, 17, 0), end: makeDate(cal, 2026, 11, $0, 20, 0)) }
        func said(_ day: Int, _ hour: Int) -> NewJobDay? { return NewJobDay.of(facts, now: makeDate(cal, 2026, 11, day, hour, 0), calendar: cal) }
        XCTAssertNil(said(15, 10))
        XCTAssertEqual(said(16, 10), .eve(at: "17:00", place: nil))
        XCTAssertEqual(said(17, 10), .today(at: "17:00", minutes: 420, place: nil))
        XCTAssertNil(said(17, 19), "Pas badgé : rien à fêter, rien à deviner")
        facts.sessions = [SessionFact(start: makeDate(cal, 2026, 11, 17, 17, 0), end: makeDate(cal, 2026, 11, 17, 20, 0))]
        XCTAssertEqual(said(17, 21), .done)
        XCTAssertNil(said(18, 10))
        // Le même employeur avant : un renouvellement.
        facts.sessions = []
        facts.contracts.insert(ContractFact(start: makeDate(cal, 2026, 6, 1, 0, 0), end: nov16(0, 0), weeklyHours: 14, employerID: shop), at: 0)
        XCTAssertNil(said(17, 10))
    }

    func testAfterANightTheAppSaysGoodNight() {
        let night: SessionFact = SessionFact(start: nov16(21, 0), end: makeDate(cal, 2026, 11, 17, 5, 0))
        func said(_ hour: Int) -> Bool { return AccueilMots.isAfterNight([night], now: makeDate(cal, 2026, 11, 17, hour, 0), calendar: cal) }
        XCTAssertTrue(said(6))
        XCTAssertFalse(said(11), "Déjà dormi")
        XCTAssertFalse(AccueilMots.isAfterNight([SessionFact(start: nov16(5, 0), end: nov16(9, 0))], now: nov16(9, 30), calendar: cal), "Un matin tôt n'est pas une nuit")
        XCTAssertFalse(AccueilMots.isAfterNight([SessionFact(start: nov16(18, 0), end: makeDate(cal, 2026, 11, 17, 0, 30))], now: makeDate(cal, 2026, 11, 17, 1, 0), calendar: cal))
    }

    private var everyMoment: [MotsMoment] {
        var list: [MotsMoment] = [.firstDay, .rough, .paused, .started, .running(since: "18:00"), .overdue, .errand(since: "18:00"),
                                  .missed(from: "18:00"), .inClass(until: "10:00"), .sick, .away, .leave(daysLeft: 1), .leave(daysLeft: 12), .leaveAhead(days: 1, from: "demain"), .leaveAhead(days: 9, from: "lundi"), .soon(minutes: 45),
                                  .earlyTomorrow(at: "07:00"), .holiday, .holidayTomorrow(at: nil), .holidayTomorrow(at: "08:00"),
                                  .nothing, .usual(at: "09:00", day: nil), .usual(at: "09:00", day: "samedi"), .nightDone, .deepNight(at: "09:45"), .newYearShift(year: 2027, end: "04:00"), .newYearShift(year: 2027, end: nil), .debut(.done), .debut(.eve(at: "17:00", place: "Boulangerie du Lac")), .debut(.today(at: "17:00", minutes: 300, place: "Boulangerie du Lac")),
                                  .debut(.today(at: "17:00", minutes: 40, place: nil)), .comeback(.eve(at: "17:00", wasIll: true)), .comeback(.eve(at: "17:00", wasIll: false)),
                                  .comeback(.today(at: "17:00", minutes: 300, wasIll: true)), .comeback(.today(at: "17:00", minutes: 300, wasIll: false)),
                                  .comeback(.today(at: "17:00", minutes: 40, wasIll: true)), .comeback(.today(at: "17:00", minutes: 40, wasIll: false)),
                                  .comeback(.done(wasIll: true)), .comeback(.done(wasIll: false)), .contractOver(minutes: 85 * 60, isEarly: false), .classesOver(isLastOfWeek: true), .classesOver(isLastOfWeek: false), .lastService(at: "18:00", isRunning: true), .lastService(at: "18:00", isRunning: false), .contractOver(minutes: 60, isEarly: false), .free(days: 12, until: "le 12 septembre"),
                                  .anniversary(years: 2, employer: nil), .fete("Bon réveillon ce soir !", hasShift: true)]
        for minutes in [20, 155] {
            for half in [true, false] { list.append(.remaining(minutes: minutes, end: "21:00", isPastHalf: half)) }
        }
        list += [.split(minutes: 70, at: "18:30"), .split(minutes: 210, at: "18:30")]
        for activity in [ActivityType.work, ActivityType.education] {
            list.append(.later(minutes: 635, at: "18:00", activity: activity))
            list.append(.tomorrow(at: "18:00", activity: activity))
        }
        for gap in [HoursGap.more(605), .less(60), .even, .left(605)] { list.append(.done(minutes: 605, gap: gap)) }
        return list
    }

    /// La relecture de toutes les phrases : courtes, au tutoiement, sans accord qui se tromperait de personne, sans reproche.
    func testEveryPhraseFollowsTheHouseRules() {
        let banned: [String] = ["vous", "votre", "vos", "prêt", "prête", "content", "contente", "fatigué", "fatiguée", "seul", "seule", "motivé",
                                "motivée", "retard", "oublié", "encore raté", "dommage", "enfin", "série"]
        let days: [Date] = [nov16(10, 0), nov16(19, 0), makeDate(cal, 2026, 11, 21, 10, 0)]
        for day in days {
            for moment in everyMoment {
                let list: [String] = AccueilMots.variants(moment, now: day, calendar: cal)
                XCTAssertFalse(list.isEmpty)
                XCTAssertEqual(Set(list).count, list.count, "\(moment) se répète")
                for text in list {
                    XCTAssertLessThanOrEqual(text.count, 66, text)
                    XCTAssertTrue(text.hasSuffix(".") || text.hasSuffix("!") || text.hasSuffix("?"), text)
                    XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
                    XCTAssertFalse(text.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }), text)
                    let words: [String] = text.lowercased().split(whereSeparator: { !$0.isLetter }).map { String($0) }
                    for word in banned { XCTAssertFalse(words.contains(word), "« \(word) » dans : \(text)") }
                }
            }
        }
    }

    func testSurprisesOnlyWhenNothingPresses() {
        XCTAssertEqual(AccueilMots.surprise(.nothing, at: nov16(11, 11), calendar: cal), "11:11. Fais un vœu.")
        XCTAssertNil(AccueilMots.surprise(.soon(minutes: 5), at: nov16(11, 11), calendar: cal))
        XCTAssertNil(AccueilMots.surprise(.nothing, at: nov16(11, 12), calendar: cal))
        XCTAssertEqual(AccueilMots.surprise(.nothing, at: makeDate(cal, 2026, 11, 13, 9, 0), calendar: cal), "Vendredi 13. Moi, je croise les doigts.")
        XCTAssertNotNil(AccueilMots.surprise(.nothing, at: makeDate(cal, 2027, 4, 1, 9, 0), calendar: cal))
    }

    /// Toucher la phrase les montre toutes, puis revient à la première.
    func testTappingGoesThroughEveryPhrase() {
        let input: MotsInput = MotsInput(now: nov16(10, 0), calendar: cal)
        let count: Int = AccueilMots.count(input)
        XCTAssertEqual(Set((0..<count).map { AccueilMots.phrase(input, turn: $0) }).count, count)
        XCTAssertEqual(AccueilMots.phrase(input, turn: count), AccueilMots.phrase(input))
    }

    func testThereAreManyPhrases() {
        let all: Set<String> = Set(everyMoment.flatMap { AccueilMots.variants($0, now: nov16(10, 0), calendar: cal) })
        XCTAssertGreaterThanOrEqual(all.count, 90)
    }
}
