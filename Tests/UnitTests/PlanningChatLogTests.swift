import XCTest
@testable import PersonalLifeTracker

/// Conversation copiée, annulation et changement d'une seule heure. Mercredi 23 décembre 2026 à 7 h.
final class PlanningChatLogTests: XCTestCase {
    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        c.locale = Locale(identifier: "fr_FR")
        return c
    }

    private var saturday: DateInterval {
        return DateInterval(start: makeDate(cal, 2026, 12, 26, 10, 0), end: makeDate(cal, 2026, 12, 26, 18, 0))
    }

    private func read(_ text: String, known: [DateInterval] = []) -> PlanningMessageParser.Result {
        let now: Date = makeDate(cal, 2026, 12, 23, 7, 0)
        return PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true, known: known)
    }

    private func lines(_ result: PlanningMessageParser.Result) -> [String] {
        return result.entries.map { (e: PlanningMessageParser.Entry) -> String in
            let hours: String = e.ranges.map { "\($0.startMinutes)-\($0.endMinutes)" }.joined(separator: "+")
            return "\(cal.component(.day, from: e.day))/\(cal.component(.month, from: e.day)) \(hours)"
        }
    }

    func testTheSendingDateIsNotAWorkDay() {
        let formats: [String] = ["[22/12/2026 14:03:12] Nolan: tu bosses samedi 10h-18h", "[14:03, 22/12/2026] Nolan: samedi 10h-18h",
                                 "22/12/2026 à 14:03 - Nolan: 10h-18h samedi", "22/12/2026, 14:03 - Nolan: 10h-18h samedi",
                                 "Nolan (22/12/2026 14:03) : samedi de 10h à 18h"]
        for text in formats { XCTAssertEqual(lines(read(text)), ["26/12 600-1080"], text) }
    }

    func testTomorrowCountsFromTheMessageAndTheLastWordWins() {
        let text: String = """
        [20/12/2026 18:22] Nolan: demain 9h-12h et mercredi 14h-18h
        [22/12/2026 09:10] Nolan: finalement mercredi 15h-19h
        [22/12/2026 09:12] Nolan: et jeudi 10h-14h
        [22/12/2026 09:15] Moi: ok pour moi
        """
        let result: PlanningMessageParser.Result = read(text)
        XCTAssertEqual(lines(result), ["23/12 900-1140", "24/12 600-840"])
        XCTAssertEqual(result.skippedLines, [])
    }

    func testDayAndHoursInTwoMessages() {
        XCTAssertEqual(lines(read("[22/12/2026 09:10] Nolan: Samedi\n[22/12/2026 09:10] Nolan: 10h-18h")), ["26/12 600-1080"])
    }

    func testAPlainMessageIsNotAConversation() {
        XCTAssertNil(PlanningChatLog.messages("26/12 : 10h-18h\nLundi : 9h-13h", calendar: cal))
        XCTAssertEqual(lines(read("26/12 : 10h-18h\n27/12 : 9h-13h")), ["26/12 600-1080", "27/12 540-780"])
    }

    func testNotNeededThatDay() {
        for text in ["Pas besoin de toi samedi, par contre dimanche 9h-13h", "tu bosses pas samedi, mais dimanche 9h-13h", "samedi c'est annulé, dimanche 9h-13h"] {
            let result: PlanningMessageParser.Result = read(text)
            XCTAssertEqual(lines(result), ["27/12 540-780"], text)
            XCTAssertEqual(result.cancelled, [makeDate(cal, 2026, 12, 26, 0, 0)], text)
        }
        let later: PlanningMessageParser.Result = read("[21/12/2026 09:10] Nolan: samedi 10h-18h\n[22/12/2026 09:10] Nolan: finalement pas besoin de toi samedi")
        XCTAssertTrue(later.entries.isEmpty)
        XCTAssertEqual(later.cancelled, [makeDate(cal, 2026, 12, 26, 0, 0)])
    }

    func testOneHourChangesTheKnownShift() {
        XCTAssertEqual(lines(read("Finalement tu commences à 11h samedi au lieu de 10h", known: [saturday])), ["26/12 660-1080"])
        XCTAssertEqual(lines(read("tu peux arriver 30 min plus tard samedi", known: [saturday])), ["26/12 630-1080"])
        XCTAssertEqual(lines(read("samedi 11h au lieu de 10h", known: [saturday])), ["26/12 660-1080"])
        XCTAssertEqual(lines(read("samedi tu fais 1h de plus", known: [saturday])), ["26/12 600-1140"])
        // « La fermeture » est le service du soir : 14 h n'est pas sa fin.
        XCTAssertEqual(lines(read("samedi tu fais la fermeture à 14h", known: [saturday])), [])
        XCTAssertEqual(lines(read("Samedi fermeture à 19h", known: [saturday])), ["26/12 600-1140"])
        XCTAssertEqual(lines(read("tu finis à 17h samedi", known: [saturday])), ["26/12 600-1020"])
        XCTAssertEqual(lines(read("Tu peux venir 1h plus tard samedi ?", known: [saturday])), ["26/12 660-1080"])
        XCTAssertEqual(lines(read("tu finis à 17h samedi")), [])
        XCTAssertEqual(lines(read("tu finis à 17h dimanche", known: [saturday])), [])
    }

    // MARK: Discussion exportée

    /// Une archive WhatsApp : une photo et « _chat.txt », avec ses marques invisibles.
    func testAnExportedChatIsRead() throws {
        let data: Data = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAIAHigml1lTTolBQAAAAMAAAAJAAAAcGhvdG8uanBn+3/jPwBQSwMEFAAAAAgAeKCaXYpHvFR8AAAAuwAAAAkAAABfY2hhdC50eHR71NAXbWSgb2ikb2RgZKZgYGllYGBlaBSr4J1YlJlrpfCooc8ntVghN7W4ODEdyCjOzytRSM7ITEsrOryymJcr2sgQWbOhAVA/XHNxYm5qSqaCoUGGrqFFBqZiI7Bin8y8RCuF/GyQvBFuw1IycxPzkjNSFSyBphkDTQMAUEsBAhQDFAAAAAgAeKCaXWVNOiUFAAAAAwAAAAkAAAAAAAAAAAAAAIABAAAAAHBob3RvLmpwZ1BLAQIUAxQAAAAIAHigml2KR7xUfAAAALsAAAAJAAAAAAAAAAAAAACAASwAAABfY2hhdC50eHRQSwUGAAAAAAIAAgBuAAAAzwAAAAAA"))
        let text: String = try XCTUnwrap(PlanningChatLog.exported(data, calendar: cal))
        XCTAssertEqual(lines(read(text)), ["26/12 600-1080", "27/12 540-780"])
        XCTAssertNil(PlanningChatLog.exported(Data([0x50, 0x4B, 3, 4]), calendar: cal))
    }

    /// Des mois de discussion : la fin compte, et le début ne ralentit rien.
    func testOnlyTheEndOfALongChatIsRead() {
        var chat: String = ""
        for index in 0..<4_000 { chat += "[\(1 + index / 300)/11/2026 10:00:00] Nolan: samedi 7h-8h \(index)\n" }
        chat += "[22/12/2026 09:10:00] Nolan: samedi 10h-18h\n"
        XCTAssertTrue(PlanningChatLog.isChat(chat, calendar: cal))
        XCTAssertLessThanOrEqual(PlanningChatLog.recent(chat, calendar: cal).count, 12_000)
        XCTAssertEqual(lines(read(chat)), ["26/12 600-1080"])
        XCTAssertEqual(PlanningChatLog.recent(String(repeating: "Lundi 9h-13h\n", count: 2_000), calendar: cal).prefix(12), "Lundi 9h-13h", "Un tableau garde son début")
    }
}
