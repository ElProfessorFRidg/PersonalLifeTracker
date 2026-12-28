import XCTest
@testable import PersonalLifeTracker

/// La recherche qui agit. Le 18 novembre 2026 est un mercredi.
final class QuickWishTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func read(_ text: String, isRunning: Bool = false) -> QuickWish? {
        return QuickWish.read(text, categories: ArgentExpensesData.defaultCategories, isRunning: isRunning, now: makeDate(cal, 2026, 11, 18, 12, 0), calendar: cal)
    }

    private func slot(_ day: Int, _ from: Int, _ to: Int) -> DateInterval {
        return DateInterval(start: makeDate(cal, 2026, 11, day, from, 0), end: makeDate(cal, 2026, 11, day, to, 0))
    }

    /// Dit en trois mots : le casier, la paie, le livret, la dépense sans catégorie.
    func testThreeWordNotes() {
        XCTAssertEqual(read("casier 42"), .memo("Casier 42"))
        XCTAssertEqual(read("mon casier c'est le 42"), .memo("Mon casier c'est le 42"))
        XCTAssertEqual(read("paie 620 euros"), .paid(cents: 62_000))
        XCTAssertNotEqual(read("paie 2027"), .paid(cents: 202_700))
        XCTAssertNil(read("paie du 12"))
        XCTAssertNil(read("il manque 20 euros dans ma caisse"))
        XCTAssertEqual(read("j'ai mis 100 sur mon livret"), .saving(cents: 10_000, goal: ""))
        XCTAssertEqual(read("j'ai dépensé 12 euros"), .expense(cents: 1_200, category: nil))
        XCTAssertNotEqual(read("j'ai dépensé 12 euros hier"), .expense(cents: 1_200, category: nil))
        XCTAssertEqual(read("démarre"), .start)
        XCTAssertEqual(read("fin", isRunning: true), .stop)
        XCTAssertNil(read("fin"))
    }

    func testSmallNewPhrases() {
        XCTAssertEqual(read("3 pourboires de 5€"), .tip(cents: 1_500))
        XCTAssertEqual(read("2 tips de 2,50 euros"), .tip(cents: 500))
        XCTAssertEqual(read("432 € de paie"), .paid(cents: 43_200))
        XCTAssertEqual(read("covoiturage 5€"), .expense(cents: 500, category: "Transport"))
        XCTAssertEqual(read("covoiturage avec Tom 5€"), .expense(cents: 500, category: "Transport"))
        XCTAssertEqual(read("anniversaire de Tom le 12"), .bigDay(name: "Anniversaire de Tom", date: makeDate(cal, 2026, 12, 12, 0, 0)))
        XCTAssertEqual(read("anniv de Léa le 20"), .bigDay(name: "Anniv de Léa", date: makeDate(cal, 2026, 11, 20, 0, 0)))
    }

    /// « Comme d'habitude » : les jours que tu fais toutes les semaines, notés ou non au planning. Mercredi 18 novembre 2026.
    func testAsUsual() {
        let now: Date = makeDate(cal, 2026, 11, 18, 12, 0)
        var facts: AppFacts = AppFacts()
        for week in 1...6 {
            for day in [21, 22] {
                guard let start = cal.date(byAdding: .day, value: -7 * week, to: makeDate(cal, 2026, 11, day, 9, 0)) else { continue }
                facts.sessions.append(SessionFact(activity: .work, start: start, end: start.addingTimeInterval(6 * 3_600)))
            }
        }
        facts.sessions.sort { $0.start < $1.start }
        func read(_ line: String) -> [DateInterval]? {
            guard case .slots(let slots)? = QuickWish.read(line, categories: [], facts: facts, isRunning: false, now: now, calendar: cal) else { return nil }
            return slots
        }
        for line in ["comme d'habitude", "je bosse comme d'habitude", "je bosse comme d'hab ce week-end", "horaires habituels cette semaine"] {
            XCTAssertEqual(read(line), [slot(21, 9, 15), slot(22, 9, 15)], line)
        }
        XCTAssertEqual(read("je bosse samedi comme d'habitude"), [slot(21, 9, 15)])
        XCTAssertEqual(read("semaine prochaine comme d'habitude sauf samedi"), [slot(29, 9, 15)])
        XCTAssertNil(read("je bosse lundi comme d'habitude"))
        XCTAssertNil(read("je bosse pas samedi comme d'habitude"))
        XCTAssertNil(read("je bosse comme d'habitude ?"))
        facts.shifts = [ShiftFact(start: makeDate(cal, 2026, 11, 21, 10, 0), end: makeDate(cal, 2026, 11, 21, 16, 0))]
        XCTAssertEqual(read("je bosse comme d'habitude ce week-end"), [slot(22, 9, 15)], "samedi est déjà posé")
    }

    /// « Mêmes horaires que la semaine dernière » : le taf décalé, sans ce qui est déjà posé.
    func testSameWeek() {
        let cal: Calendar = TestCalendar.paris
        func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2027, 1, day, hour, 0) }
        let now: Date = at(12, 10)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(4, 9), end: at(4, 13)), ShiftFact(start: at(7, 14), end: at(7, 20)), ShiftFact(start: at(9, 10), end: at(9, 18))]
        func read(_ line: String) -> [DateInterval]? {
            guard case .slots(let slots)? = QuickWish.read(line, categories: [], facts: facts, isRunning: false, now: now, calendar: cal) else { return nil }
            return slots
        }
        // Lundi est passé : il reste jeudi et samedi.
        let left: [DateInterval] = [DateInterval(start: at(14, 14), end: at(14, 20)), DateInterval(start: at(16, 10), end: at(16, 18))]
        XCTAssertEqual(read("mêmes horaires que la semaine dernière"), left)
        XCTAssertEqual(read("samedi pareil que la semaine dernière"), [left[1]])
        facts.shifts += [ShiftFact(start: at(14, 14), end: at(14, 20)), ShiftFact(start: at(16, 10), end: at(16, 18))]
        XCTAssertEqual(read("copie la semaine dernière")?.count, 3)
        XCTAssertEqual(read("la semaine prochaine pareil que celle-ci")?.map { $0.start }, [at(21, 14), at(23, 10)])
        // L'import relit exactement les mêmes créneaux.
        // Dit mercredi soir, une fois tout passé : la semaine d'après, et l'import reçoit ces jours-là.
        let evening: Date = makeDate(cal, 2027, 1, 13, 20, 0)
        let list: String = "taf lundi mardi mercredi 9h 17h sauf mardi"
        let next: [DateInterval] = QuickWish.hours(list, now: evening, calendar: cal) ?? []
        XCTAssertEqual(next.map { cal.component(.day, from: $0.start) }, [18, 20])
        XCTAssertEqual(QuickWish.message(list, slots: next, now: evening, calendar: cal), "18/01/2027 09:00 - 17:00\n20/01/2027 09:00 - 17:00")
        XCTAssertNil(QuickWish.hours("mercredi 9h 17h", now: evening, calendar: cal), "un seul jour passé : une session qu'on cherche")
        XCTAssertEqual(QuickWish.hours(QuickWish.message("copie la semaine dernière", slots: left, calendar: cal), now: now, calendar: cal), left)
        XCTAssertNil(read("la semaine dernière"))
        XCTAssertNil(QuickWish.hours("mardi dernier 9h-13h", now: now, calendar: cal))
    }

    func testHoursBecomeSlotsToReview() {
        XCTAssertEqual(read("samedi 14h 18h"), .slots([slot(21, 14, 18)]))
        XCTAssertEqual(read("demain 9h-12h"), .slots([slot(19, 9, 12)]))
        XCTAssertEqual(read("je bosse samedi 10h 18h"), .slots([slot(21, 10, 18)]))
        XCTAssertEqual(QuickWish.title([slot(21, 14, 18)], calendar: cal), "Samedi 21 novembre, 14:00 à 18:00")
        XCTAssertEqual(QuickWish.title([slot(21, 14, 18), slot(22, 9, 12)], calendar: cal), "2 créneaux, 7 h")
    }

    func testSiriReadsTheHoursBackBeforeAdding() throws {
        let now: Date = makeDate(cal, 2026, 11, 18, 12, 0)
        for said in ["samedi de 14h à 18h", "samedi de 14 heures à 18 heures", "samedi 14h 18h"] {
            XCTAssertEqual(QuickWish.hours(said, now: now, calendar: cal), [slot(21, 14, 18)], said)
        }
        XCTAssertNil(QuickWish.hours("bonjour", now: now, calendar: cal))
        XCTAssertEqual(IntentDialogs.askShifts([slot(21, 14, 18)], clash: nil, calendar: cal), "Samedi 21 novembre, 14:00 à 18:00. Je l'ajoute ?")
        let lesson: ShiftFact = ShiftFact(start: slot(21, 15, 16).start, end: slot(21, 15, 16).end, activity: .education)
        XCTAssertEqual(IntentDialogs.askShifts([slot(21, 14, 18), slot(22, 9, 12)], clash: lesson, calendar: cal), "2 créneaux, 7 h. Tu as déjà cours à 15:00. Je les ajoute ?")
        XCTAssertEqual(IntentDialogs.shiftsAdded(1), "C'est au planning.")
    }

    func testASlotAlreadyPlannedIsRecognised() {
        let saturday: ShiftFact = ShiftFact(start: slot(21, 14, 18).start, end: slot(21, 14, 18).end)
        XCTAssertTrue(QuickWish.isPlanned([slot(21, 14, 18)], shifts: [saturday]))
        XCTAssertFalse(QuickWish.isPlanned([slot(21, 14, 18), slot(22, 9, 12)], shifts: [saturday]))
        XCTAssertFalse(QuickWish.isPlanned([slot(21, 14, 17)], shifts: [saturday]))
    }

    func testAHomeworkIsNotedFromTheSearch() {
        let thursday: Date = makeDate(cal, 2026, 11, 19, 0, 0)
        XCTAssertEqual(read("maths ex 12 pour jeudi"), .homework(subject: "Maths", text: "ex 12", due: thursday))
        XCTAssertEqual(read("Anglais apprendre le vocabulaire"), .homework(subject: "Anglais", text: "apprendre le vocabulaire", due: nil))
        XCTAssertEqual(read("lire le texte de philo pour demain"), .homework(subject: "Philo", text: "lire le texte de philo", due: thursday))
        for other in ["maths", "maths demain", "j'ai quoi à rendre en maths ?", "devoirs", "révision", "samedi 14h 18h", "fiche de paie"] {
            if case .homework = read(other) { XCTFail(other) }
        }
    }

    func testABigDayIsNotedFromTheSearch() {
        XCTAssertEqual(read("concert de Zoé le 12 mars"), .bigDay(name: "Concert de Zoé", date: makeDate(cal, 2027, 3, 12, 0, 0)))
        XCTAssertEqual(read("permis 14/12"), .bigDay(name: "Permis", date: makeDate(cal, 2026, 12, 14, 0, 0)))
        for other in ["12 mars", "concert 40/12", "concert", "le 30 février anniversaire", "concert 12 mars 20h", "réunion le 12 mars"] {
            if case .bigDay = read(other) { XCTFail(other) }
        }
    }

    func testAnExpenseNeedsAnAmountAndItsWord() {
        XCTAssertEqual(read("fond d’écran"), .wallpaper)
        XCTAssertEqual(read("pourboire 14"), .tip(cents: 1400))
        XCTAssertEqual(read("14,50 € de pourboires"), .tip(cents: 1450))
        XCTAssertEqual(read("frais 12"), .expense(cents: 1200, category: nil))
        XCTAssertEqual(read("Repas 8,50"), .expense(cents: 850, category: "Repas"))
        XCTAssertEqual(read("3€ parking"), .expense(cents: 300, category: "Parking"))
        XCTAssertEqual(read("frais matériel 20 euros"), .expense(cents: 2000, category: "Matériel"))
        XCTAssertNil(read("repas"))
        XCTAssertNil(read("12"))
        XCTAssertNil(read("frais 12 13"))
        XCTAssertNil(read("frais 0"))
    }

    func testAPriceAloneAsksForItsHours() {
        XCTAssertEqual(read("120 €"), .price(cents: 12_000))
        XCTAssertEqual(read("89,90€"), .price(cents: 8_990))
        XCTAssertEqual(read("c'est combien d'heures 120 euros ?"), .price(cents: 12_000))
        XCTAssertNil(read("120"))
        XCTAssertEqual(read("frais 12 €"), .expense(cents: 1_200, category: nil))
    }

    func testSettingsAnswerToTheirWholeName() {
        XCTAssertEqual(read("sombre"), .theme(.dark))
        XCTAssertEqual(read("Mode clair"), .theme(.light))
        XCTAssertEqual(read("noir pur"), .theme(.amoled))
        XCTAssertEqual(read("thème auto"), .theme(.auto))
        XCTAssertEqual(read("masquer les montants"), .amounts)
        XCTAssertNil(read("nuit"))
        XCTAssertNil(read("nuit courte"))
        XCTAssertNil(read("auto"))
    }

    func testStartAndStopFollowTheSession() {
        XCTAssertEqual(read("démarrer"), .start)
        XCTAssertNil(read("démarrer", isRunning: true))
        XCTAssertEqual(read("j'ai fini", isRunning: true), .stop)
        for line in ["je me casse", "jme casse", "je me tire", "je file"] {
            XCTAssertEqual(read(line, isRunning: true), .stop, line)
            XCTAssertNil(read(line, isRunning: false), line)
        }
        XCTAssertNil(read("j\u{2019}ai fini"))
    }

    func testOrdinarySearchesStaySearches() {
        for text in ["", "p", "paie", "supérette", "18", "novembre 2026", "semaine 47", "congés", "smic 2026", "42"] { XCTAssertNil(read(text), text) }
    }
}
