import XCTest
@testable import PersonalLifeTracker

final class TillCodesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func pairs(_ text: String) -> [String] { return TillCodes.read(text).codes.map { "\($0.name)=\($0.code)" } }

    func testLinesAreReadBothWays() {
        XCTAssertEqual(pairs("banane 4011\n4030 kiwi\nCitron : 4053\nCoca 33 cl 5012\nBaguette = 12"), ["Banane=4011", "Kiwi=4030", "Citron=4053", "Coca 33 cl=5012", "Baguette=12"])
        XCTAssertEqual(pairs("banane 4011, kiwi 4030"), ["Banane=4011", "Kiwi=4030"])
        XCTAssertEqual(pairs("- Pomme golden - 4020"), ["Pomme golden=4020"])
        let mixed: TillCodes.Reading = TillCodes.read("kiwi\nbanane 4011\n4011")
        XCTAssertEqual(mixed.left, ["kiwi", "4011"])
        XCTAssertEqual(mixed.codes.count, 1)
        XCTAssertEqual(pairs("banane 4011\nBananes 4012"), ["Bananes=4012"], "Le même produit deux fois : le dernier gagne")
    }

    func testAPhrase() {
        func said(_ line: String) -> String? { return TillCodes.typed(line).map { "\($0.name)=\($0.code)" } }
        XCTAssertEqual(said("code banane 4011"), "Banane=4011")
        XCTAssertEqual(said("le code des œufs c'est 4011"), "Œufs=4011")
        XCTAssertEqual(said("Code du pâté 212"), "Pâté=212")
        XCTAssertEqual(said("code pomme golden 4020"), "Pomme golden=4020")
        XCTAssertNil(said("code carte bancaire 1234"), "Un code secret ne se range pas là")
        XCTAssertNil(said("code du casier 1234"))
        XCTAssertNil(said("code mardi 14h"))
        XCTAssertNil(said("examen du code le 15 mars"))
        XCTAssertNil(said("j'ai eu 35 au code"))
        XCTAssertNil(said("35 sur 40 au code"))
        XCTAssertNil(said("banane 4011"), "Sans le mot code, ça peut être un prix")
        XCTAssertNil(said("code banane ?"))
        XCTAssertNil(said("code postal 75011"))
        XCTAssertNil(said("j'ai le code dans 15 jours"))
        XCTAssertNil(said("il a plu 12 mm"))
        let now: Date = makeDate(cal, 2027, 1, 13, 12, 0)
        XCTAssertEqual(TillCodes.typed("code banane 4011")?.code, "4011")
        guard case .noted(.code(let one))? = QuickWish.read("code banane 4011", categories: ["Repas"], isRunning: false, now: now, calendar: cal) else { return XCTFail("La recherche doit proposer de noter le code") }
        XCTAssertEqual(one.name, "Banane")
    }

    func testAPhotoJoinsAndSplitsRows() {
        func line(_ text: String, _ x: Double, _ y: Double) -> OCRTextLine { return OCRTextLine(text: text, minX: x, minY: y, width: 0.1, height: 0.02, confidence: 1) }
        let codes: [TillCode] = TillCodes.read(photo: [line("4030", 0.8, 0.101), line("Banane", 0.1, 0.1), line("Kiwi", 0.6, 0.099), line("4011", 0.3, 0.102), line("FRUITS", 0.1, 0.05), line("Coca 33 cl 5012", 0.1, 0.2)])
        XCTAssertEqual(codes.map { "\($0.name)=\($0.code)" }, ["Banane=4011", "Kiwi=4030", "Coca 33 cl=5012"])
        XCTAssertEqual(TillCodes.split("4011 Banane 4030 Kiwi vert"), ["4011 Banane", "4030 Kiwi vert"])
        XCTAssertEqual(TillCodes.split("Rien du tout"), ["Rien du tout"])
    }

    func testAKnownProductTakesItsNewCode() {
        var data: TillCodesData = TillCodes.added(TillCodes.read("banane 4011, kiwi 4030").codes, to: TillCodesData())
        for _ in 0..<3 { data = TillCodes.answered(data.codes[0].id, isRight: true, in: data) }
        XCTAssertTrue(TillCodes.isKnown(data.codes[0]))
        XCTAssertEqual(TillCodes.added(TillCodes.read("bananes 4011").codes, to: data), data, "Même code : rien ne bouge")
        let next: TillCodesData = TillCodes.added(TillCodes.read("bananes 4012").codes, to: data)
        XCTAssertEqual(next.codes.count, 2)
        XCTAssertEqual(next.codes[0].code, "4012")
        XCTAssertFalse(TillCodes.isKnown(next.codes[0]))
        let missed: TillCodesData = TillCodes.answered(data.codes[0].id, isRight: false, in: data)
        XCTAssertEqual([missed.codes[0].streak, missed.codes[0].misses], [0, 1])
    }

    func testFindAndAsk() {
        let data: TillCodesData = TillCodes.added(TillCodes.read("jus de pomme 5100, pomme 4020, banane 4011, pomme golden 4021").codes, to: TillCodesData())
        XCTAssertEqual(TillCodes.found("pom", in: data.codes).map { $0.name }, ["Pomme", "Pomme golden", "Jus de pomme"])
        XCTAssertEqual(TillCodes.found("402", in: data.codes).map { $0.name }, ["Pomme", "Pomme golden"])
        XCTAssertEqual(TillCodes.found("", in: data.codes).count, 4)
        XCTAssertTrue(TillCodes.found("zzz", in: data.codes).isEmpty)
        XCTAssertEqual(TillCodes.quick("bana", in: data.codes)?.code, "4011")
        XCTAssertEqual(TillCodes.quick("4011", in: data.codes)?.name, "Banane")
        XCTAssertNil(TillCodes.quick("ba", in: data.codes))
        XCTAssertNil(TillCodes.quick("paie", in: data.codes))
        func ask(_ text: String, _ codes: TillCodesData) -> String? { return TillCodes.answer(DonneesText.words(text), data: codes) }
        XCTAssertEqual(ask("c'est quoi le code des bananes ?", data), "Banane, 4011.")
        XCTAssertEqual(ask("code pomme golden", data), "Pomme golden, 4021.")
        XCTAssertEqual(ask("4011 c'est quoi", data), "4011, c'est Banane.")
        XCTAssertNil(ask("quand est mon examen du code", data))
        XCTAssertNil(ask("code du casier", data))
        XCTAssertNil(ask("c'est quoi le code du travail", data))
        XCTAssertEqual(ask("c'est quoi le code des kakis", data), "Pas encore noté. Dis-moi « code kakis » et ses chiffres.")
        XCTAssertNil(ask("code banane", TillCodesData()))
        XCTAssertNotNil(ask("mes codes de caisse", TillCodesData()))
    }

    func testARoundStartsWithTheHardOnes() {
        let codes: [TillCode] = (0..<30).map { (index: Int) -> TillCode in TillCode(name: "P\(index)", code: "\(1000 + index)", streak: index < 8 ? 0 : 5) }
        var random: SystemRandomNumberGenerator = SystemRandomNumberGenerator()
        let round: [TillCode] = TillCodes.round(codes, using: &random)
        XCTAssertEqual(round.count, 10)
        XCTAssertEqual(Set(round.map { $0.id }).count, 10)
        XCTAssertEqual(round.filter { $0.streak == 0 }.count, 8)
        XCTAssertEqual(TillCodes.round(Array(codes.prefix(2)), using: &random).count, 2)
    }

    func testTheNudgeComesBeforeWork() {
        let now: Date = makeDate(cal, 2027, 1, 13, 12, 0)
        let data: TillCodesData = TillCodes.added(TillCodes.read("banane 4011, kiwi 4030").codes, to: TillCodesData())
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 13, 14, 0), end: makeDate(cal, 2027, 1, 13, 18, 0))]
        XCTAssertEqual(TillCodes.nudge(data, facts: facts, now: now, calendar: cal)?.title, "2 codes à revoir")
        XCTAssertNil(TillCodes.nudge(data, facts: facts, now: makeDate(cal, 2027, 1, 13, 9, 0), calendar: cal))
        XCTAssertNil(TillCodes.nudge(TillCodesData(), facts: facts, now: now, calendar: cal))
    }

    func testAShopIsRecognised() {
        for name in ["Supérette du Canal", "Carrefour City", "Super U Nantes", "Intermarché", "Boulangerie Paul"] { XCTAssertTrue(TillCodes.isShop(name), name) }
        for name in ["Mairie", "Sport Coralie", "Casier", "Bureau", "Super Uber"] { XCTAssertFalse(TillCodes.isShop(name), name) }
    }

    /// Un examen déjà noté se retrouve, au lieu de redemander sa date.
    func testTheDrivingCodeAlreadyNoted() {
        let now: Date = makeDate(cal, 2027, 1, 13, 12, 0)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 19, 14, 0), end: makeDate(cal, 2027, 1, 19, 15, 0), activity: .personal, note: "Code")]
        let text: String = AskRules.answer("Quand est mon examen du code ?", facts: facts, now: now, calendar: cal, money: { "\($0)" }).text
        XCTAssertTrue(text.contains("19 janvier"), text)
    }
}
