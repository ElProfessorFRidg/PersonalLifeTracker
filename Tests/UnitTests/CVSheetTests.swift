import XCTest
@testable import PersonalLifeTracker

final class CVSheetTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date { return makeDate(cal, year, month, day, 9, 0) }

    func testContractsBecomeEntries() {
        let now: Date = day(2026, 12, 25)
        let contracts: [ContractFact] = [
            ContractFact(kind: .saisonnier, start: day(2025, 7, 1), end: day(2025, 8, 31), employerName: "Camping"),
            ContractFact(start: day(2026, 9, 14), employerName: "Magasin"),
            ContractFact(kind: .stage, start: day(2024, 12, 2), end: day(2025, 1, 10), employerName: "Atelier"),
            ContractFact(start: day(2027, 2, 1), employerName: "Plus tard")
        ]
        var data: CVData = CVData()
        data.jobs = ["Magasin": CVJob(role: " Employé libre-service ", missions: "Caisse")]
        let list: [CVEntry] = CVSheet.measured(contracts: contracts, sessions: [:], data: data, now: now, calendar: cal)
        XCTAssertEqual(list.map { $0.place }, ["Magasin", "Camping", "Atelier"])
        XCTAssertEqual(list.map { $0.period }, ["Depuis septembre 2026", "Juillet à août 2025", "Décembre 2024 à janvier 2025"])
        XCTAssertEqual(list.map { $0.role }, ["Employé libre-service", "", "Stage"])
        data.hidden = ["Camping"]
        XCTAssertEqual(CVSheet.measured(contracts: contracts, sessions: [:], data: data, now: now, calendar: cal).count, 2)
    }

    func testSessionsAloneAreEnough() {
        let old: [SessionFact] = [SessionFact(start: day(2026, 6, 3), end: day(2026, 6, 3)), SessionFact(start: day(2026, 6, 20), end: day(2026, 6, 20))]
        func period(_ now: Date) -> String? {
            return CVSheet.measured(contracts: [], sessions: ["Ferme": old], data: CVData(), now: now, calendar: cal).first?.period
        }
        XCTAssertEqual(period(day(2026, 7, 1)), "Depuis juin 2026")
        XCTAssertEqual(period(day(2026, 12, 1)), "Juin 2026")
    }

    func testWhatIsMissingIsSaidInOrder() {
        var data: CVData = CVData()
        let job: CVEntry = CVEntry(id: "a", role: "", place: "Magasin", period: "", missions: "", isMeasured: true)
        func sheet() -> CVSheet { return CVSheet(data: data, jobs: [job], guessedName: nil, guessedSchool: nil) }
        XCTAssertEqual(sheet().missing, "ton nom")
        XCTAssertEqual(sheet().fileName, "CV.pdf")
        data.name = "Léa Martin"
        XCTAssertEqual(sheet().missing, "un téléphone ou un e-mail")
        data.phone = "06 00 00 00 00"
        XCTAssertEqual(sheet().missing, "ton poste chez Magasin")
        XCTAssertEqual(sheet().fileName, "CV Léa Martin.pdf")
        let ready: CVSheet = CVSheet(data: data, jobs: [], guessedName: nil, guessedSchool: CVSchool(title: "Bac général"))
        XCTAssertNil(ready.missing)
        XCTAssertEqual(ready.schools.count, 1)
        data.schools = []
        XCTAssertEqual(CVSheet(data: data, jobs: [], guessedName: nil, guessedSchool: CVSchool(title: "Bac général")).missing, "une expérience ou une formation")
    }

    func testTextGrowsOnAnEmptyPageAndShrinksOnAFullOne() {
        func sheet(jobs: Int, missions: String) -> CVSheet {
            let all: [CVEntry] = (0..<jobs).map { CVEntry(id: "\($0)", role: "Vente", place: "Magasin", period: "2026", missions: missions, isMeasured: false) }
            return CVSheet(data: CVData(), jobs: all, guessedName: nil, guessedSchool: CVSchool(title: "Bac"))
        }
        XCTAssertEqual(sheet(jobs: 1, missions: "").textScale, 1.4)
        XCTAssertEqual(sheet(jobs: 5, missions: String(repeating: "a", count: 200)).textScale, 0.94, accuracy: 0.01)
        XCTAssertGreaterThan(sheet(jobs: 2, missions: "Caisse").textScale, sheet(jobs: 5, missions: "Caisse").textScale)
    }

    func testListsAndSchool() {
        XCTAssertEqual(CVSheet.items("anglais B2, espagnol\n , permis B"), ["Anglais B2", "Espagnol", "Permis B"])
        let period: ExamPeriod = ExamPeriod(title: "Bac général", startDay: day(2027, 6, 14), endDay: day(2027, 6, 30))
        XCTAssertEqual(CVSheet.school(from: period, now: day(2026, 12, 25), calendar: cal), CVSchool(id: "guess", title: "Bac général", period: "En cours, 2027"))
        XCTAssertEqual(CVSheet.school(from: period, now: day(2027, 8, 1), calendar: cal)?.period, "2027")
        XCTAssertNil(CVSheet.school(from: ExamPeriod(title: "Partiels", startDay: day(2027, 6, 14), endDay: day(2027, 6, 30)), now: day(2026, 12, 25), calendar: cal))
    }
}
