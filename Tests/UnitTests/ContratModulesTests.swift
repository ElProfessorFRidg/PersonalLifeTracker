import XCTest
@testable import PersonalLifeTracker

final class ContratModulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func day(_ d: Int, _ h: Int, _ m: Int = 0, month: Int = 11) -> Date {
        return makeDate(TestCalendar.utc, 2026, month, d, h, m)
    }

    private func work(_ start: Date, _ end: Date, place: UUID? = nil) -> SessionFact {
        return SessionFact(start: start, end: end, placeID: place)
    }

    /// « Temps annexes » s'ouvre sur ce qui dépasse l'heure prévue.
    func testOverrunComesFromThePlannedEnd() {
        let shift: ShiftFact = ShiftFact(start: day(16, 14), end: day(16, 18))
        XCTAssertEqual(ContratWork.overrunMinutes(work(day(16, 14), day(16, 18, 23)), shifts: [shift]), 25)
        XCTAssertNil(ContratWork.overrunMinutes(work(day(16, 14), day(16, 18, 9)), shifts: [shift]))
        XCTAssertNil(ContratWork.overrunMinutes(work(day(17, 14), day(17, 19)), shifts: [shift]))
    }

    func testLateEndsAreProposedOnce() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: day(16, 14), end: day(16, 18)), ShiftFact(start: day(17, 14), end: day(17, 18))]
        facts.sessions = [work(day(16, 14), day(16, 18, 23)), work(day(17, 14), day(17, 18, 40))]
        let found: [CTOverrun] = CTOverrun.find(facts: facts, entries: [], now: day(18, 9), calendar: cal)
        XCTAssertEqual(found.map { $0.minutes }, [40, 25])
        let noted: CTExtraEntry = CTExtraEntry(sessionID: found[0].id, date: day(17, 14), label: "Rangement", minutes: 40)
        XCTAssertEqual(CTOverrun.find(facts: facts, entries: [noted], now: day(18, 9), calendar: cal).map { $0.minutes }, [25])
        XCTAssertEqual(CTOverrun.find(facts: facts, entries: [], now: day(18, 9).addingTimeInterval(20 * 86_400), calendar: cal), [])
    }

    func testRoadsJoinBothDirections() {
        let north: UUID = UUID(), south: UUID = UUID(), far: UUID = UUID()
        func trip(_ id: String, _ from: UUID, _ to: UUID, _ minutes: Int) -> ContratWork.Transfer {
            return ContratWork.Transfer(id: id, day: day(16, 0), fromPlace: from, toPlace: to, minutes: minutes, kilometers: 3)
        }
        let roads: [ContratWork.Road] = ContratWork.roads([trip("a", north, south, 20), trip("b", south, north, 30), trip("c", north, far, 50)])
        XCTAssertEqual(roads.map { $0.count }, [2, 1])
        XCTAssertEqual(roads.first?.averageMinutes, 25)
        XCTAssertEqual(ContratWork.roads([]), [])
    }

    func testAgeLoadKeepsTheExtremes() {
        let spans: [CTWorkSpan] = [CTWorkSpan(start: day(16, 9), end: day(16, 12)), CTWorkSpan(start: day(16, 13), end: day(16, 18)),
                                   CTWorkSpan(start: day(17, 6), end: day(17, 10))]
        XCTAssertEqual(ContratWork.ageLoad(spans, calendar: cal), ContratWork.AgeLoad(day: 480, week: 720, rest: 720))
        XCTAssertEqual(ContratWork.ageLoad([], calendar: cal), ContratWork.AgeLoad())
    }

    /// La règle rapide répond comme la lecture jour par jour, changements d'heure compris.
    func testNightAnswersLikeTheCalendar() {
        var paris: Calendar = Calendar(identifier: .gregorian)
        paris.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        func slow(_ span: CTWorkSpan, from: Int, to: Int) -> Bool {
            var day: Date = paris.date(byAdding: .day, value: -1, to: paris.startOfDay(for: span.start)) ?? span.start
            while day < span.end {
                guard let next = paris.date(byAdding: .day, value: 1, to: day), let begins = paris.date(bySettingHour: from, minute: 0, second: 0, of: day),
                      let ends = paris.date(bySettingHour: to, minute: 0, second: 0, of: next) else { return false }
                if span.start < ends && span.end > begins { return true }
                day = next
            }
            return false
        }
        for first in [makeDate(paris, 2026, 3, 28, 0, 0), makeDate(paris, 2026, 10, 24, 0, 0), makeDate(paris, 2026, 12, 14, 0, 0)] {
            for quarter in 0..<(3 * 96) {
                let start: Date = first.addingTimeInterval(Double(quarter) * 900)
                for length in [15, 60, 240, 480, 720] {
                    let span: CTWorkSpan = CTWorkSpan(start: start, end: start.addingTimeInterval(Double(length) * 60))
                    XCTAssertEqual(ContratWork.touchesNight(span, from: 22, to: 6, calendar: paris), slow(span, from: 22, to: 6), "\(start) \(length)")
                    XCTAssertEqual(ContratWork.touchesNight(span, from: 20, to: 6, calendar: paris), slow(span, from: 20, to: 6), "\(start) \(length)")
                }
            }
        }
    }

    func testAgeBandsAndBirthdayChange() {
        let birth: Date = makeDate(cal, 2010, 3, 15, 0, 0)
        XCTAssertEqual(ContratAge.age(birth: birth, on: makeDate(cal, 2026, 3, 14, 12, 0), calendar: cal), 15)
        XCTAssertEqual(ContratAge.age(birth: birth, on: makeDate(cal, 2026, 3, 15, 0, 0), calendar: cal), 16)
        XCTAssertEqual(ContratAgeBand.band(age: 15), .under16)
        XCTAssertEqual(ContratAgeBand.band(age: 16), .from16to17)
        XCTAssertEqual(ContratAgeBand.band(age: 18), .adult)
        let change = ContratAge.nextChange(birth: birth, after: day(16, 12), calendar: cal)
        XCTAssertEqual(change?.age, 18)
        XCTAssertEqual(change?.date, makeDate(cal, 2028, 3, 15, 0, 0))
    }

    func testMinorAlertsForLongDayAndNight() {
        // 14:00 à 22:30 : 8 h 30, touche la nuit, plus de 4 h 30 d'un bloc.
        let span = CTWorkSpan(start: day(16, 14), end: day(16, 22, 30))
        XCTAssertEqual(ContratWork.ageAlerts([span], band: .from16to17, calendar: cal).count, 3)
        XCTAssertFalse(ContratWork.touchesNight(CTWorkSpan(start: day(16, 14), end: day(16, 22)), from: 22, to: 6, calendar: cal))
        XCTAssertTrue(ContratWork.touchesNight(CTWorkSpan(start: day(16, 5), end: day(16, 9)), from: 22, to: 6, calendar: cal))
    }

    func testTheChainHoldsAcrossSundayAndBreaksOnRest() {
        // Du vendredi 13 au jeudi 19 : 7 jours d'affilée. Vendredi 20 libre, samedi 21 prévu.
        let days: Set<Date> = Set((13...19).map { day($0, 0) } + [day(21, 0)])
        let weeks: [[ContratWork.ChainDay]] = ContratWork.chain(days, now: day(18, 10), calendar: cal)
        XCTAssertEqual(weeks.map { $0.count }, [7, 7, 7])
        XCTAssertEqual(weeks[0].map { $0.isWorked }, [false, false, false, false, true, true, true])
        XCTAssertFalse(weeks[0][4].holdsPrevious)
        XCTAssertTrue(weeks[1][0].holdsPrevious)
        XCTAssertTrue(weeks[1][2].isToday)
        XCTAssertTrue(weeks[1][3].isAhead && weeks[1][3].isLong)
        XCTAssertFalse(weeks[1][5].holdsPrevious || weeks[1][5].isLong)
        XCTAssertFalse(weeks[2].contains { $0.isWorked })
    }

    func testStreakAndShortRest() {
        var spans: [CTWorkSpan] = []
        for d in 16...18 { spans.append(CTWorkSpan(start: day(d, 9), end: day(d, 12))) }
        let days = ContratWork.workedDays(spans, calendar: cal)
        XCTAssertEqual(ContratWork.streak(around: day(19, 8), days: days, calendar: cal), 3)
        XCTAssertEqual(ContratWork.streak(around: day(20, 8), days: days, calendar: cal), 0)
        // Fin à 23:00 puis reprise à 08:00 : 9 h de repos.
        let tight = [CTWorkSpan(start: day(16, 18), end: day(16, 23)), CTWorkSpan(start: day(17, 8), end: day(17, 12))]
        let short = ContratWork.shortRests(tight, minimumMinutes: 660, calendar: cal)
        XCTAssertEqual(short.count, 1)
        XCTAssertEqual(short.first?.minutes, 540)
    }

    /// À 18 h, le service de 17 h à 21 h sans pointage reste un jour de taf ; avec une session, il ne compte pas deux fois.
    func testARunningSlotStillCounts() {
        let shift: ShiftFact = ShiftFact(start: day(17, 17), end: day(17, 21), activity: .work)
        let alone: AppFacts = AppFacts(sessions: [], shifts: [shift], base: .exact)
        XCTAssertEqual(ContratWork.spans(facts: alone, now: day(17, 18), calendar: cal).count, 1)
        XCTAssertEqual(ContratWork.spans(facts: alone, now: day(17, 22), calendar: cal).count, 0)
        let clocked: AppFacts = AppFacts(sessions: [SessionFact(start: day(17, 17), end: nil)], shifts: [shift], base: .exact)
        XCTAssertEqual(ContratWork.spans(facts: clocked, now: day(17, 18), calendar: cal).count, 1)
    }

    func testEmployerTotalsAndOverlap() {
        let a = UUID()
        let b = UUID()
        let placeA = UUID()
        var facts = AppFacts()
        facts.employers = [EmployerFact(id: a, name: "A"), EmployerFact(id: b, name: "B")]
        facts.contracts = [ContractFact(start: day(1, 0), hourlyGross: 13, employerID: a, placeIDs: [placeA])]
        facts.sessions = [work(day(16, 9), day(16, 12), place: placeA), work(day(16, 11), day(16, 13))]
        let rows = ContratWork.totals(facts: facts, placeMemory: [:], in: FactPeriods.month(day(16, 0), calendar: cal),
                                      now: day(20, 0), calendar: cal)
        XCTAssertEqual(rows.first?.name, "A")
        XCTAssertEqual(rows.first?.minutes, 180)
        XCTAssertEqual(rows.first?.gross ?? 0, 39, accuracy: 0.001)
        XCTAssertNil(rows.last?.id)
        let month: DateInterval = FactPeriods.month(day(16, 0), calendar: cal)
        XCTAssertNil(ContratWork.waitingNote(facts, in: month, now: day(20, 0), calendar: cal))
        var waiting: AppFacts = facts
        waiting.sessions[1].isConfirmed = false
        XCTAssertEqual(ContratWork.waitingNote(waiting, in: month, now: day(20, 0), calendar: cal), "dont \(Formatting.duration(minutes: 120)) à confirmer")
        let overlaps = ContratWork.overlaps(facts: facts, since: day(1, 0), now: day(20, 0))
        XCTAssertEqual(overlaps.count, 1)
        XCTAssertEqual(overlaps.first?.minutes, 60)
        XCTAssertEqual(overlaps.first?.sessionID, facts.sessions[1].id)
    }

    func testCounters() {
        // 15 novembre 2026 : dimanche. 11 novembre : férié (mercredi).
        var facts = AppFacts()
        facts.sessions = [work(day(11, 9), day(11, 12)), work(day(15, 18), day(15, 23))]
        let c = ContratWork.counters(facts: facts, in: FactPeriods.year(day(15, 0), calendar: cal), eveningHour: 20,
                                     now: day(20, 0), calendar: cal)
        XCTAssertEqual(c.sundays, 1)
        XCTAssertEqual(c.holidays, 1)
        XCTAssertEqual(c.evenings, 1)
        XCTAssertEqual(c.nights, 1)
        XCTAssertEqual(c.weekends, 1)
        XCTAssertEqual(c.longestStreak, 1)
        facts.sessions.append(work(day(15, 18).addingTimeInterval(21 * 86_400), day(15, 19).addingTimeInterval(21 * 86_400)))
        let months = ContratWork.monthly(facts: facts, year: FactPeriods.year(day(15, 0), calendar: cal), eveningHour: 20, now: day(28, 0), calendar: cal)
        XCTAssertEqual(months.map { $0.sundays }, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1])
        XCTAssertEqual(months.map { $0.holidays }.reduce(0, +), 1)
    }

    func testTransfersBetweenSites() {
        let p = UUID()
        let q = UUID()
        var facts = AppFacts()
        facts.places = [PlaceFact(id: p, name: "P", latitude: 48, longitude: 2), PlaceFact(id: q, name: "Q", latitude: 49, longitude: 2)]
        facts.sessions = [work(day(16, 9), day(16, 12), place: p), work(day(16, 13), day(16, 17), place: q)]
        let trips = ContratWork.transfers(facts: facts, in: FactPeriods.month(day(16, 0), calendar: cal), maxGapMinutes: 120, calendar: cal)
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(trips.first?.minutes, 60)
        // Un degré de latitude : environ 111 km.
        XCTAssertEqual(trips.first?.kilometers ?? 0, 111.2, accuracy: 0.5)
    }

    func testExtraTimeSummary() {
        let entries = [CTExtraEntry(date: day(16, 9), label: "Briefing", minutes: 10, paid: "yes"),
                       CTExtraEntry(date: day(17, 9), label: "Habillage", minutes: 5)]
        let s = CTExtraSummary.of(entries, in: FactPeriods.month(day(16, 0), calendar: cal))
        XCTAssertEqual(s, CTExtraSummary(total: 15, paid: 10, unpaid: 0, unknown: 5))
    }

    func testContractCheck() {
        XCTAssertEqual(ContratDocs.isBelowSmic(rate: 12.31), true)
        XCTAssertEqual(ContratDocs.isBelowSmic(rate: 12.51), false)
        XCTAssertNil(ContratDocs.isBelowSmic(rate: nil))
        // 4 semaines : 4 jours. 20 semaines : plafond de 14 jours. Un an : 31 jours.
        XCTAssertEqual(ContratDocs.cddTrialMaxDays(start: day(2, 0), end: day(29, 0), calendar: cal), 4)
        XCTAssertEqual(ContratDocs.cddTrialMaxDays(start: makeDate(cal, 2026, 1, 1, 0, 0), end: makeDate(cal, 2026, 5, 20, 0, 0), calendar: cal), 14)
        XCTAssertEqual(ContratDocs.cddTrialMaxDays(start: makeDate(cal, 2026, 1, 1, 0, 0), end: makeDate(cal, 2026, 12, 31, 0, 0), calendar: cal), 31)
    }

    func testTheJournalKnowsWhereTheContractStands() {
        let cal: Calendar = TestCalendar.utc
        var facts: AppFacts = AppFacts()
        let now: Date = makeDate(cal, 2026, 11, 11, 15, 0)
        XCTAssertNil(ContratDocs.span(facts: facts, now: now, calendar: cal))
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 1, 0, 0), end: makeDate(cal, 2026, 11, 21, 0, 0), employerName: "Épicerie")]
        XCTAssertEqual(ContratDocs.span(facts: facts, now: now, calendar: cal), CTStanding(days: 10, caption: "avant la fin", share: 0.5))
        facts.contracts[0].end = nil
        XCTAssertEqual(ContratDocs.span(facts: facts, now: now, calendar: cal), CTStanding(days: 10, caption: "chez Épicerie", share: nil))
        // Les mêmes lignes gardent leur numéro, et aucune ne partage celui d'une autre.
        facts.contracts[0].end = makeDate(cal, 2026, 11, 21, 0, 0)
        let first: [UUID] = ContratDocs.contractEntries(facts: facts).map { $0.id }
        XCTAssertEqual(first, ContratDocs.contractEntries(facts: facts).map { $0.id })
        XCTAssertEqual(Set(first).count, 2)
    }

    func testTheJournalMarksTheHundredthHour() {
        let cal: Calendar = TestCalendar.utc
        var facts: AppFacts = AppFacts()
        let base: Date = makeDate(cal, 2026, 11, 2, 8, 0)
        facts.sessions = (0..<13).map { (day: Int) -> SessionFact in
            let start: Date = base.addingTimeInterval(Double(day) * 86_400)
            return SessionFact(start: start, end: start.addingTimeInterval(8 * 3600))
        }
        let list: [CTJournalEntry] = ContratDocs.milestones(facts: facts, now: makeDate(cal, 2026, 12, 1, 0, 0), calendar: cal)
        XCTAssertEqual(list.first?.title, "100 h de taf")
        XCTAssertEqual(list.first.map { cal.component(.day, from: $0.date) }, 14)
    }

    /// Les preuves d'une embauche viennent des sessions confirmées, et rien d'autre.
    func testHireFactsComeFromRealHours() {
        var facts: AppFacts = AppFacts()
        let base: Date = makeDate(TestCalendar.utc, 2026, 11, 1, 0, 0)
        facts.sessions = (0..<3).map { (week: Int) -> SessionFact in
            // Trois dimanches, de 7 h à 11 h.
            let start: Date = base.addingTimeInterval(Double(week) * 7 * 86_400 + 7 * 3600)
            return SessionFact(start: start, end: start.addingTimeInterval(4 * 3600))
        }
        let now: Date = makeDate(TestCalendar.utc, 2026, 11, 20, 12, 0)
        let lines: [String] = ContratDocs.interviewFacts(model: .hire, facts: facts, now: now, calendar: TestCalendar.utc)
        XCTAssertEqual(lines, ["12 heures de travail faites.", "3 débuts avant 8 h.", "3 dimanches travaillés."])
        facts.sessions = []
        XCTAssertEqual(ContratDocs.interviewFacts(model: .hire, facts: facts, now: now, calendar: TestCalendar.utc), [])
        XCTAssertEqual(Set(ContratDocs.hireQuestions.map { $0.id }).count, ContratDocs.hireQuestions.count)
    }

    /// Une semaine d'avant l'app ne fait pas baisser la moyenne.
    func testInterviewAverageSkipsEmptyWeeks() {
        var facts: AppFacts = AppFacts()
        let now: Date = makeDate(TestCalendar.utc, 2026, 11, 20, 12, 0)
        func week(_ back: Int, hours: Double) -> SessionFact {
            let start: Date = makeDate(TestCalendar.utc, 2026, 11, 18, 8, 0).addingTimeInterval(Double(-back) * 7 * 86_400)
            return SessionFact(start: start, end: start.addingTimeInterval(hours * 3600))
        }
        func line() -> String? {
            return ContratDocs.interviewFacts(model: .raise, facts: facts, now: now, calendar: TestCalendar.utc).first?.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        XCTAssertNil(line())
        facts.sessions = [week(1, hours: 6)]
        XCTAssertEqual(line(), "6 h la dernière semaine notée.")
        facts.sessions = [week(2, hours: 4), week(1, hours: 6)]
        XCTAssertEqual(line(), "Sur les 2 dernières semaines notées : 5 h par semaine en moyenne.")
    }

    func testInterviewSaysWhenTheRateIsUnderTheMinimum() {
        func line(_ rate: Double) -> String {
            var facts: AppFacts = AppFacts()
            facts.contracts = [ContractFact(start: nov16(8, 0), hourlyGross: rate)]
            return ContratDocs.interviewFacts(model: .raise, facts: facts, now: nov17(8, 0), calendar: TestCalendar.utc).last?
                .replacingOccurrences(of: "\u{00A0}", with: " ") ?? ""
        }
        XCTAssertEqual(line(12.50), "Taux actuel : 12,50 € brut de l'heure, 0,01 € sous le SMIC (12,51 €).")
        XCTAssertEqual(line(12.51), "Taux actuel : 12,51 € brut de l'heure, au SMIC (12,51 €).")
        XCTAssertEqual(line(13.76), "Taux actuel : 13,76 € brut de l'heure, 10 % au-dessus du SMIC (12,51 €).")
    }

    func testDialableNumber() {
        XCTAssertEqual(ContratDocs.dialable("+33 6 12.34-56 78"), "+33612345678")
        XCTAssertEqual(ContratDocs.dialable("poste"), "")
        let boss: CTContact = CTContact(name: "Alex", role: "Responsable", phone: "06 12 34 56 78")
        let mate: CTContact = CTContact(name: "Sam", phone: "0611111111")
        XCTAssertEqual(ContratDocs.managerToWarn([mate, boss])?.name, "Alex")
        XCTAssertNil(ContratDocs.managerToWarn([CTContact(name: "Lou", role: "Responsable")]))
        XCTAssertEqual(ContratDocs.messageURL(phone: boss.phone, text: "18:06, là")?.absoluteString, "sms:0612345678&body=18%3A06%2C%20l%C3%A0")
    }

    func testExperienceExportKeepsMeasuredAndManualLines() {
        XCTAssertEqual(ContratDocs.experienceExport(measured: [], past: [CTExperience(role: "Baby-sitting", organisation: "", period: "2026", missions: "")]), "Baby-sitting (2026)")
        let past = [CTExperience(role: "Stage", organisation: "Atelier Nord", period: "juin", missions: "accueil")]
        let text = ContratDocs.experienceExport(measured: ["10 h de travail"], past: past)
        XCTAssertEqual(text, "10 h de travail\nStage, Atelier Nord (juin) : accueil")
    }

    func testInternJournalIsChronological() {
        let days = [CTInternDay(date: day(18, 0), tasks: "Soudure"), CTInternDay(date: day(16, 0), tasks: "Plans")]
        let text = ContratDocs.internJournal(days, calendar: cal)
        let first = text.range(of: "Plans")
        let second = text.range(of: "Soudure")
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertTrue((first?.lowerBound ?? text.endIndex) < (second?.lowerBound ?? text.startIndex))
    }
}
