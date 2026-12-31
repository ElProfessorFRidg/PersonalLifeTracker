import XCTest
@testable import PersonalLifeTracker

/// Tes abonnements : lus dans une phrase, ramenés au mois, rappelés avant de repartir.
final class SubscriptionsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 11, 9, 0) }
    private func money(_ cents: Int) -> String { return cents % 100 == 0 ? "\(cents / 100) €" : String(format: "%d,%02d €", cents / 100, cents % 100) }

    private func said(_ line: String, _ data: SubscriptionsData = SubscriptionsData(), isHome: Bool = false) -> String? {
        return Subscriptions.read(line, in: data, isHome: isHome, now: now, calendar: calendar).map {
            Subscriptions.title($0, money: money) + " | " + Subscriptions.detail($0, in: data, now: now, calendar: calendar, money: money)
        }
    }

    private func item(_ name: String, _ cents: Int, _ rhythm: SubscriptionRhythm = .month, _ anchor: Date? = nil, isTrial: Bool = false) -> Subscription {
        return Subscription(id: name, name: name, cents: cents, rhythm: rhythm, anchor: anchor, isTrial: isTrial, made: now)
    }

    func testReadsWhatYouPay() {
        XCTAssertEqual(said("Spotify 5,99 par mois"), "Spotify, 5,99 € par mois | Ajouter à tes abonnements")
        XCTAssertEqual(said("spotify 5,99€/mois"), "Spotify, 5,99 € par mois | Ajouter à tes abonnements")
        XCTAssertEqual(said("Netflix 13,49 € par mois le 12"), "Netflix, 13,49 € par mois | Part demain")
        XCTAssertEqual(said("Amazon Prime 69,90 par an le 3 mars"), "Amazon Prime, 69,90 € par an | Part le 3 mars")
        XCTAssertEqual(said("Abonnement salle de sport 30 € par mois"), "Salle de sport, 30 € par mois | Ajouter à tes abonnements")
        XCTAssertEqual(said("Je paie 10 € par mois pour ChatGPT"), "ChatGPT, 10 € par mois | Ajouter à tes abonnements")
        XCTAssertEqual(said("mon forfait coûte 8,99 par mois"), "Forfait, 8,99 € par mois | Ajouter à tes abonnements")
        XCTAssertEqual(said("Spotify 5,99", isHome: true), "Spotify, 5,99 € par mois | Ajouter à tes abonnements")
        XCTAssertEqual(said("Canal+ 20", isHome: true), "Canal+, 20 € par mois | Ajouter à tes abonnements")
    }

    /// Le loyer part tous les mois, comme le reste.
    func testRentIsMonthly() {
        XCTAssertEqual(said("mon loyer 420 par mois")?.hasPrefix("Loyer, 420 €"), true, said("mon loyer 420 par mois") ?? "nil")
        XCTAssertNotNil(said("loyer 420 € tous les mois le 5"))
        XCTAssertNil(said("loyer 420"))
        XCTAssertTrue(Subscriptions.isRent(item("Loyer", 42_000)))
        XCTAssertFalse(Subscriptions.isRent(item("Spotify", 599)))
        XCTAssertNil(said("j'ai payé mon loyer 420 €"))
        XCTAssertNil(said("il me reste combien après mon loyer de 420 par mois"))
    }

    func testReadsTrials() {
        XCTAssertEqual(said("Essai gratuit Disney+ 7 jours"), "Disney+, essai gratuit | Payant dans 7 jours")
        XCTAssertEqual(said("essai Canva jusqu'au 20 janvier"), "Canva, essai gratuit | Payant dans 10 jours")
        XCTAssertEqual(said("essai gratuit de 1 mois YouTube 12,99"), "YouTube, 12,99 € par mois | Payant dans 31 jours")
    }

    func testLeavesOtherPhrasesAlone() {
        for line in ["Je gagne 800 € par mois", "Mets 50 par mois de côté", "Paul me doit 15 €", "Resto 15 €", "Spotify 5,99", "Combien Spotify par mois ?", "Je bosse 20 heures par mois", "J'ai rendu les clés"] {
            XCTAssertNil(said(line), line)
        }
    }

    /// La même phrase dans la recherche, dans « Demande-moi » et à Siri.
    func testReadsEverywhere() {
        func wish(_ line: String) -> QuickWish? {
            return QuickWish.read(line, categories: ["Repas", "Transport"], noted: NotedThings(subscriptions: SubscriptionsData(items: [item("Netflix", 1349)])), isRunning: false, now: now, calendar: calendar)
        }
        for line in ["Spotify 5,99 par mois", "Abonnement salle 30 €", "essai gratuit Disney 7 jours", "j'ai résilié Netflix"] {
            guard case .subscription? = wish(line) else { XCTFail(line); continue }
        }
        for line in ["Rappelle-moi de résilier Netflix", "Rappelle-moi d'annuler mon abonnement", "Resto 15 €", "Mets 50 de côté", "Je gagne 12,50 de l'heure", "Lait, pain et œufs", "essai du permis le 12 à 14h"] {
            if case .subscription? = wish(line) { XCTFail(line) }
        }
    }

    func testChangesAndStops() {
        let data: SubscriptionsData = SubscriptionsData(items: [item("Spotify", 599), item("Salle de sport", 3000)])
        XCTAssertEqual(said("Spotify 6,99 par mois", data), "Spotify, 6,99 € par mois | Mettre à jour")
        XCTAssertEqual(said("J'ai résilié Spotify", data), "Spotify, résilié | 71,88 € gardés par an")
        XCTAssertEqual(said("j'ai résilié la salle", data), "Salle de sport, résilié | 360 € gardés par an")
        XCTAssertNil(said("j'ai résilié Netflix", data))
        let after: SubscriptionsData = Subscriptions.applied(.stop(name: "Spotify"), to: data, now: now)
        XCTAssertEqual(Subscriptions.open(after).map { $0.name }, ["Salle de sport"])
        XCTAssertEqual(Subscriptions.kept(after, now: now), 599)
    }

    func testTotalsPerMonthWithoutTrials() {
        let trial: Subscription = item("Disney+", 999, .month, makeDate(calendar, 2027, 1, 15, 0, 0), isTrial: true)
        let data: SubscriptionsData = SubscriptionsData(items: [item("Spotify", 600), item("Prime", 6990, .year), item("Presse", 100, .week), trial])
        XCTAssertEqual(Subscriptions.monthly(data.items[1]), 583)
        XCTAssertEqual(Subscriptions.monthly(data.items[2]), 433)
        XCTAssertEqual(Subscriptions.total(data, now: now, calendar: calendar), 600 + 583 + 433)
        XCTAssertEqual(Subscriptions.total(data, now: makeDate(calendar, 2027, 1, 15, 9, 0), calendar: calendar), 600 + 583 + 433 + 999, "l'essai fini compte")
    }

    func testWhatLeavesThisMonth() {
        let month: DateInterval = DateInterval(start: makeDate(calendar, 2027, 1, 1, 0, 0), end: makeDate(calendar, 2027, 2, 1, 0, 0))
        func charged(_ item: Subscription) -> Int { return Subscriptions.charged(SubscriptionsData(items: [item]), in: month, calendar: calendar) }
        XCTAssertEqual(charged(item("Spotify", 600)), 600)
        XCTAssertEqual(charged(item("Forfait", 900, .month, makeDate(calendar, 2026, 10, 31, 0, 0))), 900)
        XCTAssertEqual(charged(item("Presse", 100, .week, makeDate(calendar, 2026, 12, 28, 0, 0))), 400)
        XCTAssertEqual(charged(item("Prime", 6990, .year, makeDate(calendar, 2026, 3, 3, 0, 0))), 0, "l'année repart en mars")
        XCTAssertEqual(charged(item("Prime", 6990, .year, makeDate(calendar, 2026, 1, 20, 0, 0))), 6990)
        XCTAssertEqual(charged(item("Disney+", 999, .month, makeDate(calendar, 2027, 2, 3, 0, 0), isTrial: true)), 0, "payant le mois d'après")
        XCTAssertEqual(charged(item("Disney+", 999, isTrial: true)), 0)
    }

    func testNextDateKeepsTheThirtyFirst() {
        let end: Subscription = item("Forfait", 900, .month, makeDate(calendar, 2026, 10, 31, 0, 0))
        XCTAssertEqual(Subscriptions.next(end, now: now, calendar: calendar), makeDate(calendar, 2027, 1, 31, 0, 0))
        XCTAssertEqual(Subscriptions.next(end, now: makeDate(calendar, 2027, 2, 2, 9, 0), calendar: calendar), makeDate(calendar, 2027, 2, 28, 0, 0))
        XCTAssertEqual(Subscriptions.next(end, now: makeDate(calendar, 2027, 3, 1, 9, 0), calendar: calendar), makeDate(calendar, 2027, 3, 31, 0, 0))
        let today: Subscription = item("Salle", 3000, .month, makeDate(calendar, 2026, 3, 11, 0, 0))
        XCTAssertEqual(Subscriptions.when(today, now: now, calendar: calendar), "Part aujourd'hui")
        let old: Subscription = item("Presse", 100, .week, makeDate(calendar, 2024, 1, 1, 0, 0))
        XCTAssertEqual(Subscriptions.next(old, now: now, calendar: calendar), makeDate(calendar, 2027, 1, 11, 0, 0))
    }

    func testRemindsOnlyWhenItMatters() {
        let trial: Subscription = item("Disney+", 999, .month, makeDate(calendar, 2027, 1, 20, 0, 0), isTrial: true)
        let year: Subscription = item("Prime", 6990, .year, makeDate(calendar, 2026, 1, 12, 0, 0))
        let data: SubscriptionsData = SubscriptionsData(items: [trial, year, item("Spotify", 599, .month, makeDate(calendar, 2027, 1, 12, 0, 0))])
        let list: [ModuleReminder] = Subscriptions.reminders(data, now: now, calendar: calendar)
        XCTAssertEqual(Set(list.map { $0.title }), ["Disney+ devient payant après-demain", "Prime repart pour un an demain"])
        XCTAssertEqual(list.first { $0.key == "Disney+" }?.date, makeDate(calendar, 2027, 1, 18, 18, 0))
        XCTAssertEqual(Subscriptions.nudge(data, now: now, calendar: calendar)?.title, "Prime repart pour un an demain")
        XCTAssertNil(Subscriptions.nudge(SubscriptionsData(items: [item("Spotify", 599, .month, makeDate(calendar, 2027, 1, 12, 0, 0))]), now: now, calendar: calendar))
    }

    func testAnswers() {
        let data: SubscriptionsData = SubscriptionsData(items: [item("Spotify", 599), item("Netflix", 1349, .month, makeDate(calendar, 2027, 1, 14, 0, 0))])
        func ask(_ text: String, _ data: SubscriptionsData) -> String? { return Subscriptions.answer(DonneesText.words(text), data: data, now: now, calendar: calendar, money: money) }
        XCTAssertEqual(ask("Je paie combien d'abonnements ?", data), "19,48 € par mois, 233,76 € par an.\nNetflix, Spotify")
        XCTAssertEqual(ask("Combien me coûte Netflix ?", data), "13,49 € par mois. Part dans 3 jours.")
        XCTAssertEqual(ask("Mes abonnements", SubscriptionsData()), "Aucun noté. Dis-moi « Spotify 5,99 par mois ».")
        XCTAssertNil(ask("On me rembourse mon abonnement de transport ?", data))
        XCTAssertNil(ask("Combien j'ai gagné ?", data))
        XCTAssertTrue(ask("Je peux résilier ma salle de sport ?", SubscriptionsData())?.contains("résilier votre contrat") ?? false)
    }
}
