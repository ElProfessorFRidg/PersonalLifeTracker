import XCTest
@testable import PersonalLifeTracker

/// Mes cartes : le bon code, la bonne carte au bon magasin.
final class WalletCardsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 13, 18, 0) }

    private func shopping(_ name: String) -> (AppFacts, PlaceFact) {
        var facts: AppFacts = AppFacts()
        let place: PlaceFact = PlaceFact(name: name, type: .courses)
        facts.places = [place]
        facts.sessions = [SessionFact(activity: .shopping, start: now.addingTimeInterval(-600), end: nil, placeID: place.id)]
        return (facts, place)
    }

    /// Chaque code a la bonne longueur : une largeur oubliée le rendrait illisible à la caisse.
    func testCodesHaveTheRightLength() throws {
        XCTAssertEqual(try XCTUnwrap(Barcodes.widths("4006381333931", kind: .ean13)).reduce(0, +), 95)
        XCTAssertEqual(try XCTUnwrap(Barcodes.widths("96385074", kind: .ean8)).reduce(0, +), 67)
        // Départ, 3 paires, contrôle, fin : 5 signes de 11 et un de 13.
        XCTAssertEqual(try XCTUnwrap(Barcodes.widths("123456", kind: .code128)).reduce(0, +), 5 * 11 + 13)
        XCTAssertEqual(try XCTUnwrap(Barcodes.widths("AB1", kind: .code128)).reduce(0, +), 5 * 11 + 13)
        XCTAssertNil(Barcodes.widths("4006381333932", kind: .ean13), "dernier chiffre faux")
        XCTAssertNil(Barcodes.widths("123", kind: .itf), "un nombre pair de chiffres")
        XCTAssertNil(Barcodes.widths("été", kind: .code128))
        XCTAssertNil(Barcodes.widths("AB+12", kind: .code39), "un signe sauté donnerait un autre code")
        XCTAssertNotNil(Barcodes.widths("AB-12", kind: .code39))
    }

    /// Lu par la caméra, rien n'est retouché.
    func testScannedCodeStaysAsRead() {
        XCTAssertEqual(WalletCards.card(name: "Biblio", code: "12-34 5", kind: .code128, at: nil, count: 0)?.code, "12-34 5")
        XCTAssertEqual(Barcodes.widths("A40156B", kind: .codabar)?.count, 7 * 8 - 1)
        XCTAssertEqual(Barcodes.widths("40156", kind: .codabar)?.count, 7 * 8 - 1)
        XCTAssertNil(Barcodes.widths("4é1", kind: .codabar))
    }

    func testKnownBars() {
        XCTAssertEqual(Barcodes.widths("96385074", kind: .ean8).map { Array($0.prefix(7)) }, [1, 1, 1, 3, 1, 1, 2])
        XCTAssertEqual(Barcodes.checkDigit([4, 0, 0, 6, 3, 8, 1, 3, 3, 3, 9, 3]), 1)
    }

    func testTypedNumberPicksItsKind() {
        XCTAssertEqual(Barcodes.guess("4006381333931"), .ean13)
        XCTAssertEqual(Barcodes.guess("4006381333932"), .code128, "mauvais dernier chiffre : jamais un code refusé")
        XCTAssertEqual(Barcodes.guess("96385074"), .ean8)
        XCTAssertEqual(Barcodes.guess("AB-12"), .code128)
        XCTAssertEqual(WalletCards.cleaned(" 4006 3813 33931 "), "4006381333931")
        XCTAssertEqual(WalletCards.cleaned("AB 12"), "AB 12")
    }

    func testTheRightCardAtTheShop() {
        let (facts, place) = shopping("Fnac Bellecour")
        var data: WalletCardsData = WalletCardsData(cards: [WalletCard(name: "Étudiant", code: "1", kind: .qr, uses: 9), WalletCard(name: "Fnac", code: "2", kind: .qr)])
        XCTAssertEqual(WalletCards.here(data, facts: facts)?.name, "Fnac")
        XCTAssertEqual(WalletCards.sorted(data, facts: facts).map { $0.name }, ["Fnac", "Étudiant"])
        XCTAssertEqual(WalletCards.sorted(data, facts: AppFacts()).map { $0.name }, ["Étudiant", "Fnac"])
        XCTAssertEqual(WalletCards.nudge(data, facts: facts, now: now, calendar: calendar)?.title, "Ta carte Fnac")
        // Une fois montrée, elle est liée à ce magasin et ne se propose plus pendant ce passage.
        data = WalletCards.used(data.cards[1].id, in: data, facts: facts, now: now)
        XCTAssertEqual(data.cards[1].placeID, place.id)
        XCTAssertEqual(data.cards[1].uses, 1)
        XCTAssertNil(WalletCards.nudge(data, facts: facts, now: now, calendar: calendar))
        XCTAssertEqual(WalletCards.used(data.cards[1].id, in: data, facts: facts, now: now.addingTimeInterval(20)).cards[1].uses, 1)
    }

    /// Une carte sans rapport avec le nom du magasin est retenue après un premier passage.
    func testLearnsTheShop() {
        let (facts, _) = shopping("Supermarché du coin")
        var data: WalletCardsData = WalletCardsData(cards: [WalletCard(name: "Points malins", code: "2", kind: .qr)])
        XCTAssertNil(WalletCards.here(data, facts: facts))
        data = WalletCards.used(data.cards[0].id, in: data, facts: facts, now: now)
        XCTAssertEqual(WalletCards.here(data, facts: facts)?.name, "Points malins")
        XCTAssertNil(WalletCards.here(WalletCardsData(cards: [WalletCard(name: "Carte de fidélité", code: "2", kind: .qr)]), facts: facts), "un nom vague ne reconnaît rien")
    }

    func testArrivalSaysTheCard() {
        let data: WalletCardsData = WalletCardsData(cards: [WalletCard(name: "Fnac", code: "2", kind: .qr)])
        XCTAssertEqual(WalletCards.arrival(data, place: PlaceFact(name: "Fnac Bellecour", type: .courses)), "\nTa carte Fnac est prête.")
        XCTAssertEqual(WalletCards.arrival(data, place: PlaceFact(name: "Monoprix", type: .courses)), "")
    }

    /// Proposée au quatrième passage au même magasin, une fois la liste de courses déjà vue.
    func testSuggestedToRegulars() {
        var facts: AppFacts = AppFacts()
        let place: PlaceFact = PlaceFact(name: "Monoprix", type: .courses)
        facts.places = [place]
        func next() -> FeatureSuggestion? {
            return FeatureSuggestionRules.next(facts: facts, active: ["shopping_list"], answered: [], lastAnswer: nil, now: now, calendar: calendar)
        }
        func visits(_ count: Int) -> [SessionFact] {
            return (1...count).map { SessionFact(activity: .shopping, start: now.addingTimeInterval(Double($0) * -5 * 86_400), end: now.addingTimeInterval(Double($0) * -5 * 86_400 + 1800), placeID: place.id) }
        }
        facts.sessions = visits(3)
        XCTAssertNotEqual(next()?.moduleID, "wallet_cards")
        facts.sessions = visits(4)
        XCTAssertEqual(next()?.reason, "4 passages en un mois, Monoprix")
    }

    func testAdding() {
        let (facts, place) = shopping("Fnac Bellecour")
        XCTAssertEqual(WalletCards.shops(WalletCardsData(), facts: facts).map { $0.name }, ["Fnac Bellecour"])
        let made: WalletCard? = WalletCards.card(name: " Fnac ", code: "4006 3813 33931", kind: nil, at: place, count: 9)
        XCTAssertEqual(made?.name, "Fnac")
        XCTAssertEqual(made?.kind, .ean13)
        XCTAssertEqual(made?.placeID, place.id)
        XCTAssertEqual(made?.color, 1)
        XCTAssertNil(WalletCards.card(name: "", code: "12", kind: nil, at: nil, count: 0))
        XCTAssertNil(WalletCards.card(name: "Fnac", code: "1234567890123", kind: .ean13, at: nil, count: 0))
        XCTAssertEqual(WalletCards.shops(WalletCardsData(cards: [made].compactMap { $0 }), facts: facts).count, 0)
    }

    func testAsking() {
        let data: WalletCardsData = WalletCardsData(cards: [WalletCard(name: "Fnac", code: "2", kind: .qr)])
        XCTAssertEqual(WalletCards.answer(["ma", "carte", "fnac"], data: data), "Ta carte Fnac est prête.")
        XCTAssertEqual(WalletCards.answer(["mes", "cartes"], data: data), "T'as 1 carte rangée.")
        XCTAssertNil(WalletCards.answer(["combien", "sur", "ma", "carte", "bancaire"], data: data))
        XCTAssertNil(WalletCards.answer(["fnac"], data: data))
        XCTAssertEqual(WalletCards.spaced("4006381333931"), "4\u{00A0}0063\u{00A0}8133\u{00A0}3931")
    }

    @MainActor func testEveryColorCarriesWhite() {
        for color in WalletCards.colors {
            let parts: [Double] = [16, 8, 0].map { (shift: UInt32) -> Double in
                let value: Double = Double((color >> shift) & 0xFF) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let light: Double = 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
            XCTAssertGreaterThanOrEqual(1.05 / (light + 0.05), 4.5, String(color, radix: 16))
        }
    }
}
