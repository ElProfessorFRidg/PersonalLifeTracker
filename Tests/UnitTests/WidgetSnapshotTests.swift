import XCTest
@testable import PersonalLifeTracker

/// Lundi 16 novembre 2026, 19:10 UTC. Cours 8:05 à 12:02 (4 h en heures pleines), taf depuis 17:56, prévu 18:00 à 21:00.
final class WidgetSnapshotTests: XCTestCase {
    func testTheJarShowsAShareAndNeverAnAmount() throws {
        XCTAssertNil(WidgetSnapshotBuilder.jar([], symbol: "€"))
        let done: ArgentGoal = ArgentGoal(name: "Vélo", targetCents: 100, savedCents: 100)
        let running: ArgentGoal = ArgentGoal(name: "Permis", targetCents: 120_000, savedCents: 119_999)
        XCTAssertEqual(WidgetSnapshotBuilder.jar([done, running], symbol: "€")?.name, "Permis")
        XCTAssertEqual(WidgetSnapshotBuilder.jar([done, running], symbol: "€")?.percent, 99)
        XCTAssertEqual(WidgetSnapshotBuilder.jar([done], symbol: "€")?.percent, 100)
        let written: Data = try JSONEncoder().encode(WidgetSnapshotBuilder.jar([running], symbol: "€"))
        XCTAssertFalse(String(decoding: written, as: UTF8.self).contains("120000"))
    }

    /// Écrit le lundi 16 : taf aujourd'hui, cours demain, épreuve le jeudi 19 et le samedi 21.
    func testTheExamPathGetsShorterEveryNight() throws {
        func at(_ day: Int) -> Date { return makeDate(cal, 2026, 11, day, 9, 0) }
        let period: ExamPeriod = ExamPeriod(title: "Bac blanc", startDay: at(19), endDay: at(21),
                                            exams: [19, 21].map { ExamEntry(title: "Maths", start: at($0)) })
        XCTAssertNil(WidgetSnapshotBuilder.exam(nil, facts: facts(), school: EcoleSnapshot(), now: nov16(9, 0), calendar: cal))
        let exam: WidgetSnapshot.Exam = try XCTUnwrap(WidgetSnapshotBuilder.exam(period, facts: facts(), school: EcoleSnapshot(), now: nov16(9, 0), calendar: cal))
        XCTAssertEqual(exam.path, "wffefe")
        XCTAssertEqual(WidgetSnapshot.Exam.left(exam.days(at: at(16), calendar: cal)), 3)
        XCTAssertEqual(WidgetSnapshot.Exam.left(exam.days(at: at(19), calendar: cal)), 0)
        XCTAssertEqual(WidgetSnapshot.Exam.left(exam.days(at: at(20), calendar: cal)), 1)
        XCTAssertTrue(exam.days(at: at(22), calendar: cal).isEmpty)
        // Le jour de l'écriture ne compte pas deux fois si l'horloge recule.
        XCTAssertEqual(exam.days(at: at(14), calendar: cal).count, 6)
    }

    func testPlanKeepsTwoWeeksWithClassesAndWithoutLeave() {
        var f: AppFacts = facts(running: false)
        f.shifts.append(ShiftFact(start: nov17(18, 0), end: nov17(21, 0), activity: .work))
        f.leaves = [LeaveFact(startDay: nov17(0, 0), endDay: nov17(0, 0))]
        let course: ClassSlot = ClassSlot(subject: "Maths", start: nov17(14, 0), end: nov17(16, 0), placeUID: nil)
        let double: ClassSlot = ClassSlot(subject: "Français", start: nov17(9, 0), end: nov17(10, 0), placeUID: nil)
        let plan: [WidgetSnapshot.Slot] = WidgetSnapshotBuilder.plan(f, classes: [course, double], now: nov16(9, 0), calendar: cal)
        XCTAssertEqual(plan.map { $0.start }, [nov16(18, 0), nov17(8, 0), nov17(14, 0)], "ni le congé, ni le cours déjà au planning")
        XCTAssertTrue(WidgetSnapshotBuilder.plan(f, classes: [], now: nov17(9, 0).addingTimeInterval(86_400), calendar: cal).isEmpty)
    }

