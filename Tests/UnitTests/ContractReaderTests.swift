import XCTest
@testable import PersonalLifeTracker

/// Contrats inventés, écrits comme de vrais modèles : phrases longues, tournures variées.
final class ContractReaderTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date? {
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    func testStudentPermanentContract() {
        let r: ContractReading = ContractReader.read(text: """
        CONTRAT DE TRAVAIL À DURÉE INDÉTERMINÉE À TEMPS PARTIEL
        Entre les soussignés :
        La société SUPERETTE DU CANAL, SAS au capital de 10 000 €, dont le siège est à Rouen,
        Et Camille Exemple, demeurant à Rouen.
        Article 1 : Le salarié est engagé à compter du 1er septembre 2026 en qualité d'employé polyvalent.
        Article 2 : Le contrat ne deviendra définitif qu'à l'issue d'une période d'essai de deux mois.
        Article 3 : La durée hebdomadaire de travail est fixée à 12 heures, réparties du vendredi au dimanche.
        Le planning est remis au salarié sept jours avant.
        Article 4 : Le taux horaire brut est de 12,31 € ; les heures du dimanche sont majorées de 20 %.
        Article 5 : Le salarié bénéficie de 2,5 jours ouvrables de congés payés par mois. Une pause de 20 minutes est prévue.
        Convention collective du commerce de détail alimentaire, IDCC n° 2216. Préavis selon la convention.
        """, calendar: calendar)
        XCTAssertEqual(r.kind, .cdi)
        XCTAssertEqual(r.employer, "Superette du Canal")
        XCTAssertEqual(r.start, day(2026, 9, 1))
        XCTAssertNil(r.end)
        XCTAssertEqual(r.weeklyHours, 12)
        XCTAssertEqual(r.hourlyRate, 12.31)
        XCTAssertEqual(r.trialEnd, day(2026, 10, 31))
        XCTAssertEqual(r.idcc, 2216)
        XCTAssertEqual(r.present, ["rate", "hours", "trial", "pause", "notice", "leaveNotice", "convention", "leave", "premium"])
        XCTAssertTrue(r.isContract)
    }

    func testFixedTermContractWithMonthlyPay() {
        let r: ContractReading = ContractReader.read(text: """
        Contrat à durée déterminée
        L'entreprise Boulangerie Martinot, 4 rue des Tests
        Le présent contrat est conclu du 15/06/2026 au 31/08/2026 inclus.
        Il comporte une période d'essai de 11 jours.
        Monsieur Exemple effectuera 151,67 heures par mois, soit 35 heures par semaine.
        Il percevra une rémunération mensuelle brute de 1 867,06 euros.
        Une indemnité de fin de contrat de 10 % sera versée. Congés payés selon la loi.
        """, calendar: calendar)
        XCTAssertEqual(r.kind, .cdd)
        XCTAssertEqual(r.employer, "Boulangerie Martinot")
        XCTAssertEqual(r.start, day(2026, 6, 15))
        XCTAssertEqual(r.end, day(2026, 8, 31))
        XCTAssertEqual(r.weeklyHours, 35)
        XCTAssertEqual(r.hourlyRate, 12.31)
        XCTAssertEqual(r.trialDays, 11)
        XCTAssertEqual(r.trialEnd, day(2026, 6, 25))
        XCTAssertTrue(r.present.contains("cddEnd"))
    }

    func testOtherWordings() {
        let seasonal: ContractReading = ContractReader.read(text: "Contrat de travail saisonnier. Prend effet le lundi 6 juillet 2026 et prendra fin le 30 août 2026. "
            + "Horaire : 17h30 par semaine. Salaire de 12,50 euros brut de l'heure.", calendar: calendar)
        XCTAssertEqual(seasonal.kind, .saisonnier)
        XCTAssertEqual(seasonal.start, day(2026, 7, 6))
        XCTAssertEqual(seasonal.end, day(2026, 8, 30))
        XCTAssertEqual(seasonal.weeklyHours, 17.5)
        XCTAssertEqual(seasonal.hourlyRate, 12.5)
        let monthly: ContractReading = ContractReader.read(text: "CDI. Embauchée à compter du 02.03.2027. Durée mensuelle de travail : 52 heures. "
            + "Salaire brut mensuel : 640,12 €. Temps d'essai d'un mois.", calendar: calendar)
        XCTAssertEqual(monthly.weeklyHours, 12)
        XCTAssertEqual(monthly.hourlyRate, 12.31)
        XCTAssertEqual(monthly.trialEnd, day(2027, 4, 1))
        let replacement: ContractReading = ContractReader.read(text: "CDD de remplacement. Le contrat prend effet le 01/12/2026. Horaire mensuel : 65 heures. "
            + "Salaire mensuel brut : 800,15 €. Essai de 1 mois renouvelable.", calendar: calendar)
        XCTAssertEqual(replacement.weeklyHours, 15)
        XCTAssertEqual(replacement.hourlyRate, 12.31)
        XCTAssertEqual(replacement.trialEnd, day(2026, 12, 31))
    }

