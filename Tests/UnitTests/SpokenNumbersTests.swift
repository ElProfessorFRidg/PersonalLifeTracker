import XCTest
@testable import PersonalLifeTracker

final class SpokenNumbersTests: XCTestCase {
    func testHoursInWords() {
        let said: [(String, String)] = [
            ("j'ai commencé à neuf heures", "j'ai commencé à 9 heures"),
            ("j'ai fini à vingt et une heures trente", "j'ai fini à 21 heures 30"),
            ("de quatorze heures à dix-huit heures", "de 14 heures à 18 heures"),
            ("de dix à dix-huit heures", "de 10 à 18 heures"),
            ("retard de quinze minutes", "retard de 15 minutes"),
            ("vingt-et-une heures quarante-cinq.", "21 heures 45."),
            ("à neuf heures cinq", "à 9 heures 05"),
            ("lundi neuf heures, mardi dix heures", "lundi 9 heures, mardi 10 heures"),
            ("à 9 heures trente", "à 9 heures 30"),
            ("de dix-neuf heures à une heure", "de 19 heures à 1 heure"),
            ("fini à une heure du matin", "fini à 1 heure du matin")
        ]
        for (line, read) in said { XCTAssertEqual(SpokenNumbers.digits(line), read, line) }
    }

    func testMoneyInWords() {
        XCTAssertEqual(SpokenNumbers.digits("quinze euros au resto"), "15 euros au resto")
        XCTAssertEqual(SpokenNumbers.digits("cent vingt euros"), "120 euros")
        XCTAssertEqual(SpokenNumbers.digits("douze euros cinquante de l'heure"), "12,50 euros de l'heure")
        XCTAssertEqual(SpokenNumbers.digits("12 euros 50"), "12,50 euros")
        XCTAssertEqual(SpokenNumbers.digits("payé 12 € 20 heures"), "payé 12 € 20 heures")
        XCTAssertEqual(SpokenNumbers.digits("j'ai eu douze sur vingt en philo"), "j'ai eu 12 sur 20 en philo")
        XCTAssertEqual(SpokenNumbers.digits("quatre-vingt-dix-neuf euros"), "99 euros")
        XCTAssertEqual(SpokenNumbers.digits("soixante-quinze euros"), "75 euros")
        XCTAssertEqual(SpokenNumbers.digits("deux mille cinq cents euros"), "2500 euros")
        XCTAssertEqual(SpokenNumbers.digits("trois cent quarante euros"), "340 euros")
    }

    func testTheRestStays() {
        for line in ["un de ces quatre", "deux trois heures", "une heure de pause", "j'ai six jours de repos", "neuf devoirs à rendre dans une heure", "le film dure des heures", "minuit", "ciné à deux, on part dans 10 minutes"] {
            XCTAssertEqual(SpokenNumbers.digits(line), line, line)
        }
    }

    func testHalvesAndQuarters() {
        let said: [(String, String)] = [
            ("samedi de neuf heures et demie à midi et demi", "samedi de 9h30 à 12h30"), ("à 21h moins le quart", "à 20h45"), ("à 18 h et quart", "à 18h15"),
            ("minuit et demie", "0h30"), ("à dix heures moins dix", "à 9h50"), ("fini à minuit moins le quart", "fini à 23h45"),
            ("9h-17h moins 30 min de pause", "9h-17h moins 30 min de pause"), ("8h moins vingt minutes de pause", "8h moins 20 minutes de pause"),
            ("une heure et demie de pause", "une heure et demie de pause"), ("un quart d'heure", "un quart d'heure")
        ]
        for (line, read) in said { XCTAssertEqual(SpokenNumbers.digits(line), read, line) }
    }

    func testClockHoursGetShort() {
        XCTAssertEqual(SpokenNumbers.short("de 10 heures à 19 heures 30"), "de 10h à 19h30")
        XCTAssertEqual(SpokenNumbers.short("à 9 heures"), "à 9h")
        XCTAssertEqual(SpokenNumbers.short("il manque 3 heures"), "il manque 3 heures")
        XCTAssertEqual(SpokenNumbers.short("3 heures 50 euros"), "3 heures 50 euros")
    }
}