    func testPlanColumnsStartTodayAndCutNightsAtMidnight() {
        let night: WidgetSnapshot.Slot = WidgetSnapshot.Slot(start: nov16(22, 0), end: nov17(6, 0), activityRaw: ActivityType.work.rawValue)
        let plan: WidgetPlan = WidgetPlan.make([night], now: nov16(9, 0), calendar: cal)
        XCTAssertEqual(plan.days.count, 7)
        XCTAssertEqual(plan.days[0].number, 16)
        XCTAssertEqual(plan.days[0].blocks, [WidgetPlan.Block(from: 22, to: 24, activity: .work)])
        XCTAssertEqual(plan.days[1].blocks, [WidgetPlan.Block(from: 0, to: 6, activity: .work)])
        XCTAssertEqual(plan.workMinutes, 480)
        XCTAssertEqual([plan.from, plan.to], [0, 24])
        let short: WidgetPlan = WidgetPlan.make([WidgetSnapshot.Slot(start: nov16(20, 0), end: nov16(23, 30), activityRaw: ActivityType.work.rawValue)], now: nov16(9, 0), calendar: cal)
        XCTAssertEqual([short.from, short.to], [16, 24], "au moins huit heures de haut")
        XCTAssertEqual([WidgetPlan.make([], now: nov16(9, 0), calendar: cal).from], [8])
        XCTAssertEqual(WidgetTexts.day(nov17(8, 0), now: nov16(9, 0), calendar: cal), "Demain")
    }

    private let cal: Calendar = TestCalendar.utc
    private let sessionID: UUID = UUID()