    /// Tournures relevées dans des modèles courants : restauration rapide, grande surface, alternance.
    func testMoreRealLifeSentences() {
        let fast: ContractReading = ContractReader.read(text: "CONTRAT DE TRAVAIL À DURÉE INDÉTERMINÉE. Date d'embauche : 14/09/2026. "
            + "Durée du travail : la durée hebdomadaire moyenne est de 10 h. Taux horaire : 12,31 euros brut. Période d'essai : 2 mois.", calendar: calendar)
        XCTAssertEqual(fast.start, day(2026, 9, 14))
        XCTAssertEqual(fast.weeklyHours, 10)
        XCTAssertEqual(fast.hourlyRate, 12.31)
        XCTAssertEqual(fast.trialEnd, day(2026, 11, 13))
        let apprentice: ContractReading = ContractReader.read(text: "Contrat d'apprentissage. Date de début : 01/09/2026. Date de fin : 31/08/2028. "
            + "Durée hebdomadaire du travail : 35 heures.", calendar: calendar)
        XCTAssertEqual(apprentice.kind, .apprentissage)
        XCTAssertEqual(apprentice.start, day(2026, 9, 1))
        XCTAssertEqual(apprentice.end, day(2028, 8, 31))
        XCTAssertEqual(apprentice.weeklyHours, 35)
        let cut: ContractReading = ContractReader.read(text: "Il est engagé à compter du 3\noctobre 2026 pour une durée de travail de 15\nheures par semaine. "
            + "Horaire maximal : 48 heures par semaine.", calendar: calendar)
        XCTAssertEqual(cut.start, day(2026, 10, 3))
        XCTAssertEqual(cut.weeklyHours, 15)
    }

    func testNothingIsInvented() {
        let letter: ContractReading = ContractReader.read(text: "Bonjour, rendez-vous le 31 avril 2026 à 14 h pour en parler. Bonne journée.", calendar: calendar)
        XCTAssertEqual(letter, ContractReading())
        XCTAssertFalse(letter.isContract)
        // Une fiche de paie n'est pas un contrat.
        let slip: ContractReading = ContractReader.read(text: "BULLETIN DE PAIE Période du 01/11/2026 au 30/11/2026 Salaire de base 52,00 12,31 640,12 Net payé 505,00", calendar: calendar)
        XCTAssertFalse(slip.isContract)
    }

    private func read(_ text: String) -> ContractReading { return ContractReader.read(text: text, calendar: calendar) }

    func testShortBakeryContract() {
        let c = read("""
        CONTRAT DE TRAVAIL À DURÉE DÉTERMINÉE
        La société BOULANGERIE DES HALLES, SARL au capital de 8 000 €
        Il prend effet le lundi 4 janvier 2027 à 8 heures.
        Période d'essai : 1 jour par semaine, soit 2 jours.
        La durée du travail est fixée à 12 heures par semaine.
        Le salarié percevra une rémunération brute horaire de 12,31 euros.
        Convention collective nationale de la boulangerie-pâtisserie (IDCC 843)
        """)
        XCTAssertTrue(c.isContract)
        XCTAssertEqual(c.employer, "Boulangerie des Halles")
        XCTAssertEqual(c.hourlyRate, 12.31)
        XCTAssertEqual(c.trialDays, 2)
        XCTAssertEqual(c.idcc, 843)
    }

