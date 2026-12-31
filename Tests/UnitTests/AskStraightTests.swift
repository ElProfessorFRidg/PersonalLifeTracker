import XCTest
@testable import PersonalLifeTracker

/// La fin du contrat, la pause du jour, deux choses à la même heure. Mercredi 13 janvier 2027, midi.
final class AskStraightTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func at(_ month: Int, _ day: Int, _ hour: Int) -> Date { return makeDate(calendar, 2027, month, day, hour, 0) }

    private func ask(_ question: String, ends: Date? = nil, today: Bool = false) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 11, 1, 0, 0), end: ends, weeklyHours: 10, hourlyGross: 12)]
        facts.shifts = [ShiftFact(start: at(1, 16, 14), end: at(1, 16, 18), activity: .work), ShiftFact(start: at(1, 19, 14), end: at(1, 19, 18), activity: .work),
                        ShiftFact(start: at(1, 19, 16), end: at(1, 19, 17), activity: .education), ShiftFact(start: at(1, 16, 8), end: at(1, 16, 10), activity: .education)]
        if today { facts.shifts.append(ShiftFact(start: at(1, 13, 11), end: at(1, 13, 20), activity: .work)) }
        facts.sessions = [SessionFact(activity: .work, start: at(1, 12, 9), end: at(1, 12, 17), unpaid: [BreakInterval(start: at(1, 12, 12), end: at(1, 12, 13))])]
        return AskRules.answer(question, facts: facts, now: at(1, 13, 12), calendar: calendar) { (value: Double) -> String in "\(Int(value.rounded())) €" }
    }

    func testUntilTheEndOfTheContract() {
        XCTAssertEqual(ask("combien d'heures il me reste avant la fin du contrat").text, "Ton contrat n'a pas de fin notée.")
        XCTAssertEqual(ask("il reste combien d'heures avant la fin du contrat", ends: at(1, 31, 0)).text, "2 semaines, et 8 h de taf notées.")
        XCTAssertEqual(ask("combien de jours avant la fin de mon cdd", ends: at(1, 15, 0)).text, "2 jours, jusqu'au vendredi 15 janvier.")
    }

    func testBreaks() {
        XCTAssertEqual(ask("quand est-ce que je peux prendre ma pause", today: true).text, "Aujourd'hui, avant 17:00.")
        XCTAssertEqual(ask("à quelle heure j'ai pris ma pause hier").text, "Hier, de 12:00 à 13:00.")
        XCTAssertEqual(ask("j'ai droit à combien de pause pour 6h").text, "20 minutes au moins, dès 6 h de taf.")
    }

    func testTwoThingsAtOnce() {
        XCTAssertEqual(ask("j'ai cours et taf en même temps mardi ?").text, "Oui, mardi 19 janvier de 16:00 à 17:00.")
        XCTAssertEqual(ask("j'ai cours et taf en même temps samedi ?").text, "Non, rien ne se chevauche samedi 16 janvier.")
    }

    func testPayQuestions() {
        XCTAssertEqual(ask("c'est normal que je sois payé le 10").text, "Oui, tant que c'est la même date chaque mois.")
        XCTAssertEqual(ask("ils ont pas le droit de me payer le 15").text, "Si, tant que c'est la même date chaque mois.")
        XCTAssertEqual(ask("ils m'ont enlevé une heure sur ma paie").message, .pay)
        XCTAssertEqual(ask("je gagne combien par heure en vrai avec les trajets").moduleID, "true_hourly_rate")
        XCTAssertEqual(ask("je peux m'acheter des baskets à 120").text.hasPrefix("120 €, c'est"), true)
    }

    func testElsewhere() {
        XCTAssertEqual(ask("je peux travailler dans un autre magasin en même temps").moduleID, "age_rules")
        XCTAssertEqual(ask("j'arrive à quelle heure chez moi ce soir", today: true).text, "Tu finis à 20:00, puis le trajet.")
        XCTAssertEqual(ask("le wifi de la salle de pause c'est quoi").moduleID, "place_memos")
    }

    /// Une année ou un mois nommé : on ne répond pas sur un autre.
    func testANamedYearIsKept() {
        XCTAssertEqual(ask("c'est quoi mon premier jour de taf en 2027").text, "Mardi 12 janvier, à 09:00.")
        XCTAssertEqual(ask("mon premier jour").text, "Dimanche 1er novembre, il y a 2 mois.")
        XCTAssertEqual(ask("mon meilleur mois de 2026").text, "J'ai aucune heure de taf notée en 2026.")
        XCTAssertEqual(ask("mon meilleur mois").text, "7 h en janvier 2027.")
        XCTAssertEqual(ask("quel mois j'ai le plus gagné en 2026").text, "J'ai aucune heure de taf notée en 2026.")
    }

    func testHolidayPayMeetingsAndBalance() {
        let law: AskAnswer = ask("le 1er janvier c'est payé double")
        XCTAssertEqual(law.text, "La loi ne double que le 1er mai. Les autres, c'est ta convention.")
        XCTAssertNotNil(law.source)
        XCTAssertEqual(ask("c'est majoré le 11 novembre").text, law.text)
        XCTAssertEqual(ask("j'ai combien de jours de congés à poser").moduleID, "leave")
        XCTAssertEqual(ask("c'est quand les prochaines vacances").moduleID, "school_calendar")
        XCTAssertTrue(ask("quel jour je peux voir mes potes cette semaine").text.contains("13 janvier"))
    }

    func testTheLatestDayAndTheRestBetween() {
        XCTAssertEqual(ask("je finis tard quel jour", today: true).text, "Samedi 16 janvier : tu finis à 18:00.")
        XCTAssertEqual(ask("je commence tôt quel jour").text, "Samedi 16 janvier : tu commences à 14:00.")
        XCTAssertEqual(ask("combien d'heures entre samedi et mardi").text, "68 h de repos, de 18:00 à 14:00.")
    }

    func testPapersRaiseAndYear() {
        XCTAssertEqual(ask("comment je lis ma fiche de paie").moduleID, "payslip_check")
        XCTAssertEqual(ask("j'ai fini mon contrat je fais quoi").moduleID, "leaving_job")
        XCTAssertNotNil(ask("j'ai fini mon contrat je fais quoi").source)
        XCTAssertEqual(ask("combien de jours pour prévenir un changement").moduleID, "notice_check")
        XCTAssertEqual(ask("je veux changer d'horaires").moduleID, "availability_planner")
        XCTAssertTrue(ask("comment je demande une augmentation").text.contains("SMIC"))
        XCTAssertEqual(ask("c'est quoi mon salaire annuel").text, "Environ 6240 € brut.")
        XCTAssertEqual(ask("prime de fin de cdd combien", ends: at(1, 31, 0)).moduleID, "leaving_job")
    }

    func testFreeWeekendsAndSmallOnes() {
        // Janvier 2027 : cinq samedis, celui du 16 travaillé.
        XCTAssertEqual(ask("j'ai combien de week-ends libres ce mois-ci").text, "4 sur 5 ce mois-ci.")
        XCTAssertEqual(ask("quel mois j'ai le plus bossé").text, ask("mon meilleur mois").text)
        XCTAssertEqual(ask("c'est quoi mon solde de congés").moduleID, "leave")
        XCTAssertEqual(ask("combien de km je fais par semaine").moduleID, "travel_cost")
        XCTAssertEqual(ask("est-ce que je dors assez").moduleID, "short_night")
        XCTAssertEqual(ask("j'ai oublié ma pause").moduleID, "breaks")
        XCTAssertEqual(ask("mon dernier jour de taf avant les vacances").moduleID, "school_calendar")
    }

    /// Le message « j'ai pas compris » cite tes prochains créneaux : ils doivent sortir.
    func testTheNextShiftsAreListed() {
        for text in ["c'est quoi mes prochains créneaux", "mes prochains shifts", "c'est quoi mes prochains jours de taf"] {
            XCTAssertEqual(ask(text).text, "Samedi 16 janvier : de 14:00 à 18:00\nMardi 19 janvier : de 14:00 à 18:00", text)
        }
        XCTAssertEqual(ask("mes 1 prochains créneaux").basis, "Et 1 après.")
        XCTAssertEqual(ask("salut ça va ?").text, ask("ça va").text)
    }

    func testFastTypingReadsTheSame() {
        for (fast, clean) in [("jfini a kel h samedi", "je finis à quelle heure samedi"), ("jbosse dm1 ?", "je bosse demain ?"), ("jsuis en repo kan", "je suis en repos quand"),
                              ("jai droi a une pose", "j'ai droit à une pause"), ("jsuis malad jfai koi", "je suis malade je fais quoi"), ("g oublier de pointer hier", "j'ai oublié de pointer hier"),
                              ("cest koi mes prochain creno", "c'est quoi mon prochain créneau")] {
            XCTAssertEqual(ask(fast).text, ask(clean).text, fast)
        }
    }
}
