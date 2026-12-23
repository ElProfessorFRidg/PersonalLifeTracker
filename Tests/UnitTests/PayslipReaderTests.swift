import XCTest
@testable import PersonalLifeTracker

/// Fiches de paie inventées.
final class PayslipReaderTests: XCTestCase {
    /// Une rangée du tableau : le libellé puis les colonnes.
    private func row(_ index: Int, _ label: String, _ columns: String...) -> [OCRTextLine] {
        let y: Double = 0.1 + Double(index) * 0.02
        return [OCRTextLine(text: label, minX: 0.05, minY: y, width: 0.35, height: 0.012)]
            + columns.enumerated().map { OCRTextLine(text: $0.element, minX: 0.45 + Double($0.offset) * 0.12, minY: y + 0.001, width: 0.08, height: 0.012) }
    }

    func testFullSlip() {
        let lines = row(0, "BULLETIN DE PAIE") + row(1, "Période du 01/11/2026 au 30/11/2026")
            + row(2, "Salaire de base", "65,00", "12,0200", "781,30") + row(3, "Heures complémentaires 10 %", "4,00", "13,2220", "52,89")
            + row(4, "Majoration dimanche", "3,50", "2,4040", "8,41") + row(5, "Prime de fin d'année", "50,00")
            + row(6, "SALAIRE BRUT", "892,60") + row(7, "Sécurité sociale plafonnée", "892,60", "6,90", "61,59")
            + row(8, "Cumul brut", "9 120,44") + row(9, "Montant net social", "702,10")
            + row(10, "Net à payer avant impôt sur le revenu", "698,25") + row(11, "Net payé", "698,25")
        let reading: PayslipReading = PayslipReader.read(lines)
        XCTAssertEqual(reading.month, 11)
        XCTAssertEqual(reading.year, 2026)
        XCTAssertTrue(reading.isPayslip)
        XCTAssertEqual(reading.slip, ArgentPayslip(paidMinutes: 69 * 60, rate: 12.02, baseCents: 78130, majorationCents: 841,
                                                   premiumCents: 5000, grossCents: 89260, netCents: 69825))
    }

    func testNetInABoxBelowAndThousands() {
        let lines = row(0, "Bulletin de salaire décembre 2026") + row(1, "SALAIRE DE BASE", "151,67", "12,02", "1 823,07")
            + row(2, "Absence non rémunérée", "-7,00", "12,02", "-84,14") + row(3, "TOTAL BRUT", "1 738,93")
            + [OCRTextLine(text: "NET A PAYER AVANT IMPOT", minX: 0.6, minY: 0.5, width: 0.25, height: 0.012),
               OCRTextLine(text: "1.376,20 €", minX: 0.65, minY: 0.52, width: 0.1, height: 0.012)]
        let reading: PayslipReading = PayslipReader.read(lines)
        XCTAssertEqual(reading.month, 12)
        XCTAssertEqual(reading.slip.paidMinutes, Int((144.67 * 60).rounded()))
        XCTAssertEqual(reading.slip.baseCents, 182307)
        XCTAssertEqual(reading.slip.grossCents, 173893)
        XCTAssertEqual(reading.slip.netCents, 137620)
        XCTAssertNil(reading.slip.premiumCents)
    }

    func testNetPaidGivesTheTaxBack() {
        let lines = row(0, "Impôt sur le revenu prélevé à la source", "700,00", "1,00", "7,00") + row(1, "Net payé", "693,00")
        XCTAssertEqual(PayslipReader.read(lines).slip.netCents, 70000)
    }

    func testHoursThatDoNotMatchStayEmpty() {
        let slip: ArgentPayslip = PayslipReader.read(row(0, "Salaire de base", "65,00", "12,02", "999,99")).slip
        XCTAssertNil(slip.paidMinutes)
        XCTAssertNil(slip.baseCents)
    }

    func testAnotherPaperGivesNothing() {
        XCTAssertTrue(PayslipReader.read(row(0, "Planning de la semaine", "9h00", "17h00")).isEmpty)
        XCTAssertFalse(PayslipReader.read(row(0, "Net payé", "693,00")).isPayslip)
        XCTAssertEqual(PayslipReader.numbers("01/11/2026  12,50  1 234,56"), [12.5, 1234.56])
    }

    /// 12,31 € x 65 h = 800,15 € : 15 h par semaine. 12,31 € x 151,67 h = 1 867,06 € : 35 h. Un mois incomplet ne donne rien.
    func testContractHoursComeFromTheMonthlyBase() {
        func weekly(_ rate: Double?, _ cents: Int?) -> Double? {
            var reading: PayslipReading = PayslipReading()
            reading.slip.rate = rate
            reading.slip.baseCents = cents
            return reading.weeklyHours
        }
        XCTAssertEqual(weekly(12.31, 80_015), 15)
        XCTAssertEqual(weekly(12.31, 186_706), 35)
        XCTAssertNil(weekly(12.31, 61_550))
        XCTAssertNil(weekly(nil, 80_015))
        XCTAssertNil(weekly(0.55, 80_015))
    }
}