    func testAgencyAndApprenticeshipContracts() {
        let mission = read("CONTRAT DE MISSION TEMPORAIRE\nEntreprise de travail temporaire : INTERIM PLUS\nEntreprise utilisatrice : LOGISTIQUE OUEST\nMission du 05/01/2027 au 16/01/2027\nDurée hebdomadaire : 35 heures\nSalaire de référence : 12,50 € brut / heure\nPériode d'essai : 2 jours")
        XCTAssertTrue(mission.isContract)
        XCTAssertEqual(mission.employer, "Interim Plus")
        let learning = read("CONTRAT D'APPRENTISSAGE\nL'employeur : GARAGE MARTIN\nDate de début d'exécution du contrat : 01/09/2026\nDate de fin du contrat ou de la période d'apprentissage : 31/08/2028\nDurée hebdomadaire du travail : 35 heures 00 minutes\nConvention collective IDCC 1090")
        XCTAssertTrue(learning.isContract)
        XCTAssertEqual(learning.start, makeDate(calendar, 2026, 9, 1, 0, 0))
        XCTAssertEqual(learning.end, makeDate(calendar, 2028, 8, 31, 0, 0))
    }

    func testTrialCountedByTheWeek() {
        let base = "CONTRAT DE TRAVAIL À DURÉE DÉTERMINÉE\nDu 04/01/2027 au 14/02/2027\nDurée hebdomadaire : 10 heures\n"
        XCTAssertEqual(read(base + "La période d'essai est calculée à raison d'un jour par semaine.").trialDays, 6)
        XCTAssertEqual(read("CONTRAT DE TRAVAIL CDI\nA compter du 15.09.2026\nEssai : 1 mois").trialDays, 30)
    }

    /// Neuf façons d'écrire un contrat, chacune avec un piège.
    func testWordingsThatUsedToBeMissed() {
        func read(_ text: String) -> ContractReading { return ContractReader.read(text: text, calendar: calendar) }
        let burger = read("CONTRAT DE TRAVAIL A DUREE INDETERMINEE\nENTRE : La SARL BURGER DES HALLES, immatriculée au RCS\nembauché à compter du lundi 7 septembre 2026")
        XCTAssertEqual(burger.employer, "Burger des Halles")
        XCTAssertEqual(read("CONTRAT SAISONNIER\nLe Domaine des Pins SAS engage Monsieur Exemple").employer, "Le Domaine des Pins")
        XCTAssertEqual(read("Contrat de travail CDI étudiant\nEntre CoursPlus et Sam Exemple").employer, "CoursPlus")
        let paused = read("Contrat à durée indéterminée. Durée hebdomadaire de travail effectif de 9 heures 30 minutes, à laquelle s'ajoutent 28 minutes de pause. Rémunération mensuelle brute de 494,85 €.")
        XCTAssertEqual(paused.weeklyHours, 9.5)
        XCTAssertEqual(paused.hourlyRate, 12.02)
        XCTAssertEqual(read("AVENANT AU CONTRAT DE TRAVAIL. La durée hebdomadaire de travail est portée de 10 heures à 14 heures.").weeklyHours, 14)
        XCTAssertEqual(read("Contrat CDI. Rémunération : 18 € brut de l'heure").hourlyRate, 18)
        XCTAssertEqual(read("CONTRAT DE MISSION\nDurée hebdo : 35,00 h").weeklyHours, 35)
        XCTAssertEqual(read("CONTRAT D'APPRENTISSAGE\nDate de début d'exécution du contrat : 01 / 09 / 2026").start, day(2026, 9, 1))
        let years = read("CONTRAT D'APPRENTISSAGE\nDate de début d'exécution du contrat : 01/09/2026\nDate de fin du contrat : 31/08/2028\n1ère année, du 01/09/2026 au 31/08/2027 : 43 % du SMIC")
        XCTAssertEqual(years.end, day(2028, 8, 31))
        let extra = read("CONTRAT D'EXTRA (CDD D'USAGE)\nDate : samedi 14 novembre 2026\nTaux horaire : 13,50 € brut")
        XCTAssertTrue(extra.isContract)
        XCTAssertEqual(extra.start, day(2026, 11, 14))
        XCTAssertEqual(extra.end, day(2026, 11, 14))
    }

    func testConventionWrittenInWords() {
        XCTAssertEqual(read("Convention collective nationale de la restauration rapide.").convention, "restauration rapide")
        XCTAssertEqual(read("Convention collective du commerce de détail et de gros à prédominance alimentaire").convention,
                       "commerce de détail et de gros à prédominance alimentaire")
    }
}
