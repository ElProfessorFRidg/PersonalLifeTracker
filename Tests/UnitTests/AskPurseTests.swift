import XCTest
@testable import PersonalLifeTracker

/// Le chiffre plutôt que « c'est là » : trajet, épargne, frais, jour qui paie le mieux.
final class AskPurseTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 13, 18, 0) }

    private func ask(_ text: String, _ purse: Purse = Purse(), facts: AppFacts = AppFacts()) -> AskAnswer {
        return AskRules.answer(text, facts: facts, now: now, calendar: calendar, purse: purse, money: { (value: Double) -> String in value.rounded() == value ? "\(Int(value)) €" : String(format: "%.2f €", value).replacingOccurrences(of: ".", with: ",") })
    }

    private func work(_ day: Int, _ hours: Int, month: Int = 1) -> SessionFact {
        return SessionFact(activity: .work, start: makeDate(calendar, 2027, month, day, 9, 0), end: makeDate(calendar, 2027, month, day, 9 + hours, 0), placeID: nil)
    }

    func testTheTripHasAPrice() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(5, 4), work(9, 4)]
        let car: Purse = Purse(travel: ArgentTravelData(mode: .car, oneWayKm: 10, costPerKm: 0.5))
        XCTAssertEqual(ask("Combien me coûte mon trajet ?", car, facts: facts).text, "10 € l'aller-retour. 20 € ce mois-ci, pour 2 jours.")
        XCTAssertEqual(ask("Combien coûte mon trajet ?", Purse(travel: ArgentTravelData(mode: .transit, passCents: 8_800, refundCents: 4_400))).text, "44 € par mois.")
        XCTAssertEqual(ask("Combien me coûte mon trajet ?").moduleID, "travel_cost")
    }

    func testSavingsSayTheAmountAndTheDate() {
        let moto: ArgentGoal = ArgentGoal(name: "Moto", targetCents: 80_000, savedCents: 32_000, monthlyCents: 16_000)
        XCTAssertEqual(ask("Combien j'ai mis de côté ?", Purse(goals: [moto])).text, "320 € sur 800 € pour Moto.")
        XCTAssertEqual(ask("Quand j'aurai assez pour ma moto ?", Purse(goals: [moto])).text, "Avril 2027, à 160 € par mois.")
        XCTAssertEqual(ask("Quand j'aurai assez pour mon vélo ?", Purse(goals: [moto])).text, ask("Quand j'aurai assez pour mon vélo ?").text)
        XCTAssertEqual(ask("Combien j'ai mis de côté ?", Purse(goals: [moto, ArgentGoal(name: "Voyage", targetCents: 50_000, savedCents: 8_000)])).text, "400 € en tout.")
    }

    func testSpendingIsCounted() {
        let list: [ArgentExpense] = [ArgentExpense(date: makeDate(calendar, 2027, 1, 4, 12, 0), cents: 900, category: "Repas"), ArgentExpense(date: makeDate(calendar, 2027, 1, 8, 12, 0), cents: 1_100, category: "Repas"),
                                     ArgentExpense(date: makeDate(calendar, 2027, 1, 9, 12, 0), cents: 500, category: "Parking"), ArgentExpense(date: makeDate(calendar, 2026, 12, 9, 12, 0), cents: 700, category: "Repas")]
        XCTAssertEqual(ask("Combien j'ai dépensé ce mois-ci ?", Purse(expenses: list)).text, "25 € ce mois-ci.")
        XCTAssertEqual(ask("Combien j'ai dépensé en repas ?", Purse(expenses: list)).text, "20 € en repas ce mois-ci.")
        XCTAssertEqual(ask("Combien j'ai dépensé le mois dernier ?", Purse(expenses: list)).basis, "1 frais noté.")
    }

    func testTimeBeforeWork() {
        var facts: AppFacts = AppFacts()
        XCTAssertEqual(ask("J'ai le temps de manger avant le taf ?", facts: facts).text, "Oui, rien de prévu en taf.")
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 14, 9, 0), end: makeDate(calendar, 2027, 1, 14, 12, 0), activity: .work)]
        XCTAssertEqual(ask("J'ai le temps de manger avant le taf ?", facts: facts).text, "Large. Tu reprends jeudi 14 janvier à 09:00.")
        XCTAssertEqual(ask("combien j'ai dépensé en bouffe").moduleID, "expenses")
        XCTAssertEqual(ask("j'ai mis combien de côté").moduleID, "savings")
        XCTAssertEqual(ask("combien me coûte le bus").moduleID, "travel_cost")
        XCTAssertEqual(ask("quand est-ce que je peux voir Léa ?").moduleID, "meet_up")
        XCTAssertEqual(ask("quel jour férié arrive").understood, true)
        XCTAssertNil(QuickWish.read("j'ai le temps d'aller à la salle ce soir", categories: ["Repas"], isRunning: false, now: now, calendar: calendar))
        XCTAssertEqual(ask("jreprends quand", facts: facts).text, "Jeudi 14 janvier à 09:00.")
        facts.shifts.append(ShiftFact(start: makeDate(calendar, 2027, 1, 13, 19, 30), end: makeDate(calendar, 2027, 1, 13, 22, 0), activity: .work))
        XCTAssertEqual(ask("J'ai le temps de manger avant le taf ?", facts: facts).text, "Tu commences à 19:30, dans 1 h 30.")
    }

    func testTheLongestAndTheBusiest() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(5, 4), work(9, 8)]
        func shift(_ day: Int, _ start: Int, _ end: Int) -> ShiftFact { return ShiftFact(start: makeDate(calendar, 2027, 1, day, start, 0), end: makeDate(calendar, 2027, 1, day, end, 0), activity: .work) }
        facts.shifts = [shift(16, 14, 18), shift(19, 9, 12), shift(19, 13, 18), shift(20, 9, 12)]
        XCTAssertEqual(ask("C'est quoi mon plus long shift ?", facts: facts).text, "8 h, le samedi 9 janvier.")
        XCTAssertEqual(ask("C'est quand ma prochaine journée longue ?", facts: facts).text, "Mardi 19 janvier, 8 h.")
        XCTAssertTrue(ask("Je bosse combien d'heures d'affilée samedi ?", facts: facts).text.hasPrefix("4 h, "))
        XCTAssertEqual(ask("Quelle semaine je bosse le plus ?", facts: facts).text, "Celle du lundi 18 janvier : 11 h.")
    }

    func testTheDayThatPaysMost() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [work(5, 4), work(9, 8), work(12, 4), work(2, 6)]
        XCTAssertNotEqual(ask("Quel jour je gagne le plus ?", facts: facts).moduleID, "self_compare", "sans taux, pas de montant")
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 12, trialEnd: nil, employerID: nil, employerName: nil, placeIDs: [])]
        XCTAssertEqual(ask("Quel jour je gagne le plus ?", facts: facts).text, "Le samedi : environ 84 € brut.")
        XCTAssertEqual(ask("Quel jour j'ai le plus bossé ?", facts: facts).text, "Samedi 9 janvier, 8 h.")
    }
}
