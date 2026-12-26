import XCTest
@testable import PersonalLifeTracker

/// Demande-moi : les questions de tous les jours, posées comme on parle.
final class AskEverydayTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return at(12, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 18), end: at(12, 22)), ShiftFact(start: at(14, 9), end: at(14, 17)),
                        ShiftFact(start: at(15, 15), end: at(15, 16), activity: .personal, note: "Dentiste"),
                        ShiftFact(start: at(16, 10), end: at(16, 19)), ShiftFact(start: at(20, 9), end: at(20, 14))]
        facts.sessions = [(4, 9, 17), (9, 10, 18), (11, 14, 20)].map { (day: Int, from: Int, to: Int) in SessionFact(activity: .work, start: at(day, from), end: at(day, to)) }
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(cal, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 20, hourlyGross: 12.5)]
        return facts
    }

    private func ask(_ text: String, at date: Date? = nil) -> AskAnswer {
        return AskRules.answer(text, facts: facts, now: date ?? now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testRestDays() {
        XCTAssertEqual(ask("c'est quoi mon prochain jour de repos ?").text, "Mercredi 13 janvier, demain.", "Plus la règle des 11 heures")
        XCTAssertEqual(ask("je me repose quand ?").text, "Mercredi 13 janvier, demain.")
        XCTAssertEqual(ask("mon dernier jour de repos ?").text, "Dimanche 10 janvier.")
        XCTAssertEqual(ask("combien de jours de repos cette semaine ?").text, "3 jours libres cette semaine : mercredi, vendredi, dimanche.")
        XCTAssertEqual(ask("je suis fatigué").text, "Tiens bon. Ton prochain jour libre : mercredi 13 janvier.")
    }

    func testDaysInARow() {
        XCTAssertEqual(ask("combien de jours d'affilée je bosse ?").text, "2 jours, du lundi 11 janvier au mardi 12 janvier.")
        XCTAssertEqual(ask("j'enchaîne combien de jours ?").text, "2 jours, du lundi 11 janvier au mardi 12 janvier.")
        XCTAssertTrue(ask("combien de jours d'affilée j'ai le droit ?").text.hasPrefix("Six jours de taf"))
    }

    func testGoingOut() {
        XCTAssertEqual(ask("je peux sortir vendredi ?").text, "Pas toute la journée : dentiste de 15:00 à 16:00.")
        XCTAssertEqual(ask("je peux aller au ciné ce soir ?").text, "À partir de 22:00 : taf de 18:00 à 22:00.")
        XCTAssertEqual(ask("dispo samedi soir ?").text, "À partir de 19:00 : taf de 10:00 à 19:00.")
        XCTAssertEqual(ask("je suis libre ce week-end ?").text, "Samedi : taf de 10:00 à 19:00\nDimanche : libre")
        XCTAssertFalse(ask("je peux aller plus vite ?").understood)
    }

    func testADayToTakeOff() {
        XCTAssertEqual(ask("je peux poser un congé le 20 ?").text, "Tu bosses de 09:00 à 14:00 mercredi 20 janvier. Le message est prêt.")
        XCTAssertEqual(ask("je peux prendre mon vendredi ?").text, "Pas besoin, rien de prévu en taf vendredi 15 janvier.")
        XCTAssertEqual(ask("je peux prendre mon jeudi ?").message, .dayOff)
        XCTAssertNil(ask("je peux prendre le train jeudi ?").message)
    }

    func testMoneyQuestionsAreNotAnsweredWithTheMonth() {
        XCTAssertEqual(ask("les heures sup sont payées combien ?").text, "+10 % jusqu'à un dixième de ton contrat, +25 % au-delà.")
        XCTAssertEqual(ask("mon patron me paie pas").message, .pay)
        XCTAssertEqual(ask("la pause est payée ?").moduleID, "breaks")
        XCTAssertTrue(ask("je peux me payer un truc à 300 € ?").text.hasPrefix("300 €, c'est 24 h de taf."))
    }

    func testSmallTalk() {
        XCTAssertEqual(ask("bonne nuit").text, "Bonne nuit. Rien de prévu demain.")
        XCTAssertEqual(ask("bonne nuit", at: at(14, 1)).text, "Bonne nuit. Tout à l'heure : taf de 09:00 à 17:00.")
        XCTAssertEqual(ask("on est quel jour ?").text, "Mardi 12 janvier.")
        XCTAssertTrue(ask("aide").understood)
    }

    func testCountdowns() {
        XCTAssertEqual(ask("combien de semaines avant l'été ?").text, "22 semaines et 6 jours. Lundi 21 juin.")
        XCTAssertEqual(ask("combien de jours avant noël ?").text, "347 jours. Samedi 25 décembre.")
        XCTAssertTrue(ask("combien de temps avant mon prochain taf ?").text.hasPrefix("Dans "))
        XCTAssertFalse(ask("combien de jours de taf avant noël ?").text.hasPrefix("347"))
    }

    func testChiefChangesThePlanning() {
        XCTAssertEqual(ask("mon chef peut changer mon planning ?").text, "Oui, mais 7 jours ouvrés avant. 3 au moins si un accord le prévoit.")
        XCTAssertEqual(ask("mon chef peut changer mon planning ?").moduleID, "notice_check")
    }

    func testMoods() {
        XCTAssertTrue(ask("j'en ai marre").text.hasPrefix("Je comprends."))
        XCTAssertTrue(AskEveryday.jokes.contains(ask("raconte une blague").text))
        XCTAssertEqual(ask("il fait beau demain ?").text, "J'ai pas la météo.")
    }

    func testLeavingWithoutATrip() {
        XCTAssertFalse(ask("je pars à quelle heure demain ?").text.hasPrefix("Pars à"))
    }

    func testUsualDay() {
        XCTAssertEqual(ask("quel jour je bosse le plus ?").text, "Le lundi : 7 h en moyenne.")
        XCTAssertEqual(ask("quel jour j'ai le plus bossé ?").text, "Lundi 4 janvier, 8 h.")
    }

    /// Un moment pour réviser se cherche dans les vrais trous.
    func testStudyTimeAndSmallTalk() {
        XCTAssertEqual(ask("Je peux réviser quand ?").moduleID, "study_slots")
        XCTAssertEqual(ask("Quand réviser ?").text, "Aujourd'hui, de 10:00 à 12:00.")
        for line in ["t'es une ia ?", "j'ai mal dormi", "j'ai la flemme", "quel temps il fait ?"] { XCTAssertTrue(ask(line).understood, line) }
    }
}
