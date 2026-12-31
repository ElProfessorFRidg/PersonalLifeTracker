import XCTest
@testable import PersonalLifeTracker

/// Des textes abîmés, toujours les mêmes : chaque lecteur doit finir, sans planter ni tourner en rond.
final class ReadersSurviveTests: XCTestCase {

    private static let seeds: [String] = [
        "Salut ! Semaine prochaine : lundi 18h-21h + mardi repos, mer 9h30 à 12h, sam 28/12 de 14:00 a 20:00 merci",
        "Planning Léa S52\nLun 21 8:00-13:00 14:00-18:00\nMar 22 RH\nMer 23 M\nVen 25 FERIE\nSam 26 9h-12h30\nDim 27 0h-6h",
        "[24/12/2026 18:32:10] Marc: lundi 9h-12h + 14h-18h\n[24/12/2026 18:33] Léa: ok merci\n25/12/2026, 09:12 - Marc: finalement mardi 10h-15h aussi",
        "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nDTSTART;TZID=Europe/Paris:20261228T180000\r\nDTEND:20261228T170000Z\r\nRRULE:FREQ=WEEKLY;INTERVAL=0;COUNT=999999999\r\nEXDATE:20270111T180000\r\nDURATION:P999999999999D\r\nSUMMARY:Taf\\, caisse\r\nEND:VEVENT\r\nEND:VCALENDAR",
        "date;debut;fin;nom\n28/12/2026;18:00;21:00;Léa\n29/12/2026,9h,12h30,Marc\n2026-12-30;08:00;",
        "BULLETIN DE PAIE Periode du 01/12/2026 au 31/12/2026\nSalaire de base 56,33 12,51 704,69\nSalaire brut 752,85\nNET PAYE 595,12 EUR",
        "CONTRAT DE TRAVAIL du 1er septembre 2026 au 31 août 2027. Durée hebdomadaire : 13 heures. Période d'essai de 2 semaines. IDCC 2216",
        "tous les lundis 18h-21h jusqu'au 30 juin, une semaine sur deux le samedi, comme la semaine dernière sauf vendredi",
        "j'ai bossé hier de 18h à 21h avec 30 min de pause, note 12,50 € de courses, 15/20 en maths coef 4",
        "2 baguettes, lait x3, 500g de farine; œufs (12) , 1,5 L d'eau - pâtes",
        "24:00-00:00 99h99 0h 31/02/2026 -1h 25h61 1/1/0000 9999999999999999999h 88888888888888888888"
    ]
    private static let noise: [Character] = Array("0123456789hH:-/., \n\t()%€'àéœ+*;=TZ🙂\u{200D}")

    private func damaged(_ dice: inout Dice) -> String {
        var text: [Character] = Array(Self.seeds.randomElement(using: &dice) ?? "")
        for _ in 0..<Int.random(in: 0...12, using: &dice) {
            let at: Int = Int.random(in: 0...text.count, using: &dice)
            let to: Int = min(text.count, at + Int.random(in: 1...40, using: &dice))
            switch Int.random(in: 0..<4, using: &dice) {
            case 0: text.insert(Self.noise.randomElement(using: &dice) ?? " ", at: at)
            case 1: text.removeSubrange(at..<to)
            case 2: text.append(contentsOf: Array(text[at..<to]))
            default: text.insert(contentsOf: (Self.seeds.randomElement(using: &dice) ?? "").suffix(30), at: at)
            }
        }
        return String(text)
    }

    func testEveryReaderFinishes() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2026, 12, 26, 10, 0)
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: now.addingTimeInterval(-90_000), end: now.addingTimeInterval(-80_000))]
        facts.shifts = [ShiftFact(start: now.addingTimeInterval(3_600), end: now.addingTimeInterval(9_000), activity: .work)]
        var dice: Dice = Dice(state: 26_122_026)
        var read: Int = 0
        for _ in 0..<150 {
            let text: String = damaged(&dice)
            let lines: [OCRTextLine] = text.split(separator: "\n").enumerated().map { (index: Int, line: Substring) -> OCRTextLine in
                OCRTextLine(text: String(line), minX: 0.05, minY: Double(index) * 0.03, width: 0.8, height: 0.02)
            }
            _ = PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true)
            _ = ICSReader.read(text, calendar: cal, now: now)
            _ = EchCSVReader.read(text, calendar: cal, now: now, names: ["Léa"])
            _ = VoiceRules.parse(text, facts: facts, now: now, calendar: cal)
            _ = AskReading.read(text, facts: facts, categories: ["Repas"], subjects: ["Maths"], now: now, calendar: cal)
            _ = Groceries.read(text)
            _ = ContractReader.read(text: text, calendar: cal)
            _ = PayslipReader.read(lines)
            _ = ScheduleReader.read(lines: lines, options: ScheduleParseOptions(names: ["Léa"], referenceDate: now, calendar: cal))
            _ = TimetablePhotoReader.read(lines: lines)
            read += 1
        }
        XCTAssertEqual(read, 150)
    }
}
