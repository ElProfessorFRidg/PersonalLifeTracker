import XCTest
@testable import PersonalLifeTracker

/// Deux jobs, un apprenti, un intérimaire : leurs questions et ce qu'ils notent.
final class AskOtherJobsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 12, 30) }

    /// Les mêmes créneaux chaque semaine, faits avant maintenant, prévus après, jusqu'à la semaine prochaine.
    private func weekly(_ rows: [(day: Int, from: Double, to: Double, place: PlaceFact)]) -> AppFacts {
        var facts: AppFacts = AppFacts()
        for week in -1...16 {
            for row in rows {
                guard let day = calendar.date(byAdding: .day, value: row.day - week * 7, to: makeDate(calendar, 2027, 1, 4, 0, 0)) else { continue }
                let kind: ActivityType = row.place.type == .cours ? .education : .work
                let start: Date = day.addingTimeInterval(row.from * 3_600)
                let end: Date = day.addingTimeInterval(row.to * 3_600)
                if end < now {
                    facts.sessions.append(SessionFact(activity: kind, start: start, end: end, placeID: row.place.id))
                } else {
                    facts.shifts.append(ShiftFact(start: start, end: end, activity: kind, placeID: row.place.id))
                }
            }
        }
        facts.sessions.sort { $0.start < $1.start }
        facts.shifts.sort { $0.start < $1.start }
        return facts
    }

    private var two: AppFacts {
        let shop: PlaceFact = PlaceFact(id: UUID(), name: "Supérette", type: .taf, latitude: 48, longitude: 2)
        let bar: PlaceFact = PlaceFact(id: UUID(), name: "Le Zinc", type: .taf, latitude: 48.1, longitude: 2)
        var facts: AppFacts = weekly([(0, 9, 14, shop), (1, 9, 14, shop), (3, 9, 14, shop), (4, 19, 24, bar), (5, 19, 24, bar)])
        facts.places = [shop, bar]
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 3, 1, 0, 0), weeklyHours: 20, hourlyGross: 12.8, employerID: shop.id, employerName: "Supérette", placeIDs: [shop.id]),
                           ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 10, 1, 0, 0), weeklyHours: 10, hourlyGross: 14, employerID: bar.id, employerName: "Le Zinc", placeIDs: [bar.id])]
        return facts
    }

    private var apprentice: AppFacts {
        let garage: PlaceFact = PlaceFact(id: UUID(), name: "Garage Martin", type: .taf, latitude: 48, longitude: 2)
        let school: PlaceFact = PlaceFact(id: UUID(), name: "CFA", type: .cours, latitude: 48.2, longitude: 2)
        var facts: AppFacts = weekly([(0, 8, 16, school), (1, 8, 16, school), (2, 8, 17, garage), (3, 8, 17, garage), (4, 8, 17, garage)])
        facts.places = [garage, school]
        facts.contracts = [ContractFact(kind: .apprentissage, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: makeDate(calendar, 2028, 8, 31, 0, 0), weeklyHours: 35, hourlyGross: 5.4, placeIDs: [garage.id])]
        return facts
    }

    private var temp: AppFacts {
        let store: PlaceFact = PlaceFact(id: UUID(), name: "Entrepôt", type: .taf, latitude: 48, longitude: 2)
        var facts: AppFacts = AppFacts()
        facts.places = [store]
        facts.contracts = [ContractFact(kind: .interim, start: makeDate(calendar, 2027, 1, 4, 0, 0), end: makeDate(calendar, 2027, 1, 15, 0, 0), weeklyHours: 35, hourlyGross: 12.6, placeIDs: [store.id])]
        for day in 4...8 {
            let start: Date = makeDate(calendar, 2027, 1, day, 6, 0)
            let end: Date = makeDate(calendar, 2027, 1, day, 13, 0)
            if end < now { facts.sessions.append(SessionFact(activity: .work, start: start, end: end, placeID: store.id)) } else { facts.shifts.append(ShiftFact(start: start, end: end, activity: .work, placeID: store.id)) }
        }
        return facts
    }

    private func ask(_ question: String, _ facts: AppFacts) -> String {
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (amount: Double) -> String in String(format: "%.2f €", amount) }.text
    }

    private func told(_ line: String, _ facts: AppFacts) -> VoiceChange? {
        guard case .change(let change)? = AskReading.correction(line, facts: facts, now: now, calendar: calendar) else { return nil }
        return change
    }

    func testTwoJobs() {
        XCTAssertEqual(ask("je gagne plus où", two), "Supérette : 12.80 € brut de l'heure.\nLe Zinc : 14.00 € brut de l'heure.")
        XCTAssertEqual(ask("je dépasse 48h ?", two), "Non, 25 h cette semaine.")
        XCTAssertEqual(ask("je veux arrêter la supérette", two), ask("je démissionne de la supérette", two))
        XCTAssertFalse(ask("je veux arrêter la supérette", two).contains("compris"))
    }

    /// Une session ajoutée à la main garde le lieu dit : sans lui, elle n'aurait pas de taux.
    func testTheNamedPlaceIsKept() {
        let facts: AppFacts = two
        let bar: UUID? = facts.places.last?.id
        let added: VoiceChange? = told("j'ai bossé dimanche de 10h à 14h au Zinc", facts)
        XCTAssertEqual(added?.placeID, bar)
        XCTAssertEqual(added?.summary, "J'ajoute une session de taf le dimanche 3 janvier, de 10:00 à 14:00, Le Zinc ?")
        XCTAssertNil(told("j'ai bossé dimanche de 10h à 14h", facts)?.placeID)
        XCTAssertEqual(told("samedi au Zinc j'ai fini à 23h30", facts)?.summary, "Je mets la fin de ta session de taf du samedi 2 janvier à 23:30 ?")
    }

    func testAShiftAtANamedPlaceIsRead() {
        guard case .slots(let slots)? = QuickWish.read("dimanche 18h 23h au Zinc", categories: [], facts: two, isRunning: false, now: now, calendar: calendar) else { return XCTFail("rien") }
        XCTAssertEqual(slots.map { $0.start }, [makeDate(calendar, 2027, 1, 10, 18, 0)])
        XCTAssertEqual(AskJobs.said("dimanche 18h 23h au Zinc", facts: two), "dimanche 18h 23h chez Zinc")
        XCTAssertEqual(AskJobs.said("dimanche 18h 23h", facts: two), "dimanche 18h 23h")
    }

    func testApprenticeDays() {
        XCTAssertEqual(ask("je suis au cfa quand", apprentice), "Lundi 11 janvier, de 08:00 à 16:00.")
        XCTAssertEqual(ask("je suis au cfa la semaine prochaine", apprentice), "Lundi 11 janvier et mardi 12 janvier.")
        XCTAssertEqual(ask("je suis en entreprise demain ?", apprentice), "Oui, de 08:00 à 17:00.")
        XCTAssertEqual(ask("je suis au cfa demain ?", apprentice), "Non, taf de 08:00 à 17:00.")
        XCTAssertEqual(ask("mon prochain jour au garage", apprentice), "Demain, de 08:00 à 17:00.")
        XCTAssertTrue(ask("combien d'heures de cfa ce mois-ci", apprentice).hasPrefix("16 h de cours"), ask("combien d'heures de cfa ce mois-ci", apprentice))
    }

    func testApprenticeRights() {
        XCTAssertTrue(ask("mon patron peut me faire bosser un jour de cfa", apprentice).hasPrefix("Non"))
        XCTAssertTrue(ask("le CFA c'est du temps de travail ?", apprentice).hasPrefix("Oui"))
        XCTAssertTrue(ask("je passe à 21 ans mon salaire augmente", apprentice).hasPrefix("Oui, le 1er du mois"))
        XCTAssertTrue(ask("je passe à 20 ans mon salaire augmente", apprentice).hasPrefix("Pas à 20 ans"))
        XCTAssertTrue(ask("j'ai raté un jour de cfa", apprentice).hasPrefix("Préviens"))
        XCTAssertTrue(ask("carte étudiant des métiers", apprentice).hasPrefix("C'est ton CFA"))
        XCTAssertTrue(ask("je veux changer de patron", apprentice).contains("45 premiers jours"))
    }

    func testTempWork() {
        // 35 h à 12,60 €, plus 10 % et 10 %.
        XCTAssertTrue(ask("combien j'aurai à la fin de la mission", temp).contains("533,61"), ask("combien j'aurai à la fin de la mission", temp))
        XCTAssertTrue(ask("j'ai droit au même salaire que les autres", temp).hasPrefix("Oui"))
        XCTAssertTrue(ask("rompre ma mission", temp).hasPrefix("Seulement pendant l'essai"))
        XCTAssertEqual(ask("combien de missions j'ai fait", temp), "1 mission notée.")
        XCTAssertTrue(ask("ma mission est renouvelée", temp).hasPrefix("Jusqu'à quand"))
        guard case .contractEnd(let end)? = QuickWish.read("ma mission est prolongée jusqu'au 29 janvier", categories: [], facts: temp, isRunning: false, now: now, calendar: calendar) else { return XCTFail("rien") }
        XCTAssertEqual(end, makeDate(calendar, 2027, 1, 29, 0, 0))
    }
}
