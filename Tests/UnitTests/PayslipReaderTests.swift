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

    /// Une colonne de cumul, des heures complémentaires en « HC », une absence en négatif, un net décalé dessous.
    func testOtherLayouts() {
        let yearly = row(0, "Paie de novembre 2026", "Mois", "Cumul") + row(1, "Salaire de base", "60,67", "12,02", "729,25")
            + row(2, "SALAIRE BRUT", "729,25", "5 830,00") + row(3, "NET A PAYER", "577,40", "4 600,20")
        XCTAssertEqual(PayslipReader.read(yearly).slip.grossCents, 72925)
        XCTAssertEqual(PayslipReader.read(yearly).slip.netCents, 57740)
        let extra = row(0, "Salaire mensualisé", "104,00", "12,08", "1 256,32") + row(1, "HC majorées 10%", "6,00", "13,288", "79,73")
            + row(2, "Absence maladie", "14,00", "12,08", "-169,12") + row(3, "Net payé avant impôt", "940,33") + row(4, "Net payé", "920,33")
        XCTAssertEqual(PayslipReader.read(extra).slip.paidMinutes, 96 * 60)
        XCTAssertEqual(PayslipReader.read(extra).slip.netCents, 94033)
        let below = row(0, "Net à payer avant impôt sur le revenu") + [OCRTextLine(text: "803,10", minX: 0.8, minY: 0.12, width: 0.08, height: 0.012)]
        XCTAssertEqual(PayslipReader.read(below).slip.netCents, 80310)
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

    /// Heures rondes sans virgule, « salaire horaire », net payé.
    func testWholeHours() {
        let lines = row(0, "BULLETIN DE PAYE  du 1 au 30 septembre 2026") + row(1, "Salaire horaire", "80", "12,02", "961,60")
            + row(2, "Prime panier", "45,00") + row(3, "Total brut", "1006,60") + row(4, "Net à payer", "795,31")
        let found = PayslipReader.read(lines)
        XCTAssertEqual(found.slip.paidMinutes, 80 * 60)
        XCTAssertEqual(found.slip.rate, 12.02)
        XCTAssertEqual(found.slip.grossCents, 100_660)
        XCTAssertEqual(found.month, 9)
    }

    /// Logiciel anglais : « 1,986.88 », « Brut », « Net versé », période « 10/2026 ».
    func testEnglishNumbersAndShortLabels() {
        let lines = row(0, "Fiche de paie 10/2026") + row(1, "Appointements", "151.67", "13.10", "1,986.88") + row(2, "Brut", "2,018.32")
            + row(3, "Net avant impôt", "1,580.10") + row(4, "Net versé", "1,540.60")
        let found = PayslipReader.read(lines)
        XCTAssertTrue(found.isPayslip)
        XCTAssertEqual(found.weeklyHours, 35)
        XCTAssertEqual(found.slip.netCents, 158_010)
        XCTAssertEqual(found.month, 10)
        XCTAssertEqual(found.year, 2026)
    }

    func testAMonthAloneOnItsLine() {
        let body = row(3, "Heures normales", "43,33", "12,31", "533,39") + row(4, "Total brut", "533,39") + row(5, "Net payé", "425,10")
        let found = PayslipReader.read(row(0, "Bulletin de salaire") + row(1, "Novembre 2026") + body)
        XCTAssertEqual(found.month, 11)
        XCTAssertEqual(found.year, 2026)
        // Deux mois différents écrits seuls : rien n'est choisi.
        XCTAssertNil(PayslipReader.read(row(0, "Novembre 2026") + row(1, "Décembre 2026") + body).month)
    }

    /// Libellé jamais vu : la ligne se reconnaît parce que heures × taux = montant. Une majoration ne passe pas pour la base.
    func testUnknownBaseLabelIsFoundByTheMaths() {
        let lines = row(0, "Bulletin de salaire") + row(1, "Heures dimanche 25 %", "8,00", "12,02", "96,16") + row(2, "Tps réalisé", "48,50", "12,02", "582,97")
            + row(3, "Salaire brut", "679,13") + row(4, "Net à payer", "540,00")
        XCTAssertEqual(PayslipReader.read(lines).slip.paidMinutes, 2_910)
    }

    /// Intérim : une ligne d'heures par semaine. Resto : des heures majorées en plus.
    func testWeeklyLinesAddUp() {
        let agency = row(0, "BULLETIN DE PAIE du 01/12/2026 au 31/12/2026") + row(1, "Heures normales S49", "35,00", "12,50", "437,50")
            + row(2, "Heures normales S50", "28,00", "12,50", "350,00") + row(3, "Heures supplémentaires 25 %", "4,00", "15,625", "62,50")
            + row(4, "TOTAL BRUT", "850,00")
        XCTAssertEqual(PayslipReader.read(agency).slip.paidMinutes, 67 * 60)
        XCTAssertEqual(PayslipReader.read(agency).slip.baseCents, 78750)
        let diner = row(0, "Salaire mensuel", "86,00", "12,15", "1 044,90") + row(1, "Heures majorées 110 %", "2,00", "13,365", "26,73")
            + row(2, "Heures majorées dimanche", "4,00", "24,30", "97,20")
        XCTAssertEqual(PayslipReader.read(diner).slip.paidMinutes, 88 * 60)
        XCTAssertEqual(PayslipReader.read(diner).slip.baseCents, 104490)
    }
}
