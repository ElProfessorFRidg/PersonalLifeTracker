import XCTest
@testable import PersonalLifeTracker

final class QuotidienModulesTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let taf = PlaceFact(name: "Supérette", type: .taf)
    private let fac = PlaceFact(name: "Fac", type: .cours)

    private func work(_ start: Date, _ end: Date?) -> SessionFact {
        return SessionFact(activity: .work, start: start, end: end, source: .gps, placeID: taf.id, placeName: taf.name)
    }

    func testEndChoicesAreRoundAndNeverTooLate() {
        let choices: [Date] = QuoCountdownRules.endChoices(start: nov16(18, 4), now: nov16(18, 25), calendar: utc)
        XCTAssertEqual(choices.first, nov16(19, 0))
        XCTAssertEqual(Array(choices.prefix(5)), [nov16(19, 0), nov16(19, 30), nov16(20, 0), nov16(20, 30), nov16(21, 0)])
        XCTAssertEqual(choices.count, 10)
        XCTAssertEqual(Set(choices).count, 10)
        XCTAssertTrue(choices.allSatisfy { $0.timeIntervalSince(nov16(18, 4)) <= 36_000 })
        XCTAssertEqual(QuoCountdownRules.endChoices(start: nov16(8, 0), now: nov16(16, 40), calendar: utc), [nov16(17, 0), nov16(17, 30), nov16(18, 0)])
        XCTAssertEqual(QuoCountdownRules.shiftStart(arrival: nov16(18, 4), calendar: utc), nov16(18, 0))
        XCTAssertEqual(QuoCountdownRules.shiftStart(arrival: nov16(17, 55), calendar: utc), nov16(18, 0))
    }

    private func study(_ start: Date, _ end: Date?) -> SessionFact {
        return SessionFact(activity: .education, start: start, end: end, source: .gps, placeID: fac.id, placeName: fac.name)
    }

    /// `day` novembre 2026 en UTC.
    private func nov(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        return makeDate(utc, 2026, 11, day, hour, minute)
    }

    // MARK: Brief du matin

    func testBriefSentenceAndAutomaticHour() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(8, 0), end: nov16(17, 0), activity: .education),
                        ShiftFact(start: nov16(18, 0), end: nov16(22, 0))]
        XCTAssertEqual(QuoBriefRules.sentence(day: nov16(0, 0), facts: facts, calendar: utc), "Cours 08:00 à 17:00, taf 18:00 à 22:00.")
        let leaving = QuoBriefRules.reminders(facts: facts, settings: QuoBriefSettings(), now: nov16(5, 0), calendar: utc,
                                              departure: { $0.start.addingTimeInterval(-32 * 60) })
        XCTAssertEqual(leaving.first?.body.hasPrefix("Cours 08:00 à 17:00, taf 18:00 à 22:00. Départ à 07:28."), true)
        let list = QuoBriefRules.reminders(facts: facts, settings: QuoBriefSettings(), now: nov16(5, 0), calendar: utc)
        XCTAssertEqual(list.map { $0.date }, [nov16(7, 0)])
        // Une heure après, le brief du jour est passé et rien n'est prévu ensuite.
        XCTAssertEqual(QuoBriefRules.reminders(facts: facts, settings: QuoBriefSettings(), now: nov16(7, 0), calendar: utc), [])
    }

    func testBriefTellsWhatIsSpecialToday() {
        let homework: [Homework] = [Homework(subject: "Maths", text: "ex 12", due: nov16(0, 0)),
                                    Homework(subject: "Anglais", text: "", due: nov16(0, 0), doneAt: nov16(0, 0)),
                                    Homework(subject: "Histoire", text: "", due: nov(17, 0, 0))]
        let big: [BigDay] = [BigDay(name: "Concert", date: nov16(0, 0))]
        XCTAssertEqual(QuoBriefRules.special(day: nov16(0, 0), homework: homework, bigDays: big, calendar: utc), "Jour J : Concert. À rendre : Maths, ex 12.")
        XCTAssertNil(QuoBriefRules.special(day: nov(18, 0, 0), homework: homework, bigDays: big, calendar: utc))
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(22, 0))]
        let list = QuoBriefRules.reminders(facts: facts, settings: QuoBriefSettings(), now: nov16(5, 0), calendar: utc,
                                           extra: { QuoBriefRules.special(day: $0, homework: homework, bigDays: big, calendar: self.utc) })
        XCTAssertEqual(list.first?.body, "Taf 18:00 à 22:00. Jour J : Concert. À rendre : Maths, ex 12.")
    }

    func testBriefNeverBeforeTheEarliestHour() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(6, 30), end: nov16(12, 0))]
        XCTAssertEqual(QuoBriefRules.fireDate(day: nov16(0, 0), facts: facts, settings: QuoBriefSettings(), calendar: utc), nov16(6, 0))
    }

    func testAnEveningShiftIsAnnouncedInTheMorning() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0))]
        XCTAssertEqual(QuoBriefRules.fireDate(day: nov16(0, 0), facts: facts, settings: QuoBriefSettings(), calendar: utc), nov16(10, 0))
    }

    func testFixedBriefAfterTheShiftStartIsNotSent() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(6, 30), end: nov16(12, 0))]
        var settings = QuoBriefSettings()
        settings.isAutomatic = false
        settings.fixedMinutes = 7 * 60
        XCTAssertEqual(QuoBriefRules.reminders(facts: facts, settings: settings, now: nov16(5, 0), calendar: utc), [])
    }

    func testFixedHourFollowsTheClockOnDaylightSavingDay() {
        // Le 25 octobre 2026 à Paris, l'heure recule de 03:00 à 02:00 : 07:00 reste 07:00 (06:00 UTC).
        let day = makeDate(TestCalendar.paris, 2026, 10, 25, 0, 0)
        XCTAssertEqual(QuoText.date(on: day, minutes: 7 * 60, calendar: TestCalendar.paris), makeDate(utc, 2026, 10, 25, 6, 0))
    }

    // MARK: Assistant de journée

    func testDepartureLaterThanPlannedIsReportedAtTheThreshold() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0))]
        facts.sessions = [work(nov16(17, 56), nov16(21, 29))]
        XCTAssertEqual(QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(23, 0), calendar: utc), [])
        facts.sessions = [work(nov16(17, 56), nov16(21, 45))]
        let odd = QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(23, 0), calendar: utc)
        XCTAssertEqual(odd.map { $0.title }, ["Départ 45 min après la fin prévue"])
        XCTAssertEqual(odd.first?.reason, "Prévu 21:00, réel 21:45.")
    }

    func testPlannedShiftWithoutSessionWaitsOneHourAndRespectsLeave() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(8, 0), end: nov16(12, 0))]
        XCTAssertEqual(QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(12, 59), calendar: utc), [])
        XCTAssertEqual(QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(13, 0), calendar: utc).map { $0.title },
                       ["Taf prévu, rien de noté"])
        // Les heures du créneau suivent : « Fait » les note telles quelles.
        let missed = QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(13, 0), calendar: utc).first?.missed
        XCTAssertEqual(missed?.shiftID, facts.shifts.first?.id)
        XCTAssertEqual(missed?.hours.end, facts.shifts.map { $0.end }.max())
        facts.leaves = [LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0))]
        XCTAssertEqual(QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(13, 0), calendar: utc), [])
    }

    func testDayListPutsWhatWasPlannedAndWhatHappenedTogether() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(9, 0), end: nov16(12, 0)), ShiftFact(start: nov16(14, 0), end: nov16(16, 0), activity: .education),
                        ShiftFact(start: nov16(18, 0), end: nov16(22, 0))]
        facts.sessions = [SessionFact(start: nov16(9, 20), end: nov16(12, 0))]
        let rows: [QuoDayRow] = QuoDayStory.agenda(day: nov16(0, 0), facts: facts, now: nov16(17, 0), calendar: utc)
        XCTAssertEqual(rows.map { $0.hours }, ["09:20 à 12:00", "14:00 à 16:00", "18:00 à 22:00"])
        XCTAssertEqual(rows.map { $0.status }, ["Prévu 09:00 à 12:00", "Pas noté", "À venir"])
        XCTAssertEqual(rows.map { $0.sessionID != nil }, [true, false, false])
    }

    func testHabitNeedsEightComparableSessions() {
        var facts = AppFacts()
        // Du 9 au 15 : sept sessions de 4 h, puis 6 h 10 le 16.
        facts.sessions = (9...15).map { work(nov($0, 8, 0), nov($0, 12, 0)) } + [work(nov16(8, 0), nov16(14, 10))]
        XCTAssertEqual(QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(20, 0), calendar: utc), [])
        facts.sessions.insert(work(nov(8, 8, 0), nov(8, 12, 0)), at: 0)
        let odd = QuoDayStory.unusual(day: nov16(0, 0), facts: facts, thresholdMinutes: 30, now: nov16(20, 0), calendar: utc)
        XCTAssertEqual(odd.first?.title, "Taf plus long que d'habitude")
        XCTAssertEqual(odd.first?.reason, "D'habitude 4 h ici, cette fois 6 h 10 (8 sessions comparées).")
    }

    func testStoryReadsLikeASentence() {
        var facts = AppFacts()
        facts.sessions = [study(nov16(8, 5), nov16(12, 2)), work(nov16(17, 56), nil)]
        XCTAssertEqual(QuoDayStory.story(day: nov16(0, 0), facts: facts, calendar: utc), "Cours de 08:05 à 12:02, taf depuis 17:56.")
    }

    // MARK: Compte à rebours

    func testCountdownRemindersKeepOnlyFutureEnabledThresholds() {
        let list = QuoCountdownRules.reminders(end: nov16(21, 0), enabled: [60, 15], now: nov16(18, 0))
        XCTAssertEqual(list.map { $0.date }, [nov16(20, 0), nov16(20, 45)])
        XCTAssertEqual(QuoCountdownRules.reminders(end: nov16(21, 0), enabled: [60, 30, 15], now: nov16(20, 30)).map { $0.date }, [nov16(20, 45)])
    }

    func testExpectedEndFromHabitNeedsFourSameWeekdays() {
        // Lundis 26 octobre, 2 et 9 novembre : trois seulement, on ne devine rien.
        let running = work(nov16(18, 0), nil)
        var facts = AppFacts()
        facts.sessions = [work(makeDate(utc, 2026, 10, 26, 18, 0), makeDate(utc, 2026, 10, 26, 22, 0)),
                          work(nov(2, 18, 0), nov(2, 22, 0)), work(nov(9, 18, 0), nov(9, 22, 0)), running]
        XCTAssertNil(QuoCountdownRules.expectedEnd(for: running, facts: facts, calendar: utc))
        facts.sessions.insert(work(makeDate(utc, 2026, 10, 19, 18, 0), makeDate(utc, 2026, 10, 19, 22, 0)), at: 0)
        XCTAssertEqual(QuoCountdownRules.expectedEnd(for: running, facts: facts, calendar: utc), QuoExpectedEnd(date: nov16(22, 0), isPlanned: false))
    }

    // MARK: Check avant de partir

    func testChecksAreForgottenTheNextDay() {
        var list = QuoChecklist()
        list.workItems = ["Badge", "Tenue"]
        list.toggle("Badge", day: "2026-11-16")
        XCTAssertFalse(list.isComplete(.work, day: "2026-11-16"))
        list.checkAll(.work, day: "2026-11-16")
        XCTAssertTrue(list.isComplete(.work, day: "2026-11-16"))
        XCTAssertFalse(list.isChecked("Badge", day: "2026-11-17"))
        list.toggle("Tenue", day: "2026-11-17")
        XCTAssertEqual(list.checked, ["Tenue"])
    }

    func testChecklistRemindsOncePerDayAndSkipsEmptyLists() {
        var list = QuoChecklist()
        list.workItems = ["Badge"]
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(9, 0), end: nov16(12, 0)), ShiftFact(start: nov16(14, 0), end: nov16(18, 0)),
                        ShiftFact(start: nov17(8, 0), end: nov17(12, 0), activity: .education)]
        XCTAssertEqual(QuoChecklistRules.reminders(list: list, facts: facts, now: nov16(6, 0), calendar: utc).map { $0.date }, [nov16(8, 0)])
    }

    /// Taf juste après les cours : le sac se prépare le matin. Trois heures après, tu repasses chez toi.
    func testTheWorkBagIsPackedBeforeSchool() {
        var list = QuoChecklist()
        list.workItems = ["Badge"]
        var facts = AppFacts()
        let school: ShiftFact = ShiftFact(start: nov16(8, 0), end: nov16(17, 0), activity: .education)
        facts.shifts = [school, ShiftFact(start: nov16(17, 30), end: nov16(21, 0))]
        let morning: [ModuleReminder] = QuoChecklistRules.reminders(list: list, facts: facts, now: nov16(5, 0), calendar: utc)
        XCTAssertEqual(morning.map { $0.date }, [nov16(7, 0)])
        XCTAssertEqual(morning.first?.body, "Pour le taf de 17:30 : Badge.")
        XCTAssertEqual(QuoChecklistRules.due(list: list, facts: facts, now: nov16(7, 10), calendar: utc)?.start, nov16(17, 30))
        XCTAssertNil(QuoChecklistRules.due(list: list, facts: facts, now: nov16(6, 30), calendar: utc))
        list.studyItems = ["Stylos"]
        XCTAssertEqual(QuoChecklistRules.reminders(list: list, facts: facts, now: nov16(5, 0), calendar: utc).map { $0.body }, ["Stylos. Pour le taf : Badge."])
        list.studyItems = []
        facts.shifts = [school, ShiftFact(start: nov16(20, 0), end: nov16(23, 0))]
        XCTAssertEqual(QuoChecklistRules.reminders(list: list, facts: facts, now: nov16(5, 0), calendar: utc).map { $0.date }, [nov16(19, 0)])
    }

    /// Le même nom ne se répète pas, et deux jobs portent chacun le leur.
    func testDayLineIsShortAndNamesTheJob() {
        var facts = AppFacts()
        let bakery = PlaceFact(name: "Boulangerie", type: .taf)
        facts.places = [taf, bakery]
        facts.shifts = [ShiftFact(start: nov16(11, 30), end: nov16(15, 0), placeID: taf.id), ShiftFact(start: nov16(18, 30), end: nov16(23, 0), placeID: taf.id)]
        XCTAssertEqual(QuoBriefRules.sentence(day: nov16(0, 0), facts: facts, calendar: utc), "Taf 11:30 à 15:00 et 18:30 à 23:00.")
        XCTAssertNil(DayLine.job(facts.shifts[0], facts: facts))
        facts.shifts.append(ShiftFact(start: nov17(6, 0), end: nov17(10, 0), placeID: bakery.id))
        XCTAssertEqual(QuoBriefRules.sentence(day: nov17(0, 0), facts: facts, calendar: utc), "Boulangerie 06:00 à 10:00.")
        XCTAssertEqual(MissedShiftRules.body(facts.shifts[2], job: DayLine.job(facts.shifts[2], facts: facts), calendar: utc),
                       "Boulangerie, prévu à 06:00, je ne te vois pas. Tu y es ?")
    }

    // MARK: Badgeuse

    /// Jour de repos : la badgeuse s'ouvre sur ton dernier jour de taf pas encore pointé.
    func testBadgeOpensOnTheLastWorkedDay() {
        var facts = AppFacts()
        facts.sessions = [work(nov(13, 9, 0), nov(13, 13, 0)), work(nov(14, 9, 0), nov(14, 13, 0))]
        let now: Date = nov(16, 12, 0)
        XCTAssertEqual(QuoBadgeRules.startDay(facts: facts, entries: [], now: now, calendar: utc), nov(14, 0, 0))
        let entry: QuoEmployerHours = QuoEmployerHours(day: nov(14, 0, 0), minutes: 240)
        XCTAssertEqual(QuoBadgeRules.startDay(facts: facts, entries: [entry], now: now, calendar: utc), nov(13, 0, 0))
        XCTAssertEqual(QuoBadgeRules.startDay(facts: AppFacts(), entries: [], now: now, calendar: utc), nov(16, 0, 0))
    }

    func testBadgeComparisonAndRecurringGap() {
        XCTAssertEqual(QuoBadgeRules.comparison(app: 390, employer: 375), "Selon l'app 6 h 30, selon ton employeur 6 h 15, écart 15 min.")
        XCTAssertNil(QuoBadgeRules.recurringGap([15, 10, 0]))
        XCTAssertEqual(QuoBadgeRules.recurringGap([15, 10, 20, 0]), 15)
        XCTAssertEqual(QuoBadgeRules.recurringGap([-15, -10, -20, 6]), -15)
    }

    func testBadgeReminderNeverBeforeDetectionIsPossible() {
        XCTAssertEqual(QuoBadgeRules.arrivalReminderDate(start: nov16(18, 0), delayMinutes: 0), nov16(18, 6))
        XCTAssertEqual(QuoBadgeRules.arrivalReminderDate(start: nov16(18, 0), delayMinutes: 10), nov16(18, 10))
    }

    // MARK: Trajets

    func testTripsComeFromConsecutiveSessionsInDifferentPlaces() {
        var facts = AppFacts()
        facts.sessions = [study(nov16(8, 0), nov16(17, 0)), work(nov16(17, 25), nov16(20, 0)), work(nov16(20, 10), nov16(22, 0)),
                          study(nov17(8, 0), nov17(12, 0)), work(nov17(13, 31), nov17(18, 0))]
        // 25 min gardées ; même lieu, nuit et 91 min écartés.
        XCTAssertEqual(QuoTravelRules.trips(facts: facts).map { $0.minutes }, [25])
        facts.sessions[4].start = nov17(13, 30)
        XCTAssertEqual(QuoTravelRules.routes(facts: facts).map { $0.minutes }, [[25, 90]])
    }

    func testMarginFollowsTheSpecExample() {
        // Section 104 : 6 min de plus que prévu, marge par défaut 10, donc 16. Il faut 8 trajets.
        let eight = QuoRoute(fromID: fac.id, toID: taf.id, minutes: [26, 26, 26, 26, 26, 26, 26, 26])
        XCTAssertEqual(QuoTravelRules.suggestedMargin(route: eight, estimateMinutes: 20), 16)
        let seven = QuoRoute(fromID: fac.id, toID: taf.id, minutes: [26, 26, 26, 26, 26, 26, 26])
        XCTAssertNil(QuoTravelRules.suggestedMargin(route: seven, estimateMinutes: 20))
    }

    func testGoingHomeMessageAcrossMidnight() {
        XCTAssertEqual(QuoTravelRules.homeMessage(minutes: 15, now: nov16(23, 50), calendar: utc), "J'ai fini, j'arrive vers 00:05 (environ 15 min).")
    }

    /// « J'arrive dans » part du trajet que tu fais d'habitude vers ce lieu.
    func testDelayStartsFromTheUsualTrip() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0), placeID: taf.id)]
        XCTAssertNil(QuoDelayRules.usualMinutes(facts: facts, now: nov16(17, 50)))
        facts.sessions = [study(nov(12, 8, 0), nov(12, 12, 0)), work(nov(12, 12, 22), nov(12, 18, 0)),
                          study(nov(13, 8, 0), nov(13, 12, 0)), work(nov(13, 12, 22), nov(13, 18, 0))]
        XCTAssertEqual(QuoDelayRules.usualMinutes(facts: facts, now: nov16(17, 50)), 25)
        XCTAssertEqual(QuoDelayRules.likelyLate(facts: facts, now: nov16(17, 50)), 15)
        XCTAssertNil(QuoDelayRules.likelyLate(facts: facts, now: nov16(17, 30)), "à l'heure")
        XCTAssertEqual(QuoDelayRules.proposed(facts: facts, now: nov16(17, 50)), 15)
        facts.sessions = []
        XCTAssertEqual(QuoDelayRules.proposed(facts: facts, now: nov16(17, 50)), 10)
        XCTAssertEqual(QuoDelayRules.proposed(facts: facts, now: nov16(18, 5)), 15, "cinq minutes déjà passées")
    }

    /// Déjà sur place : l'heure d'arrivée est connue, plus rien à prévoir.
    func testDelayKnowsYouAreAlreadyThere() {
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0), placeID: taf.id)]
        XCTAssertNil(QuoDelayRules.arrived(facts: facts, now: nov16(18, 30)))
        facts.sessions = [SessionFact(activity: .work, start: nov16(18, 12), end: nil, placeID: taf.id)]
        XCTAssertEqual(QuoDelayRules.arrived(facts: facts, now: nov16(18, 30)), nov16(18, 12))
        facts.sessions = [SessionFact(activity: .education, start: nov16(16, 30), end: nil)]
        XCTAssertNil(QuoDelayRules.arrived(facts: facts, now: nov16(17, 30)), "En cours, pas encore au taf")
    }

    func testDelayChoicesAndHowLate() {
        XCTAssertEqual(QuoDelayRules.choices(usual: nil), [5, 10, 15, 20, 30, 45, 60])
        XCTAssertEqual(QuoDelayRules.choices(usual: 25), [5, 10, 15, 20, 25, 30, 45, 60])
        XCTAssertEqual(QuoDelayRules.choices(usual: 30), [5, 10, 15, 20, 30, 45, 60])
        XCTAssertEqual(QuoDelayRules.lateText(arrival: nov16(18, 25), shiftStart: nov16(18, 0)), "25 min de retard")
        XCTAssertEqual(QuoDelayRules.lateText(arrival: nov16(18, 0), shiftStart: nov16(18, 0)), "À l'heure")
        XCTAssertNil(QuoDelayRules.lateText(arrival: nov16(18, 0), shiftStart: nil))
    }

    func testDelayMessage() {
        var known: WorkMessageFacts = WorkMessageFacts(shift: ShiftFact(start: nov16(8, 0), end: nov16(12, 0)), month: nov16(0, 0))
        known.cause = "Trafic"
        func late(_ now: Date) -> String {
            return WorkMessage.text(.late, facts: known, formal: true, delay: 20, day: now, now: now, calendar: utc)
        }
        XCTAssertEqual(late(nov16(7, 50)), "Bonjour,\nJe vais avoir environ 20 min de retard à cause du trafic et j'arriverai vers 08:20. Veuillez m'excuser.")
        // Déjà cinq minutes après le début : vingt minutes de retard, c'est toujours 8 h 20.
        XCTAssertTrue(late(nov16(8, 5)).contains("08:20"))
        XCTAssertTrue(late(nov16(8, 30)).contains("08:50"))
    }

    // MARK: Vacances

    func testPauseIncludesTheLastDay() {
        let pause = QuoVacationRules.pause(firstDay: nov16(15, 0), lastDay: nov(20, 9, 0), calendar: utc)
        XCTAssertEqual(pause, VacationPause(start: nov16(0, 0), end: nov(21, 0, 0)))
        XCTAssertTrue(pause.contains(nov(20, 23, 59)))
        XCTAssertFalse(pause.contains(nov(21, 0, 0)))
        XCTAssertFalse(pause.contains(nov(15, 23, 59)))
        let open = QuoVacationRules.pause(firstDay: nov16(15, 0), lastDay: nil, calendar: utc)
        XCTAssertTrue(open.contains(makeDate(utc, 2027, 5, 1, 0, 0)))
    }

    func testPauseDatesComeFromTheLeaveThenTheSchoolBreak() {
        let leave: LeaveFact = LeaveFact(startDay: nov(20, 0, 0), endDay: nov(25, 0, 0))
        let sick: LeaveFact = LeaveFact(startDay: nov16(0, 0), endDay: nov17(0, 0), kind: "sick")
        let school: DateInterval = DateInterval(start: nov(10, 0, 0), end: nov(29, 0, 0))
        let planned = QuoVacationRules.suggestion(leaves: [sick, leave], breaks: [school], now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(planned.first, nov(20, 0, 0))
        XCTAssertEqual(planned.last, nov(25, 0, 0))
        let current = QuoVacationRules.suggestion(leaves: [sick], breaks: [school], now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(current.first, nov16(0, 0))
        XCTAssertEqual(current.last, nov(29, 0, 0))
        XCTAssertEqual(QuoVacationRules.suggestion(leaves: [], breaks: [], now: nov16(8, 0), calendar: utc).last, nov(23, 0, 0))
    }

    func testPrepChecksWhatTheAppAlreadyKnows() {
        let now: Date = nov(16, 8, 0)
        let leave: LeaveFact = LeaveFact(startDay: nov(20, 0, 0), endDay: nov(25, 0, 0))
        let past: LeaveFact = LeaveFact(startDay: nov(2, 0, 0), endDay: nov(3, 0, 0))
        XCTAssertEqual(QuoPrepRules.nextLeave([past, leave], now: now, calendar: utc)?.startDay, nov(20, 0, 0))
        let block: DateInterval = DateInterval(start: nov(19, 0, 0), end: nov(26, 0, 0))
        let pause: VacationPause = VacationPause(start: nov(20, 0, 0), end: nov(26, 0, 0))
        XCTAssertEqual(QuoPrepRules.alreadyDone(leave: leave, pause: pause, blockedDays: [block], now: now), ["leave", "blocked", "vacation"])
        XCTAssertEqual(QuoPrepRules.alreadyDone(leave: nil, pause: nil, blockedDays: [block], now: now), [])
    }

    /// Le congé noté donne la date, sauf si elle a été retirée. Une vieille liste repart de zéro.
    func testPrepTakesItsDateFromTheKnownLeave() {
        let now: Date = nov(16, 8, 0)
        let leave: LeaveFact = LeaveFact(startDay: nov(20, 0, 0), endDay: nov(25, 0, 0))
        XCTAssertEqual(QuoPrepRules.opened(QuoPrepData(), leave: leave, now: now, calendar: utc).departure, nov(20, 0, 0))
        let removed: QuoPrepData = QuoPrepData(done: ["export"], declined: nov(20, 0, 0))
        XCTAssertEqual(QuoPrepRules.opened(removed, leave: leave, now: now, calendar: utc), removed)
        let old: QuoPrepData = QuoPrepData(departure: nov(2, 0, 0), done: ["export"])
        XCTAssertEqual(QuoPrepRules.opened(old, leave: nil, now: now, calendar: utc), QuoPrepData())
        let recent: QuoPrepData = QuoPrepData(departure: nov(12, 0, 0), done: ["export"])
        XCTAssertEqual(QuoPrepRules.opened(recent, leave: leave, now: now, calendar: utc), recent)
        XCTAssertEqual(QuoPrepRules.countdown(nov(20, 0, 0), now: now, calendar: utc), "Départ dans 4 jours")
        XCTAssertEqual(QuoPrepRules.countdown(nov(17, 0, 0), now: now, calendar: utc), "Départ demain")
        XCTAssertNil(QuoPrepRules.countdown(nov(12, 0, 0), now: now, calendar: utc))
    }

    func testPrepStepsFollowActiveModulesAndRemindThreeDaysBefore() {
        XCTAssertEqual(QuoPrepRules.steps(active: []).map { $0.id }, ["employer", "planning"])
        var data = QuoPrepData(departure: nov(20, 0, 0), done: [])
        XCTAssertEqual(QuoPrepRules.reminder(data, active: [], now: nov16(8, 0), calendar: utc).map { $0.date }, [nov17(18, 0)])
        XCTAssertEqual(QuoPrepRules.reminder(data, active: [], now: nov16(8, 0), calendar: utc).first?.body, "Prévenir ton employeur, vérifier les semaines autour.")
        data.done = ["employer", "planning"]
        XCTAssertEqual(QuoPrepRules.reminder(data, active: [], now: nov16(8, 0), calendar: utc), [])
    }

    // MARK: Messages d'Accueil

    func testPrepNudgeOnlyInTheLastWeek() {
        let data = QuoPrepData(departure: nov(24, 0, 0), done: [])
        XCTAssertNil(QuotidienModules.prepNudge(data: data, active: [], now: nov16(12, 0), calendar: utc))
        XCTAssertEqual(QuotidienModules.prepNudge(data: data, active: [], now: nov17(12, 0), calendar: utc)?.title, "Tu pars dans 7 jours")
    }

    func testChecklistNudgeOnlyJustBeforeTheShift() {
        var list = QuoChecklist()
        list.workItems = ["Badge"]
        var facts = AppFacts()
        facts.shifts = [ShiftFact(start: nov16(9, 0), end: nov16(12, 0))]
        XCTAssertNil(QuotidienModules.checklistNudge(list: list, facts: facts, now: nov16(7, 59), calendar: utc))
        XCTAssertEqual(QuotidienModules.checklistNudge(list: list, facts: facts, now: nov16(8, 0), calendar: utc)?.message, "Badge")
        list.checkAll(.work, day: QuoText.dayKey(nov16(9, 0), calendar: utc))
        XCTAssertNil(QuotidienModules.checklistNudge(list: list, facts: facts, now: nov16(8, 0), calendar: utc))
    }

    func testABagItemFindsItsPicture() {
        XCTAssertEqual(QuoChecklistRules.symbol(for: "Clés de la caisse"), "key.fill")
        XCTAssertEqual(QuoChecklistRules.symbol(for: "PC"), "laptopcomputer")
        XCTAssertEqual(QuoChecklistRules.symbol(for: "Mes chaussures"), "shoe.fill")
        XCTAssertNil(QuoChecklistRules.symbol(for: "Doudou"))
        for activity in [ActivityType.work, .education] {
            for item in QuoChecklistRules.examples(for: activity) { XCTAssertNotNil(QuoChecklistRules.symbol(for: item), item) }
        }
    }

    func testAMinuteIsSixSmoothBreaths() {
        XCTAssertEqual(Breath.length, 60)
        XCTAssertEqual(Breath.moment(0), Breath.Moment(fill: 0, isIn: true, left: 6))
        XCTAssertEqual(Breath.moment(5)?.fill ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(Breath.moment(5)?.isIn, false)
        XCTAssertEqual(Breath.moment(59.9)?.left, 1)
        XCTAssertNil(Breath.moment(60))
        // Jamais de saut : deux images à 1/30 s d'écart restent proches.
        for step in 0..<1799 {
            let now: Double = Breath.moment(Double(step) / 30)?.fill ?? 0
            let next: Double = Breath.moment(Double(step + 1) / 30)?.fill ?? 0
            XCTAssertLessThan(abs(next - now), 0.03)
        }
    }
}
