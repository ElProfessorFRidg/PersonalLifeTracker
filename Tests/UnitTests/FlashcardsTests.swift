import XCTest
@testable import PersonalLifeTracker

final class FlashcardsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private var now: Date { return nov17(18, 0) }
    private var today: Date { return nov17(0, 0) }

    private func card(_ front: String, subject: String = "SVT", box: Int = 0, due: Date? = nil) -> Flashcard {
        return Flashcard(id: front, subject: subject, front: front, back: "x", box: box, due: due ?? today)
    }

    private func day(_ offset: Int) -> Date { return cal.date(byAdding: .day, value: offset, to: today)! }

    func testALineIsACard() {
        func pair(_ text: String) -> [String] { return Flashcards.read(text).pairs.flatMap { [$0.front, $0.back] } }
        XCTAssertEqual(pair("mitose = division d'une cellule"), ["mitose", "division d'une cellule"])
        XCTAssertEqual(pair("dog : chien"), ["dog", "chien"])
        XCTAssertEqual(pair("dog: chien"), ["dog", "chien"])
        XCTAssertEqual(pair("Capitale du Pérou ? Lima"), ["Capitale du Pérou ?", "Lima"])
        XCTAssertEqual(pair("chat\tcat"), ["chat", "cat"])
        XCTAssertEqual(pair("f'(x) = 2x : la dérivée"), ["f'(x)", "2x : la dérivée"])
        XCTAssertEqual(pair("porte-clés - keyring"), ["porte-clés", "keyring"])
        XCTAssertEqual(pair("porte-clés"), [], "Un trait d'union ne coupe pas")
        XCTAssertEqual(pair("à 14:30"), [])
    }

    func testAPastedListKeepsWhatItCannotRead() {
        let reading: Flashcards.Reading = Flashcards.read("dog = chien\n\nles animaux\ncat = chat\nvide =")
        XCTAssertEqual(reading.pairs.count, 2)
        XCTAssertEqual(reading.left, ["les animaux", "vide ="])
    }

    func testTheSameQuestionIsNotAddedTwice() {
        let pairs: [Flashcards.Pair] = [Flashcards.Pair(front: "Dog", back: "chien"), Flashcards.Pair(front: "cat", back: "chat"), Flashcards.Pair(front: "cat", back: "minou")]
        XCTAssertEqual(Flashcards.added(pairs, subject: "SVT", to: [card("dog")], now: now, calendar: cal).map { $0.front }, ["cat"])
        XCTAssertEqual(Flashcards.added(pairs, subject: "Anglais", to: [card("dog")], now: now, calendar: cal).count, 2)
    }

    func testAKnownCardWaitsLonger() {
        var one: Flashcard = card("a")
        var waits: [Int] = []
        for _ in 0..<6 {
            one = Flashcards.answered(one, knew: true, exam: nil, now: now, calendar: cal)
            waits.append(cal.dateComponents([.day], from: today, to: one.due).day ?? -1)
        }
        XCTAssertEqual(waits, [1, 3, 7, 16, 16, 16])
        one = Flashcards.answered(one, knew: false, exam: nil, now: now, calendar: cal)
        XCTAssertEqual(one.box, 2)
        XCTAssertEqual(one.due, today, "Ratée, elle reste pour aujourd'hui")
    }

    func testNothingComesBackAfterTheExam() {
        let known: Flashcard = card("a", box: 3)
        XCTAssertEqual(Flashcards.answered(known, knew: true, exam: day(5), now: now, calendar: cal).due, day(4))
        XCTAssertEqual(Flashcards.answered(known, knew: true, exam: day(1), now: now, calendar: cal).due, day(16), "La veille, c'est aujourd'hui : elle est vue")
        XCTAssertEqual(Flashcards.answered(known, knew: true, exam: day(60), now: now, calendar: cal).due, day(16))
    }

    func testAMissedCardComesBackSoon() {
        XCTAssertEqual(Flashcards.queue(["a", "b", "c", "d", "e"], after: "a", knew: true), ["b", "c", "d", "e"])
        XCTAssertEqual(Flashcards.queue(["a", "b", "c", "d", "e"], after: "a", knew: false), ["b", "c", "d", "a", "e"])
        XCTAssertEqual(Flashcards.queue(["a"], after: "a", knew: false), ["a"])
    }

    func testTheOldestFirst() {
        let cards: [Flashcard] = [card("a", box: 2), card("b", due: day(-2)), card("c", due: day(1)), card("d", subject: "Anglais")]
        XCTAssertEqual(Flashcards.waiting(cards, now: now, calendar: cal).map { $0.id }, ["b", "d", "a"])
        XCTAssertEqual(Flashcards.waiting(cards, subject: "Anglais", now: now, calendar: cal).map { $0.id }, ["d"])
        XCTAssertEqual(Flashcards.piles(cards), [3, 0, 1, 0, 0])
        XCTAssertEqual(Flashcards.subjects(cards), ["SVT", "Anglais"])
        XCTAssertEqual(Flashcards.nextDay(cards), day(-2))
        XCTAssertEqual(Flashcards.minutes(1), 1)
        XCTAssertEqual(Flashcards.minutes(20), 4)
    }

    func testItSpeaksUpAtTheRightTime() {
        let few: [Flashcard] = [card("a"), card("b")]
        XCTAssertNil(Flashcards.nudge(cards: few, tomorrow: [], exam: nil, now: now, calendar: cal))
        XCTAssertEqual(Flashcards.nudge(cards: few, tomorrow: ["SVT"], exam: nil, now: now, calendar: cal)?.title, "SVT demain")
        XCTAssertEqual(Flashcards.nudge(cards: few, tomorrow: [], exam: day(10), now: now, calendar: cal)?.title, "2 fiches à revoir")
        XCTAssertEqual(Flashcards.nudge(cards: (0..<6).map { card("\($0)") }, tomorrow: [], exam: nil, now: now, calendar: cal)?.message, "1 min")
        XCTAssertNil(Flashcards.nudge(cards: few, tomorrow: ["SVT"], exam: nil, now: nov17(23, 30), calendar: cal))
        XCTAssertNil(Flashcards.nudge(cards: [card("a", due: day(2))], tomorrow: ["SVT"], exam: nil, now: now, calendar: cal))
    }
}
