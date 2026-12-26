import XCTest
@testable import PersonalLifeTracker

/// Plannings d'équipe rangés autrement qu'en « noms à gauche, jours en haut ». Prénoms inventés.
final class SpreadsheetShapesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    /// « 18: 9-17 » par créneau, puis les prénoms lus.
    private func read(_ csv: String, _ name: String = "Lina") -> (slots: [String], people: [String]) {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        guard case .table(let table) = SpreadsheetPlanning.read(SpreadsheetSheet(csv: csv), names: [name], now: now, calendar: cal) else { return (["liste"], []) }
        let slots: [String] = table.shifts.map { "\(cal.component(.day, from: $0.day)): \($0.startMinutes / 60)-\($0.endMinutes / 60)" }
        return (slots, table.rowNames)
    }

    /// Les jours en rangées, une colonne par personne : jamais les heures d'un collègue.
    func testPeopleInColumns() {
        let csv: String = "Date;Lina;Karim\n18/01;9h-17h;12h-20h\n19/01;12h-20h;Repos\n20/01;Repos;9h-13h"
        XCTAssertEqual(read(csv).slots, ["18: 9-17", "19: 12-20"])
        XCTAssertEqual(read(csv, "Karim").slots, ["18: 12-20", "20: 9-13"])
        XCTAssertEqual(read(csv).people, ["Lina", "Karim"])
        // « Poste » n'est pas une personne : la feuille reste comme elle est.
        XCTAssertEqual(read("Date;Horaire;Poste\nLundi 18/01;9h-17h;Caisse\nMardi 19/01;12h-20h;Rayon\nMercredi 20/01;9h-13h;Caisse").slots,
                       ["18: 9-17", "19: 12-20", "20: 9-13"])
    }

    func testStartAndEndInTheTitle() {
        let csv: String = "Nom,Lundi début,Lundi fin,Mardi début,Mardi fin\nLina,9:00,17:00,12:00,20:00\nKarim,12:00,20:00,,"
        XCTAssertEqual(read(csv).slots, ["18: 9-17", "19: 12-20"])
        XCTAssertEqual(read(csv, "Karim").slots, ["18: 12-20"])
    }

    func testDatesWithoutDayNames() {
        let csv: String = ";18/01/2027;19/01/2027;20/01/2027\nLina;M;S;R\nKarim;S;M;M\nM = 6h-14h;;;\nS = 14h-22h;;;"
        XCTAssertEqual(read(csv).slots, ["18: 6-14", "19: 14-22"])
    }

    /// « Matin » dans une case est un code quand la légende en donne les heures.
    func testMorningAsACode() {
        let grid: String = "Nom;Lundi 18;Mardi 19;Mercredi 20\nLina;Matin;Soir;Repos\nKarim;Soir;Matin;Matin"
        XCTAssertEqual(read(grid + "\nMatin = 6h-14h;;;\nSoir = 14h-22h;;;").slots, ["18: 6-14", "19: 14-22"])
        XCTAssertEqual(read(grid + "\nLégende;;;\nMatin;6h-14h;;\nSoir;14h-22h;;").people, ["Lina", "Karim"])
    }

    /// Deux colonnes par jour, le nom du jour écrit une seule fois.
    func testMorningAndAfternoonColumns() {
        let csv: String = "Nom;Lundi 18;;Mardi 19;;Mercredi 20;\n;Matin;Après-midi;Matin;Après-midi;Matin;Après-midi\nLina;9h-12h;14h-18h;;14h-18h;9h-12h;\nKarim;;14h-18h;9h-12h;;9h-12h;14h-18h"
        XCTAssertEqual(read(csv).slots, ["18: 9-12", "18: 14-18", "19: 14-18", "20: 9-12"])
        XCTAssertEqual(read(csv, "Karim").slots, ["18: 14-18", "19: 9-12", "20: 9-12", "20: 14-18"])
    }
}
