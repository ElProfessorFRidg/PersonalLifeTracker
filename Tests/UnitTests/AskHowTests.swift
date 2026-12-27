import XCTest
@testable import PersonalLifeTracker

/// « Comment je note… ? » : la phrase donnée doit vraiment marcher. Mercredi 13 janvier 2027, 11 h.
final class AskHowTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 11, 0) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 12, trialEnd: nil, employerID: UUID(), employerName: "Supérette", placeIDs: [])]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 13, 0), end: makeDate(cal, 2027, 1, 12, 17, 0))]
        return facts
    }

    private func ask(_ line: String) -> AskAnswer {
        return AskRules.answer(line, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testEveryExampleIsUnderstood() {
        let extra: [String] = ["mets 20 € de côté", "14 en maths", "j'arrive"]
        for example in AskHow.recipes.map({ $0.example }) + extra {
            let reading: AskReading = AskReading.read(example, facts: facts, categories: ["Repas"], subjects: ["Maths"], noted: NotedThings(), now: now, calendar: cal)
            XCTAssertNotEqual(reading, .question, example)
        }
    }

    func testEveryScreenExists() {
        let known: Set<String> = Set(ModuleRegistry.all.map { $0.id })
        XCTAssertEqual(AskHow.recipes.map { $0.moduleID }.filter { !known.contains($0) }, [])
    }

    func testTheRightSentence() {
        for (line, example) in [("Comment je note une dépense ?", "12 € kebab"), ("comment j'ajoute un rappel", "rappelle-moi d'appeler Léa demain 14h"), ("comment je corrige une heure ?", "hier j'ai fini à 18h"),
                                ("comment j'échange mon créneau ?", "j'échange samedi contre dimanche"), ("comment je note mes heures ?", "hier 14h-18h"), ("comment je note mes notes ?", "14 en maths"),
                                ("comment je mets de l'argent de côté ?", "mets 20 € de côté"), ("comment faire pour noter une pause", "30 min de pause hier")] {
            XCTAssertEqual(ask(line).example, example, line)
            XCTAssertEqual(ask(line).text, "Écris « \(example) ».", line)
        }
    }

    func testOtherHowsKeepTheirAnswer() {
        for line in ["comment je lis ma fiche de paie", "comment je démissionne ?", "comment je change mon prénom", "comment je pose un congé ?", "comment je supprime une session ?", "comment je préviens mon chef ?"] {
            XCTAssertNil(ask(line).example, line)
            XCTAssertTrue(ask(line).understood, line)
        }
        for line in ["comment s'appelle mon chef ?", "Qui est mon chef ?", "c'est qui ma manager"] {
            XCTAssertEqual(ask(line).moduleID, "work_contacts", line)
            XCTAssertEqual(ask(line).example, "mon chef s'appelle Karim", line)
        }
    }

    func testWhereIsIt() {
        for (line, id) in [("où je note mes pourboires ?", "tips"), ("où est l'emploi du temps ?", "school_timetable"), ("montre-moi mon récap", "recaps"), ("où je vois les stats ?", "recaps"), ("où sont mes notes ?", "notes"),
                           ("où je peux noter une dépense", "expenses")] {
            XCTAssertEqual(ask(line).moduleID, id, line)
        }
        XCTAssertEqual(ask("où je change mon adresse ?").page, .places)
        XCTAssertEqual(ask("où je mets mon contrat ?").page, .employment)
        XCTAssertTrue(ask("où je bosse demain ?").text.hasPrefix("Rien de prévu en taf"))
        for line in ["où est mon téléphone", "ouvre la porte", "où est ma mère"] { XCTAssertFalse(ask(line).understood, line) }
    }
}