    private func facts(running: Bool = true) -> AppFacts {
        var f: AppFacts = AppFacts()
        f.sessions = [SessionFact(activity: .education, start: nov16(8, 5), end: nov16(12, 2))]
        if running {
            f.sessions.append(SessionFact(id: sessionID, activity: .work, start: nov16(17, 56), end: nil, placeName: "Supérette du Canal"))
        }
        f.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0), activity: .work),
                    ShiftFact(start: nov17(8, 0), end: nov17(12, 0), activity: .education)]
        return f
    }

    private func snapshot(running: Bool = true, showPlace: Bool = true, moduleEnabled: Bool = true) -> WidgetSnapshot {
        return WidgetSnapshotBuilder.build(facts: facts(running: running), moduleEnabled: moduleEnabled, showPlace: showPlace,
                                           now: nov16(19, 10), calendar: cal)
    }

    // MARK: Instantané

    func testBuildKeepsRunningSessionPlannedEndAndNextSlot() throws {
        let s: WidgetSnapshot = snapshot()
        let r: WidgetSnapshot.Running = try XCTUnwrap(s.running)
        XCTAssertEqual(r.id, sessionID)
        XCTAssertEqual(r.activity, .work)
        XCTAssertEqual(r.start, nov16(17, 56))
        XCTAssertEqual(r.plannedEnd, nov16(21, 0))
        XCTAssertEqual(r.placeName, "Supérette du Canal")
        XCTAssertEqual(s.days.count, 7)
        XCTAssertEqual(s.upcoming.map { $0.start }, [nov17(8, 0)], "le créneau déjà commencé n'est pas à venir")
        XCTAssertNil(snapshot(showPlace: false).running?.placeName)
    }

    func testMinutesAddTheRunningSessionAtDisplayTime() {
        let s: WidgetSnapshot = snapshot()
        XCTAssertEqual(s.todayMinutes(.work, now: nov16(19, 10), calendar: cal), 74)
        XCTAssertEqual(s.todayMinutes(.work, now: nov16(20, 10), calendar: cal), 134)
        XCTAssertEqual(s.todayMinutes(.education, now: nov16(19, 10), calendar: cal), 240)
        XCTAssertEqual(s.weekMinutes(.work, now: nov16(19, 10)), 74)
        XCTAssertEqual(s.weekMinutes(.education, now: nov16(19, 10)), 240)
    }

    func testAfterMidnightOnlyTodaysPartCountsForTheDay() {
        let s: WidgetSnapshot = snapshot()
        XCTAssertEqual(s.todayMinutes(.work, now: nov17(1, 0), calendar: cal), 60)
        XCTAssertEqual(s.weekMinutes(.work, now: nov17(1, 0)), 424, "17:56 à 1:00 font 7 h 04")
        XCTAssertEqual(s.todayMinutes(.education, now: nov17(1, 0), calendar: cal), 0)
    }

    func testAnOldSnapshotDoesNotCarryLastWeekHours() {
        let s: WidgetSnapshot = snapshot(running: false)
        let nextMonday: Date = makeDate(cal, 2026, 11, 23, 0, 0)
        XCTAssertEqual(s.weekMinutes(.education, now: nextMonday.addingTimeInterval(-60)), 240)
        XCTAssertEqual(s.weekMinutes(.education, now: nextMonday), 0)
    }

    func testPlannedEndIsNeverInvented() {
        let work: SessionFact = SessionFact(activity: .work, start: nov16(17, 56), end: nil)
        XCTAssertNil(WidgetSnapshotBuilder.plannedEnd(for: work, shifts: []))
        let study: ShiftFact = ShiftFact(start: nov16(18, 0), end: nov16(21, 0), activity: .education)
        XCTAssertNil(WidgetSnapshotBuilder.plannedEnd(for: work, shifts: [study]), "autre activité")
        let late: ShiftFact = ShiftFact(start: nov16(19, 27), end: nov16(22, 0), activity: .work)
        XCTAssertNil(WidgetSnapshotBuilder.plannedEnd(for: work, shifts: [late]), "91 min avant le début")
        let near: ShiftFact = ShiftFact(start: nov16(19, 26), end: nov16(22, 0), activity: .work)
        XCTAssertEqual(WidgetSnapshotBuilder.plannedEnd(for: work, shifts: [near]), nov16(22, 0), "90 min avant le début")
        let morning: ShiftFact = ShiftFact(start: nov16(9, 0), end: nov16(17, 56), activity: .work)
        XCTAssertNil(WidgetSnapshotBuilder.plannedEnd(for: work, shifts: [morning]), "créneau déjà fini")
    }

    // MARK: Fichier partagé

    func testContentFallsBackWhenDataIsMissingBrokenOrFromAnotherVersion() throws {
        XCTAssertEqual(WidgetContent.from(data: nil), .unavailable)
        XCTAssertEqual(WidgetContent.from(data: Data("{pas du json".utf8)), .unavailable)
        var future: WidgetSnapshot = snapshot()
        future.version = 99
        XCTAssertEqual(WidgetContent.from(data: try JSONEncoder().encode(future)), .unavailable)
        XCTAssertEqual(WidgetContent.from(data: try JSONEncoder().encode(snapshot(moduleEnabled: false))), .moduleOff)
        let good: WidgetSnapshot = snapshot()
        XCTAssertEqual(WidgetContent.from(data: try JSONEncoder().encode(good)), .ready(good))
    }

    func testSameContentIgnoresOnlyTheWriteDate() {
        let a: WidgetSnapshot = snapshot()
        var b: WidgetSnapshot = a
        b.generatedAt = nov16(19, 30)
        XCTAssertTrue(a.hasSameContent(as: b))
        b.running = nil
        XCTAssertFalse(a.hasSameContent(as: b))
    }

    func testAppGroupCandidatesFollowAltStoreRenaming() {
        let base: String = "group.io.github.elprofessorfridg.personallifetracker"
        XCTAssertEqual(WidgetAppGroup.candidates(info: nil), [base])
        let info: [String: Any] = ["ALTAppGroups": ["group.com.autre.app.ABCDE12345", base + ".ABCDE12345"]]
        XCTAssertEqual(WidgetAppGroup.candidates(info: info), [base + ".ABCDE12345", base])
        XCTAssertEqual(WidgetAppGroup.candidates(info: ["ALTAppGroups": "texte"]), [base])
    }

    // MARK: Entrées de timeline

    func testIdleTimelineStopsAtMidnight() {
        let dates: [Date] = WidgetTimelinePlan.dates(snapshot: snapshot(running: false), now: nov16(19, 10), calendar: cal)
        XCTAssertEqual(dates, [nov16(19, 10), nov16(21, 0), nov17(0, 0)], "maintenant, la fin du créneau prévu, minuit")
    }

    func testRunningTimelineHasPlannedEndAndSixHoursOfSteps() {
        let dates: [Date] = WidgetTimelinePlan.dates(snapshot: snapshot(), now: nov16(19, 10), calendar: cal)
        XCTAssertEqual(dates.first, nov16(19, 10))
        XCTAssertEqual(dates.last, nov17(1, 10))
        XCTAssertTrue(dates.contains(nov16(21, 0)))
        XCTAssertTrue(dates.contains(nov17(0, 0)))
        XCTAssertEqual(dates.count, 27, "maintenant, 24 pas de 15 min, la fin prévue et minuit")
    }

    // MARK: Textes

    func testTexts() {
        XCTAssertEqual(WidgetTexts.hours(0), "0 h")
        XCTAssertEqual(WidgetTexts.hours(45), "45 min")
        XCTAssertEqual(WidgetTexts.hours(74), "1 h 14")
        let now: Date = nov16(19, 10)
        XCTAssertEqual(WidgetTexts.when(nov16(21, 0), now: now, calendar: cal), "21:00")
        XCTAssertEqual(WidgetTexts.when(nov17(8, 0), now: now, calendar: cal), "demain 08:00")
        XCTAssertEqual(WidgetTexts.when(makeDate(cal, 2026, 11, 19, 8, 0), now: now, calendar: cal), "jeu. 08:00")
        XCTAssertEqual(WidgetTexts.when(makeDate(cal, 2026, 11, 26, 8, 0), now: now, calendar: cal), "jeu. 26 08:00")
        XCTAssertEqual(WidgetTexts.next(nil, now: now, calendar: cal), "Rien de prévu")
        XCTAssertEqual(WidgetTexts.plannedEnd(nil, calendar: cal), "Fin inconnue")
        XCTAssertEqual(WidgetTexts.plannedEnd(nov16(21, 0), calendar: cal), "Fin prévue 21:00")
    }

    func testInlineText() {
        XCTAssertEqual(WidgetTexts.inline(snapshot(), now: nov16(19, 10), calendar: cal), "Taf jusqu'à 21:00")
        XCTAssertEqual(WidgetTexts.inline(snapshot(), now: nov16(21, 0), calendar: cal), "Taf depuis 17:56", "fin prévue dépassée")
        XCTAssertEqual(WidgetTexts.inline(snapshot(running: false), now: nov16(19, 10), calendar: cal), "Taf jusqu'à 21:00", "pas pointé, mais prévu")
        XCTAssertEqual(WidgetTexts.inline(snapshot(running: false), now: nov16(21, 0), calendar: cal), "Cours demain 08:00")
    }

    /// Parti plus tôt : le créneau a sa session, le widget passe au suivant.
    func testASlotAlreadyDoneIsNotTheCurrentOne() {
        var f: AppFacts = facts(running: false)
        f.sessions.append(SessionFact(activity: .work, start: nov16(18, 0), end: nov16(19, 0)))
        let done: WidgetSnapshot = WidgetSnapshotBuilder.build(facts: f, moduleEnabled: true, showPlace: true, now: nov16(19, 10), calendar: cal)
        XCTAssertNil(done.currentSlot(at: nov16(19, 10)))
        XCTAssertEqual(WidgetTexts.idle(done, now: nov16(19, 10), calendar: cal), "Cours demain 08:00")
    }

    // MARK: Règles de la Live Activity

    func testLiveActivityStartsUpdatesAndRenewsBeforeEightHours() {
        let id: UUID = sessionID
        let record: LiveActivityRecord = LiveActivityRecord(sessionID: id, requestedAt: nov16(9, 0))
        func action(shown: Bool, changed: Bool = false, record: LiveActivityRecord?, now: Date) -> LiveActivityAction {
            return LiveActivityRules.action(sessionID: id, isShown: shown, contentChanged: changed, record: record, now: now)
        }
        XCTAssertEqual(action(shown: false, record: nil, now: nov16(9, 0)), .start)
        XCTAssertEqual(action(shown: true, record: record, now: nov16(10, 0)), .none)
        XCTAssertEqual(action(shown: true, changed: true, record: record, now: nov16(10, 0)), .update)
        XCTAssertEqual(action(shown: false, record: record, now: nov16(10, 0)), .none, "balayée par l'utilisateur")
        XCTAssertEqual(action(shown: true, record: record, now: nov16(16, 44)), .none)
        XCTAssertEqual(action(shown: true, record: record, now: nov16(16, 45)), .renew)
        XCTAssertEqual(action(shown: false, record: record, now: nov16(17, 30)), .start, "coupée par iOS")
        let other: LiveActivityRecord = LiveActivityRecord(sessionID: UUID(), requestedAt: nov16(9, 0))
        XCTAssertEqual(action(shown: false, record: other, now: nov16(10, 0)), .start)
    }

    func testDetectedDepartureAsksForConfirmationUnlessStoppedByButton() {
        var s: SessionFact = SessionFact(activity: .work, start: nov16(17, 56), end: nil, source: .gps, isConfirmed: false, placeName: "Supérette")
        XCTAssertEqual(LiveActivityRules.state(for: s, plannedEnd: nil, showPlace: false, stoppedByButton: false).phase, .running)
        XCTAssertNil(LiveActivityRules.state(for: s, plannedEnd: nil, showPlace: false, stoppedByButton: false).placeName)
        s.end = nov16(21, 0)
        XCTAssertEqual(LiveActivityRules.state(for: s, plannedEnd: nil, showPlace: true, stoppedByButton: false).phase, .toConfirm)
        XCTAssertEqual(LiveActivityRules.state(for: s, plannedEnd: nil, showPlace: true, stoppedByButton: true).phase, .ended)
        s.isConfirmed = true
        XCTAssertEqual(LiveActivityRules.state(for: s, plannedEnd: nil, showPlace: true, stoppedByButton: false).phase, .ended)
    }
}
