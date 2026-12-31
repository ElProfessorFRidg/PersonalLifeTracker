import XCTest
@testable import PersonalLifeTracker

/// Des phrases et des fichiers absurdes, tirés au hasard (toujours les mêmes) : rien ne plante, et ce qui est lu tient debout.
final class NonsenseTests: XCTestCase {

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z: UInt64 = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        c.locale = Locale(identifier: "fr_FR")
        c.firstWeekday = 2
        return c
    }()

    private let bag: [String] = [
        "lundi", "mardi", "samedi", "dimanche", "demain", "hier", "ce soir", "cette nuit", "week-end", "en 8", "semaine", "S53", "le 31", "le 32", "31/02", "29/02/2027", "00/00",
        "99/99/9999", "1er janvier", "fin février", "9h", "9h-17h", "17h-9h", "25h", "99h99", "0h", "24h", "24h-24h", "12h30", "12:60", "h", "de", "à", "et", "au", "du", "sauf", "pas", "-", "–", "/",
        ":", ",", ";", ".", "?", "!", "(", ")", "«", "»", "\n", "\t", "0", "-1", "99999999999999999999", "1e309", "12,5", "12.5.5", "€", "euros", "%", "h de taf", "repos", "congé", "malade", "taf", "cours",
        "maths", "Tom", "Léa", "tu", "toi", "moi", "je", "j'ai", "fait", "combien", "quand", "gagné", "heures", "minutes", "mois", "année", "prochain", "dernier", "objectif", "permis", "dette", "dois", "doit",
        "acheté", "lait", "chef", "s'appelle", "numéro", "code", "casier", "midi", "minuit", "et demi", "moins le quart", "deux", "vingt et un", "mille", "million", "si", "commence", "finis", "remplace",
        "échange", "contrat", "taux", "smic", "brut", "net", "paie", "payé", "pourboire", "bus", "train", "pause", "👍", "é̀", "\u{200D}", "\u{00A0}", "🇫🇷", "ﬁ", "İ", "ß", "א", "a", "x"
    ]

    private func phrase(_ dice: inout Dice) -> String {
        return (0..<Int.random(in: 1...9, using: &dice)).map { _ in bag.randomElement(using: &dice)! }.joined(separator: Int.random(in: 0..<8, using: &dice) == 0 ? "" : " ")
    }

    private func life(_ now: Date) -> AppFacts {
        var facts: AppFacts = AppFacts()
        let shop: PlaceFact = PlaceFact(name: "Supérette", type: .taf, latitude: 48.85, longitude: 2.35)
        let boss: EmployerFact = EmployerFact(name: "Supérette")
        facts.places = [shop]
        facts.employers = [boss]
        facts.contracts = [ContractFact(kind: .cdi, start: now.addingTimeInterval(-90 * 86_400), weeklyHours: 13, employerID: boss.id)]
        facts.rates = [RateFact(contractID: facts.contracts[0].id, effective: now.addingTimeInterval(-90 * 86_400), hourlyGross: 12.51)]
        facts.sessions = (1...20).reversed().map { (i: Int) -> SessionFact in
            let start: Date = now.addingTimeInterval(Double(-i) * 3 * 86_400)
            return SessionFact(activity: i % 4 == 0 ? .education : .work, start: start, end: start.addingTimeInterval(4 * 3_600), placeID: shop.id)
        }
        facts.shifts = (1...6).map { (i: Int) -> ShiftFact in
            let start: Date = now.addingTimeInterval(Double(i) * 2 * 86_400)
            return ShiftFact(start: start, end: start.addingTimeInterval(3 * 3_600), placeID: shop.id, employerID: boss.id)
        }
        return facts
    }

    func testAnyPhraseIsReadOrRefusedNeverCrashes() {
        let now: Date = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18, minute: 7))!
        let facts: AppFacts = life(now)
        let week: Date = PlanningRules.weekStart(for: now, calendar: cal)
        var dice: Dice = Dice(state: 2026)
        var answered: Int = 0
        for _ in 0..<400 {
            let text: String = phrase(&dice)
            NonsenseTests.trace(text)
            let read: PlanningMessageParser.Result = PlanningMessageParser.read(text, week: week, calendar: cal, now: now, guessesWeek: true, names: ["Tom"], known: facts.shifts.map { DateInterval(start: $0.start, end: $0.end) })
            for entry in read.entries {
                XCTAssertTrue(entry.ranges.allSatisfy { (0...1_440).contains($0.startMinutes) && (0...2_880).contains($0.endMinutes) && $0.endMinutes != $0.startMinutes }, text)
                XCTAssertLessThan(abs(entry.day.timeIntervalSince(now)), 3 * 366 * 86_400, text)
            }
            let answer: AskAnswer = AskRules.answer(text, facts: facts, now: now, calendar: cal, netRatio: 79, money: { "\($0) €" })
            XCTAssertFalse(answer.text.isEmpty, text)
            XCTAssertNil(answer.text.range(of: "\\b(?:nan|inf)\\b", options: .regularExpression), "\(text) : \(answer.text)")
            if answer.understood { answered += 1 }
            _ = QuickWish.read(text, categories: ["Repas"], subjects: ["Maths"], facts: facts, isRunning: false, now: now, calendar: cal)
            if let leave = LeaveWish.read(text, now: now, calendar: cal) { XCTAssertLessThanOrEqual(leave.first, leave.last, text) }
            _ = ContractReader.read(text: text, calendar: cal)
            _ = ScheduleTextParser.parseCell(text)
            _ = ScheduleTextParser.parseRowTotal(text)
            _ = ScheduleTextParser.parseWeekTitle(text)
            _ = ScheduleTextParser.parseDateHeader(text)
        }
        XCTAssertGreaterThan(answered, 0)
    }

    func testScatteredWordsOnAPhotoNeverCrash() {
        let now: Date = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18))!
        var dice: Dice = Dice(state: 7)
        for _ in 0..<150 {
            let lines: [OCRTextLine] = (0..<Int.random(in: 0...40, using: &dice)).map { _ in
                OCRTextLine(text: phrase(&dice), minX: Double.random(in: 0...1, using: &dice), minY: Double.random(in: 0...1, using: &dice),
                            width: Double.random(in: 0...0.3, using: &dice), height: Double.random(in: 0...0.05, using: &dice))
            }
            NonsenseTests.trace(lines.map { $0.text }.joined(separator: "|"))
            let result: ScheduleParseResult = ScheduleReader.read(lines: lines, options: ScheduleParseOptions(names: ["Tom"], referenceDate: now, calendar: cal))
            XCTAssertLessThan(result.rowNames.count, 200)
            _ = PayslipReader.read(lines)
            _ = ContractReader.read(lines, calendar: cal)
            _ = TimetablePhotoReader.read(lines: lines)
        }
    }

    func testBrokenFilesNeverCrash() {
        let now: Date = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18))!
        var dice: Dice = Dice(state: 99)
        let ics: String = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:1\r\nDTSTART;TZID=Europe/Paris:20270104T090000\r\nDTEND:20270104T120000Z\r\nRRULE:FREQ=WEEKLY;UNTIL=20270601T000000Z;BYDAY=MO,WE\r\nEXDATE:20270111T090000\r\nSUMMARY:Maths\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        var read: Int = 0
        for _ in 0..<600 {
            var letters: [Character] = Array(ics)
            for _ in 0..<Int.random(in: 0...6, using: &dice) {
                let at: Int = Int.random(in: 0..<letters.count, using: &dice)
                switch Int.random(in: 0..<3, using: &dice) {
                case 0: letters.remove(at: at)
                case 1: letters.insert(contentsOf: phrase(&dice), at: at)
                default: letters[at] = Array("0919;:=T\n").randomElement(using: &dice)!
                }
            }
            NonsenseTests.trace(String(letters))
            read += ICSReader.read(String(letters), calendar: cal, now: now).items.count
            let junk: Data = Data((0..<Int.random(in: 0...400, using: &dice)).map { _ in UInt8.random(in: 0...255, using: &dice) })
            XCTAssertTrue(SpreadsheetReader.sheets(Data([0x50, 0x4B, 0x03, 0x04]) + junk).isEmpty)
        }
        XCTAssertGreaterThan(read, 0)
    }

    /// La phrase en cours, pour la retrouver si tout s'arrête.
    private static func trace(_ text: String) {
        guard let path = ProcessInfo.processInfo.environment["NONSENSE_TRACE"] else { return }
        try? text.write(toFile: path, atomically: false, encoding: .utf8)
    }
}
