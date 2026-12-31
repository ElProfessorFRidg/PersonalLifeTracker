import XCTest
@testable import PersonalLifeTracker

/// « Je tiens jusqu'à la paie ? » : le solde, ce qui part tout seul, les jours qui restent.
final class UntilPaydayTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 11, 18, 0) }
    /// Le dernier jour ouvré du mois : vendredi 29 janvier 2027.
    private let rule: ArgentPayDayRule = ArgentPayDayRule()
    private func money(_ cents: Int) -> String { return cents % 100 == 0 ? "\(cents / 100) €" : String(format: "%d,%02d €", cents / 100, cents % 100) }

    private func plan(_ cents: Int, at: Date? = nil, keep: Int = 0, _ items: [Subscription] = [], expenses: [ArgentExpense] = [], now date: Date? = nil) -> UntilPayday.Plan? {
        return UntilPayday.plan(UntilPaydayData(cents: cents, at: at ?? now, keep: keep), rule: rule, subscriptions: SubscriptionsData(items: items), expenses: expenses, now: date ?? now, calendar: calendar)
    }

    private func item(_ name: String, _ cents: Int, day: Int) -> Subscription {
        return Subscription(id: name, name: name, cents: cents, anchor: makeDate(calendar, 2026, 11, day, 0, 0), made: now)
    }

    func testTileSaysHowMuchADay() {
        func tile(_ plan: UntilPayday.Plan?) -> OutilsValue? {
            return OutilsValues.untilPayday(plan, rule: rule, now: now, calendar: calendar) { (amount: Double) -> String in "\(Int(amount)) €" }
        }
        XCTAssertEqual(tile(plan(18_000)), OutilsValue(text: "10 €", caption: "par jour jusqu'à la paie"))
        XCTAssertEqual(tile(plan(1_000, keep: 3_000)), OutilsValue(text: "20 €", caption: "manquent avant la paie"))
        XCTAssertEqual(tile(nil)?.caption, "prochaine paie")
    }

    func testSharesWhatIsLeft() {
        let one: UntilPayday.Plan? = plan(18_000)
        XCTAssertEqual(one?.payday, makeDate(calendar, 2027, 1, 29, 0, 0))
        XCTAssertEqual(one?.days.count, 18)
        XCTAssertEqual(one?.perDay, 1_000)
        XCTAssertNil(one?.lastHeld)
        XCTAssertEqual(plan(18_000, keep: 1_800)?.perDay, 900)
    }

    func testSubscriptionsLeaveFirst() {
        let one: UntilPayday.Plan? = plan(10_000, [item("Spotify", 600, day: 15), item("Salle", 3_000, day: 20), item("Forfait", 900, day: 30), item("Netflix", 1_000, day: 11)])
        XCTAssertEqual(one?.leaving, 3_600, "le forfait part après la paie, Netflix est déjà parti aujourd'hui")
        XCTAssertEqual(one?.days.first { !$0.leaving.isEmpty }?.date, makeDate(calendar, 2027, 1, 15, 0, 0))
        XCTAssertEqual(one?.perDay, 6_400 / 18)
    }

    func testDaysPassByThemselves() {
        let later: Date = makeDate(calendar, 2027, 1, 16, 12, 0)
        let expense: ArgentExpense = ArgentExpense(date: makeDate(calendar, 2027, 1, 13, 12, 0), cents: 1_250, category: "Repas")
        let one: UntilPayday.Plan? = plan(10_000, [item("Spotify", 600, day: 15)], expenses: [expense], now: later)
        XCTAssertEqual(one?.balance, 10_000 - 600 - 1_250)
        XCTAssertEqual(one?.leaving, 0)
        XCTAssertEqual(one?.days.count, 13)
        XCTAssertNil(plan(10_000, now: makeDate(calendar, 2027, 1, 29, 9, 0)), "la paie est tombée : il faut un nouveau solde")
    }

    func testSaysWhenItBreaks() {
        let one: UntilPayday.Plan? = plan(2_000, [item("Salle", 3_000, day: 20)])
        XCTAssertEqual(one?.free, -1_000)
        XCTAssertEqual(one?.lastHeld?.date, makeDate(calendar, 2027, 1, 19, 0, 0))
        XCTAssertEqual(one.map { UntilPayday.title($0, money: money) }, "Il manque 10 €")
        XCTAssertEqual(UntilPayday.nudge(one, now: now, calendar: calendar)?.title, "Juste jusqu'à la paie")
        XCTAssertNil(UntilPayday.nudge(plan(10_000), now: now, calendar: calendar))
        guard let broken = one else { return }
        XCTAssertEqual(UntilPayday.spent(500, plan: broken, data: UntilPaydayData(cents: 2_000, at: now), now: now).cents, 1_500)
    }

    func testReadsTheBalance() {
        XCTAssertEqual(UntilPayday.read("Il me reste 140 € sur mon compte"), 14_000)
        XCTAssertEqual(UntilPayday.read("il me reste 85,30 euros"), 8_530)
        XCTAssertEqual(UntilPayday.read("J'ai 1 200 € en banque"), 120_000)
        XCTAssertEqual(UntilPayday.read("solde 210,50"), 21_050)
        XCTAssertEqual(UntilPayday.read("mon compte est à 40€50"), 4_050)
        XCTAssertEqual(UntilPayday.read("j'ai plus que 32 € sur mon compte"), 3_200)
        XCTAssertEqual(UntilPayday.read("il me reste 1200 balles"), 120_000)
        XCTAssertEqual(UntilPayday.read("j'ai 0 € sur mon compte"), 0)
        for line in ["Il me reste 3 heures", "Il me reste combien sur mon compte ?", "J'ai 15 en maths", "Mets 50 € de côté", "Paul me doit 15 €", "J'ai reçu 612 € sur mon compte", "Resto 15 €", "Il me reste 50 € à rendre à Paul", "Il me reste 20 € à payer pour la salle", "J'ai 300 € sur mon livret", "J'ai 80 € sur mon compte épargne", "Il me reste 40 € de crédit resto", "J'ai payé 30 € avec mon compte", "Il me manque 20 € sur mon compte", "J'ai 18 ans et un compte", "Mon patron a viré 612 € sur mon compte"] {
            XCTAssertNil(UntilPayday.read(line), line)
        }
    }

    func testReadsEverywhere() {
        let wish: QuickWish? = QuickWish.read("Il me reste 140 € sur mon compte", categories: ["Repas"], isRunning: false, now: now, calendar: calendar)
        XCTAssertEqual(wish, .balance(cents: 14_000))
        let said: SaidNote? = SaidNote.read("Il me reste 140 € sur mon compte", facts: AppFacts(), categories: ["Repas"], subjects: [], now: now, calendar: calendar)
        XCTAssertEqual(said, .balance(cents: 14_000))
        XCTAssertEqual(said?.question(facts: AppFacts(), calendar: calendar), "\(JobPerks.euros(14_000)) sur ton compte. Je le note ?")
    }

    func testAnswers() {
        func ask(_ text: String, _ plan: UntilPayday.Plan?) -> String? { return UntilPayday.answer(DonneesText.words(text), plan: plan, calendar: calendar, money: money) }
        XCTAssertEqual(ask("Je tiens jusqu'à la paie ?", plan(18_000)), "10 € par jour jusqu'à la paie, vendredi 29 janvier.")
        XCTAssertEqual(ask("Combien je peux dépenser par jour ?", plan(2_000, [item("Salle", 3_000, day: 20)])), "Ça coince : il manque 10 € avant la paie, vendredi 29 janvier.")
        XCTAssertEqual(ask("Il me reste combien sur mon compte ?", nil), "Dis-moi « il me reste 140 € sur mon compte ».")
        XCTAssertNil(ask("Combien de jours jusqu'à la paie ?", plan(18_000)))
        XCTAssertNil(ask("Combien j'ai gagné ?", nil))
        XCTAssertEqual(ask("Je vais finir le mois ?", plan(18_000)), "10 € par jour jusqu'à la paie, vendredi 29 janvier.")
        XCTAssertNil(ask("Il me faut combien d'heures pour finir le mois à 400 € ?", plan(18_000)))
    }

    func testDaysBeforePayAndUnknownNames() {
        func say(_ text: String) -> String {
            return AskRules.answer(text, facts: AppFacts(), now: now, calendar: calendar, payday: makeDate(calendar, 2027, 1, 29, 0, 0), money: { "\($0)" }).text
        }
        XCTAssertEqual(say("Combien de jours avant la paie ?"), "Ta paie : vendredi 29 janvier, dans 18 jours.")
        XCTAssertEqual(say("Combien me doit Paul ?"), "Rien de noté à ce nom.")
        XCTAssertNotEqual(say("Combien me doit mon patron ?"), "Rien de noté à ce nom.")
    }

    func testTheWidgetCountsAlone() {
        let hold: WidgetSnapshot.Payday? = WidgetSnapshotBuilder.payday(rule: rule, plan: plan(2_000, [item("Salle", 3_000, day: 20)]), now: now, calendar: calendar)
        XCTAssertEqual(hold?.dates.count, 4)
        XCTAssertEqual(hold?.left(at: now, calendar: calendar), 18)
        XCTAssertEqual(hold?.coins(at: now, calendar: calendar).filter { $0 }.count, 9, "du 11 au 19")
        XCTAssertEqual(hold?.left(at: makeDate(calendar, 2027, 1, 29, 9, 0), calendar: calendar), 0)
        let after: Date = makeDate(calendar, 2027, 1, 30, 9, 0)
        XCTAssertEqual(hold?.left(at: after, calendar: calendar), 27, "le virement suivant, sans ouvrir l'app")
        XCTAssertEqual(hold?.coins(at: after, calendar: calendar).contains(false), false)
        XCTAssertNil(WidgetSnapshotBuilder.payday(rule: nil, plan: nil, now: now, calendar: calendar))
        XCTAssertEqual(WidgetSnapshot.Payday.title(1), "Paie demain")
    }

    func testCanIBuyIt() {
        func ask(_ cents: Int?) -> String {
            return AskRules.answer("Je peux m'acheter un jeu à 40 € ?", facts: AppFacts(), now: now, calendar: calendar, netRatio: nil, budget: cents.flatMap { plan($0) }, money: { self.money(Int(($0 * 100).rounded())) }).text
        }
        XCTAssertEqual(ask(22_000), "Oui, il te resterait 10 € par jour jusqu'à la paie.")
        XCTAssertEqual(ask(3_000), "Pas avant la paie : il manquerait 10 €.")
        XCTAssertEqual(ask(nil), "Je connais pas ton taux horaire. Ajoute-le dans ton contrat et je te réponds.")
    }
}
