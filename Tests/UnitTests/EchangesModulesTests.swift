import XCTest
@testable import PersonalLifeTracker

final class EchangesModulesTests: XCTestCase {
    private let cal = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return makeDate(cal, 2026, 11, day, hour, minute)
    }

    func testBalanceIgnoresReturnedAndCrossed() {
        let swaps = [
            EchSwap(date: at(16, 0), person: "Lea", direction: .took, status: .done, minutes: 240),
            EchSwap(date: at(16, 0), person: "Sam", direction: .gave, status: .toReturn, minutes: 180),
            EchSwap(date: at(16, 0), person: "Sam", direction: .gave, status: .returned, minutes: 600),
            EchSwap(date: at(16, 0), person: "Max", direction: .crossed, status: .planned, minutes: 300)
        ]
        XCTAssertEqual(EchSwapRules.balance(swaps), EchBalance(owedToMe: 240, iOwe: 180))
    }

    func testReminderIsEveAtSix() {
        XCTAssertEqual(EchSwapRules.reminderDate(due: at(20, 9), calendar: cal), at(19, 18))
    }

    func testTeamPresentAndFree() {
        let team = EchTeamRules.merging([], name: "Lea", monday: at(16, 0),
                                        slots: [EchTeamSlot(start: at(17, 9), end: at(17, 17))], calendar: cal)
        XCTAssertEqual(EchTeamRules.present(team, start: at(17, 16), end: at(17, 20)), ["Lea"])
        XCTAssertEqual(EchTeamRules.present(team, start: at(17, 17), end: at(17, 20)), [])
        XCTAssertEqual(EchTeamRules.free(team, on: at(18, 0), calendar: cal), ["Lea"])
        XCTAssertEqual(EchTeamRules.free(team, on: at(25, 0), calendar: cal), [])
    }

    func testCompanyText() {
        let team: [EchMember] = ["Lea", "Sam", "Max", "Ines", "Tom"].map { EchMember(name: $0, slots: [EchTeamSlot(start: at(17, 9), end: at(17, 17))]) }
        XCTAssertNil(EchTeamRules.company([], start: at(17, 9), end: at(17, 12)))
        XCTAssertEqual(EchTeamRules.company(Array(team.prefix(3)), start: at(17, 9), end: at(17, 12)), "Avec Lea, Sam, Max")
        XCTAssertEqual(EchTeamRules.company(team, start: at(17, 9), end: at(17, 12)), "Avec Lea, Sam et 3 autres")
    }

    func testProposalsRespectBusyAndRest() {
        let request = EchPlanRequest(monday: at(16, 0), targetMinutes: 600, shiftMinutes: 300, startHour: 9)
        // Cours le lundi, taf finissant à 23 h le mardi : mercredi 9 h est à 10 h de là.
        let proposals = EchPlanRules.proposals(request, busy: [EchBusy(start: at(16, 8), end: at(16, 12))],
                                               work: [EchBusy(start: at(17, 18), end: at(17, 23))], blocked: [],
                                               now: at(15, 8), calendar: cal)
        let first = proposals.first { $0.name == "Début de semaine" }
        XCTAssertEqual(first?.slots.map { $0.start }, [at(19, 9), at(20, 9)])
        XCTAssertEqual(first?.minutes, 600)
    }

    /// Tes heures d'abord : lundi 18 h à 21 h et samedi 14 h à 18 h, entières, et le samedi déjà pris laisse sa place.
    func testTheFirstProposalIsYourUsualWeek() {
        let habits: [Int: [PlanningHabitHours]] = [0: [PlanningHabitHours(startMinutes: 18 * 60, lengthMinutes: 180)],
                                                   5: [PlanningHabitHours(startMinutes: 14 * 60, lengthMinutes: 240)]]
        let request = EchPlanRequest(monday: at(16, 0), targetMinutes: 420, shiftMinutes: 180, startHour: 18, startMinute: 30)
        let free = EchPlanRules.proposals(request, busy: [], work: [], blocked: [], habits: habits, now: at(15, 8), calendar: cal)
        XCTAssertEqual(free.first?.name, "Comme d'habitude")
        XCTAssertEqual(free.first?.slots, [EchBusy(start: at(16, 18), end: at(16, 21)), EchBusy(start: at(21, 14), end: at(21, 18))])
        XCTAssertEqual(free.first(where: { $0.name == "Début de semaine" })?.slots.first?.start, at(16, 18).addingTimeInterval(1800))
        let taken = EchPlanRules.proposals(request, busy: [], work: [EchBusy(start: at(21, 9), end: at(21, 12))], blocked: [], habits: habits,
                                           now: at(15, 8), calendar: cal)
        XCTAssertEqual(taken.first?.slots, [EchBusy(start: at(16, 18), end: at(16, 21))])
    }

    func testAvailabilityStatus() {
        let morning = EchAvailabilityRules.bands[0]
        let late = EchBusy(start: at(16, 18), end: at(16, 23))
        XCTAssertEqual(EchAvailabilityRules.status(day: at(17, 0), band: morning, busy: [], soft: [], work: [late], calendar: cal), .rather)
        XCTAssertEqual(EchAvailabilityRules.status(day: at(17, 0), band: morning, busy: [EchBusy(start: at(17, 11), end: at(17, 13))],
                                                   soft: [], work: [], calendar: cal), .busy)
        XCTAssertEqual(EchAvailabilityRules.status(day: at(18, 0), band: morning, busy: [], soft: [], work: [late], calendar: cal), .free)
    }

    /// Tout le jour : pris, puis libre, puis le calcul.
    func testSweepingARowGoesRound() {
        let computed: [EchAvailability] = [.free, .rather, .busy]
        XCTAssertEqual(EchAvailabilityRules.sweep(computed, computed: computed), .busy)
        XCTAssertEqual(EchAvailabilityRules.sweep([.busy, .busy, .busy], computed: computed), .free)
        XCTAssertNil(EchAvailabilityRules.sweep([.free, .free, .free], computed: computed))
        XCTAssertEqual(EchAvailabilityRules.sweep([.free, .free], computed: [.free, .free]), .busy)
    }

    func testOfferTomorrow() {
        let offer = EchOfferParser.read("Tu peux venir demain 14h-19h ?", now: at(16, 8), calendar: cal)
        XCTAssertEqual(offer, EchOffer(day: at(17, 0), startMinutes: 840, endMinutes: 1140))
    }

    func testOfferDateIsNotReadAsHours() {
        let offer = EchOfferParser.read("Dispo le 20/11 de 9h30 à 12h ?", now: at(16, 8), calendar: cal)
        XCTAssertEqual(offer, EchOffer(day: at(20, 0), startMinutes: 570, endMinutes: 720))
    }

    func testOfferWrittenLikeAMessage() {
        let evening: EchOffer = EchOffer(day: at(17, 0), startMinutes: 1080, endMinutes: 1320)
        for text in ["hello c possible 2main 18h 22h", "[16/11/2026 08:12] Nolan: tu peux bosser demain soir 18h-22h ?"] {
            XCTAssertEqual(EchOfferParser.read(text, now: at(16, 9), calendar: cal), evening, text)
        }
        XCTAssertEqual(EchOfferParser.read("Tu pourrais venir demain ? genre 13h", now: at(16, 8), calendar: cal), EchOffer(day: at(17, 0)))
    }

    func testAmbiguousHoursAreNotGuessed() {
        let offer = EchOfferParser.read("vendredi 6-2 ?", now: at(16, 8), calendar: cal)
        XCTAssertEqual(offer.day, at(20, 0))
        XCTAssertNil(offer.startMinutes)
    }

    func testCalendarIgnoresBirthdaysAllDayAndExcluded() {
        let events = [
            EchEventTime(calendarID: "a", start: at(16, 9), end: at(16, 10), isAllDay: false, isBirthday: false),
            EchEventTime(calendarID: "a", start: at(17, 0), end: at(18, 0), isAllDay: true, isBirthday: false),
            EchEventTime(calendarID: "b", start: at(16, 9), end: at(16, 10), isAllDay: false, isBirthday: false),
            EchEventTime(calendarID: "c", start: at(16, 9), end: at(16, 10), isAllDay: false, isBirthday: true)
        ]
        let busy = EchCalendarRules.busy(events, state: EchCalendarState(excluded: ["b"], soft: ["a"]))
        XCTAssertEqual(busy, [EchCalendarBusy(calendarID: "a", start: at(16, 9), end: at(16, 10), isHard: false)])
    }

    func testICSReadsFoldedUTCAndTZIDAndCountsUnknownRepeats() {
        let text = [
            "BEGIN:VCALENDAR",
            "BEGIN:VEVENT", "DTSTART:20261117T140000Z", "DTEND:20261117T180000Z", "SUMMARY:Ouver", " ture", "END:VEVENT",
            "BEGIN:VEVENT", "DTSTART;TZID=Europe/Paris:20261118T090000", "DTEND;TZID=Europe/Paris:20261118T120000", "END:VEVENT",
            "BEGIN:VEVENT", "DTSTART:20261119T090000Z", "DTEND:20261119T100000Z", "RRULE:FREQ=MONTHLY", "END:VEVENT",
            "END:VCALENDAR"
        ].joined(separator: "\r\n")
        let result = EchICSReader.read(text, calendar: cal, now: at(16, 7))
        XCTAssertEqual(result.events.map { $0.start }, [at(17, 14), at(18, 8)])
        XCTAssertEqual(result.events.first?.title, "Ouverture")
        XCTAssertEqual(result.skipped, 1)
    }

    func testShortWeekdaySessionsLookLikeClasses() {
        func event(_ day: Int, _ hour: Int, _ hours: Int) -> EchImported {
            return EchImported(start: at(day, hour), end: at(day, hour + hours), title: "")
        }
        XCTAssertEqual(EchImportGuess.activity([event(16, 8, 2), event(16, 10, 1), event(17, 8, 2), event(18, 14, 3)], calendar: cal), .education)
        XCTAssertEqual(EchImportGuess.activity([event(16, 9, 8), event(17, 9, 8), event(20, 12, 7), event(21, 12, 7)], calendar: cal), .work)
        XCTAssertEqual(EchImportGuess.activity([event(16, 8, 2)], calendar: cal), .work)
    }

    func testCSVOvernightAndBadLine() {
        let result = EchCSVReader.read("date;debut;fin\n17/11/2026;22h;02h\npas une date;9h;12h", calendar: cal)
        XCTAssertEqual(result.events, [EchImported(start: at(17, 22), end: at(18, 2), title: "")])
        XCTAssertEqual(result.skipped, 1, "La ligne de titres n'est pas une ligne ratée")
    }

    /// Pause, durée, total et numéro de semaine ne sont pas des heures de taf.
    func testColumnsThatCountAreNotShifts() {
        func hours(_ text: String) -> [String] {
            return EchCSVReader.read(text, calendar: cal, now: at(16, 9), names: ["Tom"]).events.map { "\(cal.component(.day, from: $0.start)) \(cal.component(.hour, from: $0.start))-\(cal.component(.hour, from: $0.end)) \($0.title)" }
        }
        XCTAssertEqual(hours("Date,Début,Fin,Pause,Durée\n18/11/2026,09:00,17:00,00:30,07:30"), ["18 9-17 "])
        XCTAssertEqual(hours("18/11/2026,09:00,17:00,00:30,07:30"), ["18 9-17 "], "Sans titres, le calcul tombe juste : pause et total")
        XCTAssertEqual(hours("Date;Jour;Début;Fin;Pause (min);Total heures;Poste\n18/11/2026;Mercredi;09:00;17:00;30;7,5;Caisse"), ["18 9-17 Caisse"])
        XCTAssertEqual(hours("Semaine;Date;Prise de poste;Fin de poste;Amplitude\n47;18/11/2026;21:00;05:00;08:00"), ["18 21-5 "])
        XCTAssertEqual(hours("Nom;Prénom;Date;Début;Fin;Total\nGarnier;Tom;18/11/2026;9h00;13h00;4h00\nBenali;Sarah;18/11/2026;13h00;19h00;6h00"), ["18 9-13 "])
        XCTAssertEqual(hours("Date,Horaire,Heures\n18/11/2026,\"9h-12h, 14h-18h\",\"7,00\""), ["18 9-12 ", "18 14-18 "])
        XCTAssertEqual(hours("Subject,Start Date,Start Time,End Date,End Time\nCaisse,18/11/2026,9:00 AM,18/11/2026,5:00 PM"), ["18 9-17 Caisse"])
        XCTAssertEqual(hours("Date;Début;Fin\n18/11/2026;9;17"), ["18 9-17 "])
    }

    func testRestInACalendarIsNotWork() {
        let text: String = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nDTSTART:20261117T090000\nDTEND:20261117T170000\nSUMMARY:Indisponible\nEND:VEVENT\nBEGIN:VEVENT\nDTSTART:20261118T090000\nDTEND:20261118T170000\nSUMMARY:Caisse\nEND:VEVENT\nEND:VCALENDAR"
        let result = EchICSReader.read(text, calendar: cal, now: at(16, 9))
        XCTAssertEqual(result.events.map { $0.title }, ["Caisse"])
        XCTAssertEqual(result.skipped, 1)
        XCTAssertFalse(EchICSReader.isOff("Remplacement repos Léa"))
    }

    /// Export d'un tableur : nom en premier, jour écrit, heures dans une ou deux cases, secondes d'Excel.
    func testReadsASpreadsheetOfTheWholeTeam() {
        let text: String = """
        Nom;Date;Début;Fin;Poste
        Tom GARNIER;mar. 17/11/2026;09:00:00;12:00:00;Caisse
        Sarah BENALI;17/11/2026;12:00;18:00;Caisse
        Tom GARNIER;18/11/26;9h-12h;14h-18h;Drive
        Tom GARNIER;19/11/2026;repos;;
        """
        let result = EchCSVReader.read(text, calendar: cal, now: at(16, 9), names: ["Tom"])
        XCTAssertEqual(result.events.map { $0.start }, [at(17, 9), at(18, 9), at(18, 14)])
        XCTAssertEqual(result.events.map { $0.end }, [at(17, 12), at(18, 12), at(18, 18)])
        // Nom inconnu : les créneaux des collègues ne deviennent pas les tiens, l'écran demande qui tu es.
        let unknown = EchCSVReader.read(text, calendar: cal, now: at(16, 9))
        XCTAssertEqual(unknown.people, ["Tom GARNIER", "Sarah BENALI"])
        XCTAssertTrue(unknown.events.isEmpty)
    }

    func testSwapMessageSaysWhoTookWhat() {
        let swap = EchSwap(date: at(17, 0), person: "Lea", direction: .gave, minutes: 240)
        let text = EchSwapRules.message(swap, calendar: cal)
        XCTAssertTrue(text.hasPrefix("Salut Lea, tu as pris mon créneau du "))
        XCTAssertTrue(text.contains("17"))
    }

    func testKnownNamesHaveNoDuplicate() {
        XCTAssertEqual(EchSwapRules.names([["Lea", " "], ["lea", "Sam "]]), ["Lea", "Sam"])
    }

    func testUpcomingSlotsOfAMember() {
        let member = EchMember(name: "Lea", slots: [EchTeamSlot(start: at(20, 9), end: at(20, 12)),
                                                    EchTeamSlot(start: at(16, 9), end: at(16, 12)),
                                                    EchTeamSlot(start: at(18, 9), end: at(18, 12))])
        XCTAssertEqual(EchTeamRules.upcoming(member, after: at(17, 0)).map { $0.start }, [at(18, 9), at(20, 9)])
    }

    func testAppointmentBecomesBlock() {
        let night = EchCalendarRules.block(start: at(17, 22), end: at(18, 1), isAllDay: false, calendar: cal)
        XCTAssertEqual(night.startDay, at(17, 0))
        XCTAssertEqual(night.endDay, at(17, 0))
        XCTAssertEqual(night.startMinute, 1320)
        XCTAssertEqual(night.endMinute, 60)
        let allDay = EchCalendarRules.block(start: at(17, 0), end: at(18, 23, 59), isAllDay: true, calendar: cal)
        XCTAssertNil(allDay.startMinute)
        XCTAssertEqual(allDay.endDay, at(18, 0))
        XCTAssertTrue(EchCalendarRules.isBlocked(allDay, in: [allDay]))
        XCTAssertFalse(EchCalendarRules.isBlocked(night, in: [allDay]))
    }

    func testWorkOutsideAKnownPlanLooksLikeAReplacement() {
        let friday: ShiftFact = ShiftFact(start: at(20, 18), end: at(20, 22))
        XCTAssertTrue(EchSwapRules.isOffPlan(start: at(17, 18), end: at(17, 22), shifts: [friday], calendar: cal))
        XCTAssertFalse(EchSwapRules.isOffPlan(start: at(20, 17), end: at(20, 22), shifts: [friday], calendar: cal))
        XCTAssertFalse(EchSwapRules.isOffPlan(start: at(17, 18), end: at(17, 22), shifts: [], calendar: cal))
        let nextWeek: ShiftFact = ShiftFact(start: at(27, 18), end: at(27, 22))
        XCTAssertFalse(EchSwapRules.isOffPlan(start: at(17, 18), end: at(17, 22), shifts: [nextWeek], calendar: cal))
    }

    func testRescuesAddUpByPerson() {
        let start: Date = Date(timeIntervalSince1970: 1_790_000_000)
        func item(_ day: Int, _ minutes: Int, _ who: String) -> EchReplacement {
            return EchReplacement(date: start.addingTimeInterval(Double(day) * 86_400), minutes: minutes, forWhom: who)
        }
        let rescues: [EchSwapRules.Rescue] = EchSwapRules.rescues([item(3, 120, "Karim "), item(1, 240, "karim"), item(2, 300, "Zoé"), item(4, 500, " ")])
        XCTAssertEqual(rescues, [EchSwapRules.Rescue(name: "Karim", count: 2, minutes: 360), EchSwapRules.Rescue(name: "Zoé", count: 1, minutes: 300)])
    }

    func testAgendaSeesAppointmentsDuringWork() {
        let start: Date = Date(timeIntervalSince1970: 1_790_000_000)
        let shift: ShiftFact = ShiftFact(start: start, end: start.addingTimeInterval(4 * 3_600))
        let inside: Date = start.addingTimeInterval(3_600)
        XCTAssertEqual(AgendaItem.clash(start: inside, end: inside.addingTimeInterval(1_800), isAllDay: false, shifts: [shift])?.id, shift.id)
        XCTAssertNil(AgendaItem.clash(start: inside, end: inside.addingTimeInterval(1_800), isAllDay: true, shifts: [shift]))
        XCTAssertNil(AgendaItem.clash(start: shift.end, end: shift.end.addingTimeInterval(1_800), isAllDay: false, shifts: [shift]))
        XCTAssertNil(AgendaItem.clash(start: inside, end: shift.end, isAllDay: false, shifts: [ShiftFact(start: start, end: shift.end, activity: .education)]))
    }
}
