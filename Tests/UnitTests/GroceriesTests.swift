import XCTest
@testable import PersonalLifeTracker

final class GroceriesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private var now: Date { return nov17(18, 0) }

    private func read(_ text: String) -> [String] { return Groceries.read(text).map { $0.amount.isEmpty ? $0.name : "\($0.name)|\($0.amount.replacingOccurrences(of: "\u{00A0}", with: " "))" } }
    private func day(_ offset: Int) -> Date { return cal.date(byAdding: .day, value: offset, to: now)! }

    func testOneLineManyItems() {
        XCTAssertEqual(read("lait, 2 baguettes et 500 g de farine"), ["Lait", "Baguettes|2", "Farine|500 g"])
        XCTAssertEqual(read("du pain, de l'eau, des œufs x12"), ["Pain", "Eau", "Œufs|12"])
        XCTAssertEqual(read("1,5 L de lait\n- pâtes\n• riz"), ["Lait|1,5 L", "Pâtes", "Riz"])
        XCTAssertEqual(read("6x yaourts"), ["Yaourts|6"])
        XCTAssertEqual(read(" , ,"), [])
    }

    func testTheRightAisle() {
        let expected: [String: GroceryAisle] = [
            "Tomates": .produce, "Pommes de terre": .produce, "Ail": .produce, "Baguettes": .bakery, "Steak haché": .fish, "Lait": .dairy, "Œufs": .dairy, "Pâtes": .pantry, "Pâte à tartiner": .pantry,
            "Sel": .pantry, "Thé": .pantry, "Eau": .drinks, "Papier toilette": .hygiene, "Éponges": .home, "Pizza": .frozen, "Glace vanille": .frozen, "Lait de coco": .pantry, "Câble USB": .other, "Beurre": .dairy
        ]
        for (name, aisle) in expected { XCTAssertEqual(Groceries.aisle(name), aisle, name) }
        let sections: [Groceries.Section] = Groceries.sections(Groceries.read("pizza, lait, tomates, beurre"))
        XCTAssertEqual(sections.map { $0.aisle }, [.produce, .dairy, .frozen], "Les surgelés en dernier")
        XCTAssertEqual(sections[1].items.map { $0.name }, ["Lait", "Beurre"])
    }

    func testTheSameItemAddsUp() {
        var items: [GroceryItem] = Groceries.added(Groceries.read("lait, tomates"), to: [])
        items = Groceries.added(Groceries.read("2 laits, tomate, sel"), to: items)
        XCTAssertEqual(items.map { $0.name }, ["Lait", "Tomates", "Sel"])
        XCTAssertEqual(items[0].amount, "3")
        items[1].isTaken = true
        items = Groceries.added(Groceries.read("tomates"), to: items)
        XCTAssertFalse(items[1].isTaken, "Redemandé, il ressort du caddie")
    }

    func testPayingRemembers() {
        var data: GroceryData = GroceryData(items: Groceries.read("lait, pain"))
        data.items[0].isTaken = true
        data = Groceries.paid(data, now: now)
        XCTAssertEqual(data.items.map { $0.name }, ["Pain"])
        XCTAssertEqual(data.bought["lait"], [now])
    }

    func testItGuessesWhatIsMissing() {
        XCTAssertEqual(Groceries.ideas(GroceryData(items: Groceries.read("lait")), now: now, calendar: cal), ["Pain", "Œufs", "Pâtes", "Fruits", "Yaourts"])
        var data: GroceryData = GroceryData()
        data.bought = ["lait": [day(-14), day(-7)], "sel": [day(-90), day(-10)], "cafe": [day(-60), day(-50)], "riz": [day(-3)], "pain": [day(-5), day(-3)]]
        data.names = ["lait": "Lait", "pain": "Pain de mie"]
        XCTAssertEqual(Groceries.ideas(data, now: now, calendar: cal), ["Pain de mie", "Lait"], "Le sel attend, le café est oublié, le riz n'a pas de rythme")
        XCTAssertEqual(Groceries.rhythm([day(-9), day(-9), day(-6), day(0)], calendar: cal), 6)
        XCTAssertNil(Groceries.rhythm([day(-1)], calendar: cal))
    }

    func testItShowsUpAtTheShop() {
        let data: GroceryData = GroceryData(items: Groceries.read("lait, pain, riz, sel, thé, eau, ail"))
        var facts: AppFacts = AppFacts()
        XCTAssertNil(Groceries.nudge(data, facts: facts, now: now, calendar: cal))
        facts.sessions = [SessionFact(activity: .shopping, start: nov17(17, 50), end: nil)]
        XCTAssertEqual(Groceries.nudge(data, facts: facts, now: now, calendar: cal)?.title, "7 articles à prendre")
        XCTAssertEqual(Groceries.nudge(data, facts: facts, now: now, calendar: cal)?.message, "Lait, Pain, Riz, Sel et 3 autres")
        XCTAssertNil(Groceries.nudge(GroceryData(), facts: facts, now: now, calendar: cal))
        facts.sessions = [SessionFact(activity: .work, start: nov17(14, 0), end: nil)]
        facts.shifts = [ShiftFact(start: nov17(14, 0), end: nov17(18, 30))]
        XCTAssertEqual(Groceries.nudge(data, facts: facts, now: now, calendar: cal)?.title, "Des courses en rentrant ?")
    }

    func testTheNotificationAndTheSearch() {
        XCTAssertEqual(Groceries.arrival(GroceryData()), "")
        XCTAssertEqual(Groceries.arrival(GroceryData(items: Groceries.read("lait, pain"))), "\nÀ prendre : Lait, Pain.")
        func typed(_ text: String) -> [String]? { return Groceries.typed(text)?.map { $0.name } }
        XCTAssertEqual(typed("acheter du lait et 2 pains"), ["Lait", "Pains"])
        XCTAssertEqual(typed("Courses : riz, sel"), ["Riz", "Sel"])
        XCTAssertEqual(typed("plus de café"), ["Café"])
        XCTAssertEqual(typed("ajoute du lait"), ["Lait"])
        XCTAssertEqual(typed("on n'a plus de lait"), ["Lait"])
        XCTAssertNil(typed("note de français"))
        for other in ["courses 12", "courses samedi 10h 12h", "acheter un vélo 200 €", "acheter", "il faut combien d'heures ?", "il faut que je bosse samedi 14h 18h"] { XCTAssertNil(typed(other), other) }
    }

    func testTheSharedTextFollowsTheAisles() {
        XCTAssertEqual(Groceries.share(Groceries.read("pizza, 2 baguettes, tomates")), "Tomates\nBaguettes, 2\nPizza")
    }
}
