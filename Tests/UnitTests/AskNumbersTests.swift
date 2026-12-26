import XCTest
@testable import PersonalLifeTracker

/// Demande-moi : comparer, compter, retrouver un record. Un mardi 10 h, six mois de vendredis soir et de samedis derrière toi.
final class AskNumbersTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return at(12, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 18), end: at(12, 22)), ShiftFact(start: at(14, 9), end: at(14, 17)), ShiftFact(start: at(16, 10), end: at(16, 19))]
        for week in 1..<30 {
            for (day, from, to) in [(9, 10, 18), (8, 17, 22)] {
                guard let start = cal.date(byAdding: .day, value: -7 * week, to: at(day, from)), let end = cal.date(byAdding: .day, value: -7 * week, to: at(day, to)) else { continue }
                facts.sessions.append(SessionFact(activity: .work, start: start, end: end))
            }
        }
        facts.sessions += [SessionFact(activity: .work, start: at(9, 10), end: at(9, 19)), SessionFact(activity: .work, start: at(11, 14), end: at(11, 20))]
        facts.contracts = [ContractFact(kind: .cdd, start: makeDate(cal, 2026, 5, 1, 0, 0), end: makeDate(cal, 2027, 6, 30, 0, 0), weeklyHours: 12, hourlyGross: 12)]
        return facts
    }

    private func ask(_ text: String) -> AskAnswer {
        return AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testComparesAtTheSamePoint() {
        XCTAssertEqual(ask("j'ai plus bossé que la semaine dernière ?").text, "Plus : 6 h, contre rien la semaine dernière au même moment.")
        XCTAssertEqual(ask("compare avec le mois dernier").text, "Plus : 28 h, contre 18 h le mois dernier au même moment.")
        XCTAssertEqual(ask("je gagne plus que le mois dernier ?").text, "Plus : 336 € brut, contre 216 € brut le mois dernier au même moment.")
        XCTAssertEqual(ask("et la semaine dernière ?").text, "9 h de taf la semaine dernière.")
    }

    func testRecords() {
        XCTAssertEqual(ask("ma plus grosse semaine ?").text, "13 h, la semaine du lundi 28 décembre 2026.")
        XCTAssertEqual(ask("ma plus longue journée ?").text, "9 h, le samedi 9 janvier.")
        XCTAssertEqual(ask("combien de fois j'ai fini après 21h ?").text, "12 fois en trois mois, sur 26 sessions.")
        XCTAssertTrue(ask("combien d'heures j'ai fait en tout ?").text.contains("de taf depuis le"))
    }

    /// Une semaine en jours, un mois en semaines, une année en mois ; un seul jour rempli ne se dessine pas.
    func testAnswersAreDrawn() {
        let month: [AskBar] = ask("combien j'ai bossé en décembre ?").bars
        XCTAssertEqual(month.map { $0.label }, ["1/12", "7/12", "14/12", "21/12", "28/12"])
        XCTAssertEqual(month.reduce(0) { $0 + $1.value }, 52 * 60)
        XCTAssertEqual(month.filter { $0.isMain }.count, 1)
        XCTAssertEqual(ask("combien j'ai bossé en 2026 ?").bars.count, 12)
        XCTAssertTrue(ask("combien j'ai bossé cette semaine ?").bars.isEmpty)
        XCTAssertEqual(ask("combien j'ai bossé la semaine du 4 janvier ?").bars.isEmpty, ask("combien j'ai bossé la semaine dernière ?").bars.isEmpty)
        XCTAssertEqual(ask("ma plus grosse semaine ?").bars.map { $0.text }, ["13 h", "13 h", "13 h"])
        XCTAssertEqual(ask("compare avec le mois dernier").bars.map { $0.text }, ["28 h", "18 h"])
        XCTAssertEqual(ask("combien d'heures je fais par semaine ?").bars.count, 8)
        XCTAssertTrue(ask("j'ai quoi demain ?").bars.isEmpty)
    }

    func testAnHourIsWorthItsPrice() {
        XCTAssertEqual(ask("combien je gagne en 3h ?").text, "3 h, environ 36 € brut.")
        XCTAssertEqual(ask("8h30 de taf ça fait combien ?").text, "8 h 30, environ 102 € brut.")
        XCTAssertFalse(ask("si je finis à 18h je gagne combien ?").text.hasPrefix("18 h"))
    }

    func testHabits() {
        XCTAssertEqual(ask("à quelle heure je finis le samedi d'habitude ?").text, "Vers 18:00 le samedi.")
        XCTAssertEqual(ask("combien d'heures je fais par semaine ?").text, "12 h 30 par semaine en moyenne.")
        XCTAssertEqual(ask("je finis à quelle heure ce soir ?").text, "Tu finis à 22:00 mardi 12 janvier.")
    }

    func testSinceWhen() {
        XCTAssertEqual(ask("ça fait combien de temps que je bosse là ?").text, "8 mois, depuis le vendredi 1er mai.")
        XCTAssertEqual(ask("c'était quand mon premier jour ?").text, "Vendredi 1er mai, il y a 8 mois.")
    }

    func testRights() {
        XCTAssertTrue(ask("je peux bosser combien d'heures en tant qu'étudiant ?").text.hasPrefix("Pas de limite spéciale"))
        XCTAssertEqual(ask("j'ai droit à la prime de précarité ?").moduleID, "leaving_job")
        XCTAssertEqual(ask("je gagne combien le dimanche ?").moduleID, "pay")
        XCTAssertEqual(ask("je dois envoyer mes dispos quand ?").moduleID, "availability_planner")
    }

    func testThreeWordsAreEnough() {
        XCTAssertEqual(ask("demain").text, "Rien de prévu mercredi 13 janvier.")
        XCTAssertEqual(ask("samedi ?").text, "Samedi 16 janvier\n10:00 à 19:00 : Taf")
        XCTAssertEqual(ask("samedi dernier ?").text, "9 h de taf samedi 9 janvier.")
        XCTAssertEqual(ask("ma semaine").text, "Mardi 12 janvier : taf de 18:00 à 22:00\nJeudi 14 janvier : taf de 09:00 à 17:00\nSamedi 16 janvier : taf de 10:00 à 19:00")
        XCTAssertEqual(ask("résume ma semaine").text, "6 h de taf cette semaine.")
    }
}
