import XCTest
@testable import PersonalLifeTracker

/// Les questions posées pendant ou juste après une nuit de taf, et pendant un congé.
final class AskNightShiftTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2027, 1, day, hour, 0) }

    /// Une nuit de 21 h à 5 h, du 12 au 13, la suivante le 13 au soir.
    private func ask(_ question: String, now: Date) -> String {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 35, hourlyGross: 12.5)]
        facts.shifts = [ShiftFact(start: at(12, 21), end: at(13, 5)), ShiftFact(start: at(13, 21), end: at(14, 5))]
        facts.sessions = [SessionFact(start: at(12, 21), end: now < at(13, 5) ? nil : at(13, 5))]
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" }).text
    }

    func testDuringTheNight() {
        XCTAssertEqual(ask("combien j'ai fait aujourd'hui", now: at(13, 2)), "5 h cette nuit.")
        XCTAssertEqual(ask("j'ai fait combien cette nuit", now: at(13, 2)), "5 h cette nuit.")
        XCTAssertEqual(ask("à quelle heure j'ai commencé", now: at(13, 2)), "21:00.")
        XCTAssertEqual(ask("il me reste combien de temps", now: at(13, 2)), "Encore 3 h, tu finis à 05:00.")
        XCTAssertEqual(ask("combien je gagne cette nuit", now: at(13, 2)), "Environ 62 € brut cette nuit.")
    }

    /// Après minuit, le service commencé la veille reste « aujourd'hui ».
    func testAfterMidnightTheShiftIsStillToday() {
        XCTAssertEqual(ask("je finis dans combien de temps", now: at(13, 2)), "Dans 3 h, à 05:00.")
        XCTAssertEqual(ask("je bosse aujourd'hui", now: at(14, 2)), "T'es dessus : 21:00 à 05:00.")
        XCTAssertEqual(ask("je peux partir", now: at(13, 2)), "Dans 3 h, à 05:00.")
        XCTAssertEqual(ask("je repars quand", now: at(13, 2)), "Dans 3 h, à 05:00.")
        XCTAssertEqual(ask("ça fait combien de temps que je bosse", now: at(13, 2)), "5 h, depuis 21:00.")
        XCTAssertEqual(ask("je me couche à quelle heure", now: at(14, 2)), "Tu finis à 05:00, puis dors tant que tu veux.")
        // Hors service, ces questions gardent leur réponse.
        XCTAssertEqual(ask("je bosse aujourd'hui", now: at(13, 9)), "Mercredi 13 janvier : de 21:00 à 05:00.")
    }

    /// « Tard », « plus » : la vraie réponse, pas le premier créneau de la semaine.
    func testLateAndMoreHours() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 9), end: at(12, 13)), ShiftFact(start: at(15, 18), end: at(15, 23)), ShiftFact(start: at(20, 7), end: at(20, 15))]
        func said(_ question: String) -> String { return AskRules.answer(question, facts: facts, now: at(11, 10), calendar: cal, money: { "\(Int($0)) €" }).text }
        XCTAssertEqual(said("je finis tard cette semaine"), "Vendredi 15 janvier : tu finis à 23:00.")
        XCTAssertEqual(said("je commence tôt la semaine prochaine"), "Mercredi 20 janvier : tu commences à 07:00.")
        XCTAssertEqual(said("je peux bosser plus cette semaine"), "Oui : t'es à 9 h cette semaine, 48 h au plus.")
        facts.shifts += [ShiftFact(start: at(13, 0), end: at(14, 15))]
        XCTAssertEqual(said("je peux bosser plus cette semaine"), "Non : t'es à 48 h cette semaine, le maximum est 48 h.")
        // Un contrat de 20 h : la limite vient de lui.
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 20)]
        facts.shifts.removeLast()
        XCTAssertEqual(said("je peux bosser plus cette semaine"), "T'es à 9 h cette semaine, sur 20 h de contrat.")
        XCTAssertTrue(said("je peux refuser des heures en plus").contains("moins de 3 jours"))
    }

    /// La période nommée est la bonne : la semaine du 4, d'ici Noël, samedi de 14 h à 18 h.
    func testNamedSpans() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 20, hourlyGross: 10)]
        facts.sessions = [SessionFact(start: at(5, 9), end: at(5, 15)), SessionFact(start: at(11, 9), end: at(11, 11))]
        facts.shifts = [ShiftFact(start: at(15, 18), end: at(15, 22)), ShiftFact(start: at(20, 7), end: at(20, 15))]
        func said(_ question: String) -> AskAnswer { return AskRules.answer(question, facts: facts, now: at(12, 10), calendar: cal, money: { "\(Int($0)) €" }) }
        XCTAssertEqual(said("combien j'ai bossé la semaine du 4 janvier ?").text, "6 h de taf la semaine du lundi 4 janvier.")
        XCTAssertEqual(said("je bosse combien la semaine du 18 ?").text, "8 h de taf prévues la semaine du lundi 18 janvier.")
        XCTAssertEqual(said("combien de jours de taf avant noël ?").text, "2 jours de taf avant le samedi 25 décembre, 12 h.")
        XCTAssertEqual(said("combien de jours de taf avant noël ?").basis, "Ton planning s'arrête le mercredi 20 janvier.")
        XCTAssertTrue(said("combien si je bosse samedi 14h 18h").text.contains("40 €"), said("combien si je bosse samedi 14h 18h").text)
    }

    /// Un mot connu dans la question ne suffit pas : la réponse parle bien de ce qui est demandé.
    func testAnswersStayOnTheSubject() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 5, hourlyGross: 10)]
        facts.sessions = [SessionFact(start: at(5, 9), end: at(5, 16)), SessionFact(start: at(11, 9), end: at(11, 11))]
        facts.shifts = [ShiftFact(start: at(12, 9), end: at(12, 21)), ShiftFact(start: at(16, 9), end: at(16, 17))]
        func said(_ question: String) -> AskAnswer { return AskRules.answer(question, facts: facts, now: at(12, 10), calendar: cal, money: { "\(Int($0)) €" }) }
        XCTAssertEqual(said("combien de jours avant la fin de mon cdd").text, "Ton contrat n'a pas de fin notée.")
        XCTAssertEqual(said("combien de jours avant mon contrôle").text, "Pas noté. Écris sa date, je compte les jours.")
        XCTAssertEqual(said("combien d'heures en plus j'ai fait").text, "2 h au-dessus de ton contrat ce mois-ci.")
        XCTAssertEqual(said("on m'a payé 480 € au lieu de 520 €").moduleID, "payslip_check")
        XCTAssertEqual(said("combien d'heures entre samedi et mardi").text, "Rien de prévu en taf mardi 19 janvier.")
        XCTAssertEqual(said("combien entre le 1er et le 10 janvier").text, "7 h de taf du 1er au 10 janvier.")
        XCTAssertEqual(said("mon salaire arrive le 31").moduleID, "pay_date")
        XCTAssertEqual(said("combien je touche à la fin de mon cdd ?").basis, "Le tien est noté en CDI. À vérifier")
    }

    /// « Les 7 derniers jours », « les deux derniers mois », « entre Noël et le nouvel an » : la vraie période, pas le mois en cours.
    func testRollingSpans() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 1, 0, 0), weeklyHours: 20, hourlyGross: 10)]
        func day(_ m: Int, _ d: Int, _ hours: Int) -> SessionFact { return SessionFact(start: makeDate(cal, m == 1 ? 2027 : 2026, m, d, 9, 0), end: makeDate(cal, m == 1 ? 2027 : 2026, m, d, 9 + hours, 0)) }
        facts.sessions = [day(11, 2, 3), day(11, 20, 4), day(12, 5, 6), day(12, 26, 5), day(1, 7, 2)]
        facts.shifts = [ShiftFact(start: at(16, 9), end: at(16, 17)), ShiftFact(start: at(23, 9), end: at(23, 13))]
        func said(_ question: String) -> AskAnswer { return AskRules.answer(question, facts: facts, now: at(12, 10), calendar: cal, money: { "\(Int($0)) €" }) }
        XCTAssertEqual(said("combien d'heures les 7 derniers jours").text, "2 h de taf depuis le mercredi 6 janvier.")
        XCTAssertEqual(said("combien j'ai gagné les deux derniers mois").text, "Environ 170 € brut depuis le jeudi 12 novembre.")
        XCTAssertEqual(said("combien j'ai fait entre Noël et le nouvel an").text, "5 h de taf du 25 au 31 décembre.")
        XCTAssertEqual(said("il me reste combien de jours de taf ce mois").text, "Encore 2 jours de taf ce mois-ci, 12 h.")
        XCTAssertEqual(said("je bosse combien d'heures d'ici la fin du mois").text, "Encore 12 h prévues ce mois-ci.")
        XCTAssertEqual(said("je bosse combien de samedis ce mois-ci").text, "2 samedis au taf ce mois-ci.")
        XCTAssertEqual(said("quel est le mois où j'ai le moins bossé").text, "7 h en novembre 2026.")
        XCTAssertTrue(said("combien je vais avoir à la fin du mois").text.hasPrefix("Environ 140 €"), said("combien je vais avoir à la fin du mois").text)
        XCTAssertEqual(said("raconte ma semaine").text, "J'ai aucune heure de taf notée cette semaine.")
    }

    /// Une session à confirmer ne gonfle aucun total, mais une prévision la garde.
    func testWaitingSessionsStayOutOfTotals() {
        let now: Date = at(15, 16)
        let day: DateInterval = FactPeriods.day(now, calendar: cal)
        let week: DateInterval = FactPeriods.week(now, calendar: cal)
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 35, hourlyGross: 10)]
        facts.sessions = [SessionFact(start: at(14, 9), end: at(14, 13)), SessionFact(start: at(15, 14), end: nil, isConfirmed: false)]
        XCTAssertEqual(facts.minutes(in: week, activity: .work, now: now, calendar: cal), 240)
        XCTAssertEqual(facts.minutes(in: day, activity: .work, waiting: true, now: now, calendar: cal), 120)
        XCTAssertEqual(facts.grossEstimate(in: week, now: now, calendar: cal) ?? 0, 40, accuracy: 0.01)
        XCTAssertEqual(ExamBudgetRules.workMinutes(facts: facts, week: week, now: now, calendar: cal), 360)
        func said(_ question: String) -> AskAnswer { return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" }) }
        XCTAssertEqual(said("combien j'ai bossé cette semaine").text, "4 h de taf cette semaine.")
        XCTAssertEqual(said("combien j'ai bossé cette semaine").basis?.contains("2 h à confirmer"), true)
        XCTAssertEqual(said("ma plus grosse journée").text.hasPrefix("4 h"), true)
        facts.sessions = []
        XCTAssertEqual(said("je peux partir").text, "Rien ne te retient, aucun taf en cours.")
    }

    /// Les corrections dites autour de minuit visent la nuit de taf, jamais une suppression.
    func testSpokenCorrectionsAroundMidnight() {
        func said(_ text: String, _ sessions: [SessionFact], _ now: Date) -> String {
            var facts: AppFacts = AppFacts()
            facts.sessions = sessions
            guard case .change(let change) = VoiceRules.parse(text, facts: facts, now: now, calendar: cal) else { return "" }
            return change.summary
        }
        let night: [SessionFact] = [SessionFact(start: at(12, 21), end: at(13, 5))]
        XCTAssertEqual(said("ce matin j'ai fini à 4h", night, at(13, 9)), "Je mets la fin de ta session de taf du mardi 12 janvier à 04:00 ?")
        XCTAssertEqual(said("j'ai pas bossé aujourd'hui", night, at(13, 9)), "")
        XCTAssertEqual(said("j'ai commencé à 20h", [], at(13, 0)), "Je démarre ta session de taf à 20:00 ?")
        XCTAssertEqual(said("j'ai commencé à 21h hier", [], at(13, 1)), "Je démarre ta session de taf à 21:00 ?")
        // Déjà une session à ces heures-là : rien n'est démarré par-dessus.
        XCTAssertEqual(said("j'ai commencé à 20h", [SessionFact(start: at(12, 18), end: at(12, 23))], at(13, 1)), "Je mets le début de ta session de taf du mardi 12 janvier à 20:00 ?")
    }

    /// Rentré après minuit : l'Accueil dit tout le service, pas ses vingt dernières minutes.
    func testTheHomeScreenCountsTheWholeNight() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 20), end: at(13, 1))]
        facts.sessions = [SessionFact(start: at(12, 20), end: at(13, 1))]
        let now: Date = makeDate(cal, 2027, 1, 13, 1, 40)
        XCTAssertEqual(AccueilRules.lateNight(facts, now: now, calendar: cal)?.countedMinutes(base: facts.base, now: now, calendar: cal), 300)
        XCTAssertTrue(AccueilRules.isDayDone(facts, now: now, calendar: cal))
        XCTAssertNil(AccueilRules.lateNight(facts, now: at(13, 9), calendar: cal))
        var input: MotsInput = MotsInput(now: now, calendar: cal)
        input.doneMinutes = 300
        XCTAssertEqual(AccueilMots.variants(AccueilMots.moment(input), now: now, calendar: cal).first, "5\u{00A0}h cette nuit, bien joué.")
        // Encore en service : la session en cours garde la main.
        facts.sessions[0].end = nil
        XCTAssertNil(AccueilRules.lateNight(facts, now: now, calendar: cal))
    }

    func testTheMorningAfter() {
        XCTAssertEqual(ask("combien j'ai fait aujourd'hui", now: at(13, 9)), "8 h cette nuit.")
        XCTAssertEqual(ask("j'ai fini à quelle heure", now: at(13, 9)), "05:00.")
        XCTAssertEqual(ask("je peux dormir combien de temps", now: at(13, 9)), "Tu reprends à 21:00, dans 12 h.")
        // La nuit d'avant-hier ne compte plus.
        XCTAssertEqual(ask("combien j'ai fait aujourd'hui", now: at(14, 9)), "J'ai aucune heure de taf notée aujourd'hui.")
    }

    /// Les questions posées autour du 1er janvier.
    func testAroundNewYear() {
        func ask(_ question: String, _ now: Date) -> String {
            var facts: AppFacts = AppFacts()
            facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 1, 10, 0), end: makeDate(cal, 2027, 1, 1, 14, 0)), ShiftFact(start: makeDate(cal, 2027, 1, 5, 17, 0), end: makeDate(cal, 2027, 1, 5, 20, 0))]
            facts.sessions = facts.shifts.filter { $0.end < now }.map { SessionFact(start: $0.start, end: $0.end) }
            return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\($0)" }).text
        }
        let eve: Date = makeDate(cal, 2026, 12, 31, 12, 0)
        let after: Date = makeDate(cal, 2027, 1, 4, 9, 0)
        XCTAssertEqual(ask("je bosse le 1er janvier", eve), "Vendredi 1er janvier : de 10:00 à 14:00.")
        XCTAssertEqual(ask("je bosse le 1er janvier", after), "Vendredi 1er janvier : de 10:00 à 14:00.")
        XCTAssertEqual(ask("je bosse en janvier", eve), "2 jours de taf en janvier 2027, 7 h.")
        XCTAssertEqual(ask("combien de jours avant 2027", eve), "Demain !")
        XCTAssertEqual(ask("combien de jours avant 2027", makeDate(cal, 2026, 12, 26, 12, 0)), "6 jours. Vendredi 1er janvier.")
        XCTAssertEqual(ask("j'ai bossé quand la semaine dernière", after), "Vendredi.")
        XCTAssertEqual(ask("c'est quand le prochain férié", makeDate(cal, 2027, 1, 1, 9, 0)), "Jour de l'an, aujourd'hui. Puis Lundi de Pâques, lundi 29 mars.")
    }

    func testALeaveUnderWaySaysWhenItEnds() {
        var facts: AppFacts = AppFacts()
        facts.leaves = [LeaveFact(startDay: at(11, 0), endDay: at(17, 0))]
        facts.shifts = [ShiftFact(start: at(15, 10), end: at(15, 18)), ShiftFact(start: at(19, 17), end: at(19, 20))]
        XCTAssertEqual(AskRules.answer("je suis en congé jusqu'à quand", facts: facts, now: at(13, 10), calendar: cal, money: { "\($0)" }).text,
                       "Jusqu'au dimanche 17 janvier. Tu reprends mardi 19 janvier à 17:00.")
    }
}
