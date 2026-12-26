import Foundation

/// Ce qu'un job donne en plus du salaire, et que personne ne dit.
enum JobPerkKind: String, Codable, CaseIterable, Identifiable {
    case health
    case checkup
    case training
    case studyLeave
    case bonus

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .health: return "Mutuelle"
        case .checkup: return "Visite médicale"
        case .training: return "Compte formation"
        case .studyLeave: return "Jours de révision"
        case .bonus: return "Prime d'activité"
        }
    }

    var symbol: String {
        switch self {
        case .health: return "cross.case.fill"
        case .checkup: return "stethoscope"
        case .training: return "graduationcap.fill"
        case .studyLeave: return "books.vertical.fill"
        case .bonus: return "eurosign.circle.fill"
        }
    }

    /// Une fois fait, le mot du tampon.
    var stamp: String {
        switch self {
        case .health: return "Réglé"
        case .checkup: return "Passée"
        case .training: return "Ouvert"
        case .studyLeave: return "Posés"
        case .bonus: return "Demandée"
        }
    }

    /// Ces deux-là te suivent d'un job à l'autre.
    var isPersonal: Bool { return self == .training || self == .bonus }

    /// Où ça se demande en ligne, quand ce n'est pas à l'employeur.
    var site: ContratSource? {
        switch self {
        case .training: return ContratSource(title: "Ouvrir Mon Compte Formation", url: "https://www.moncompteformation.gouv.fr")
        case .bonus: return ContratSource(title: "Simuler sur mesdroitssociaux.gouv.fr", url: "https://www.mesdroitssociaux.gouv.fr")
        case .health, .checkup, .studyLeave: return nil
        }
    }
}

struct JobPerk: Identifiable, Equatable {
    let kind: JobPerkKind
    let value: String
    let detail: String
    /// À demander maintenant. Faux : pas encore, ou pas dans ton cas.
    let isOpen: Bool
    /// Le chemin déjà fait vers le droit, de 0 à 1.
    var progress: Double? = nil
    let source: ContratSource

    var id: String { return kind.rawValue }
}

/// Mutuelle, visite, formation, révisions, prime d'activité, calculés sur ton contrat. Pur.
/// Relu le 26 décembre 2026 : service-public F20740, F34061, F10705, F33375 ; loi 2015-990 art. 296 ; Code du travail L6222-35.
enum JobPerks {
    static let yearCents: Int = 50_000
    static let maxCents: Int = 500_000
    static let fullWeekHours: Double = 35
    static let shortWeekHours: Double = 15
    static let studyDays: Int = 5
    static let studyStep: Int = 60

    /// Le contrat qui compte : un stage n'est pas un contrat de travail.
    static func applies(to contract: ContractFact) -> Bool { return contract.kind != .stage }

    /// Début chez cet employeur : un renouvellement ne fait pas repasser la visite.
    static func arrival(_ contract: ContractFact, contracts: [ContractFact], calendar: Calendar) -> Date {
        let same: [ContractFact] = contracts.filter { $0.id == contract.id || ($0.employerID != nil && $0.employerID == contract.employerID && applies(to: $0)) }
        return calendar.startOfDay(for: same.map { $0.start }.min() ?? contract.start)
    }

    static func age(birth: Date?, on day: Date, calendar: Calendar) -> Int? {
        return birth.flatMap { calendar.dateComponents([.year], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: day)).year }
    }

    // MARK: La liste

    /// `nets` : le net des trois derniers mois finis.
    static func list(contract: ContractFact, facts: AppFacts, birth: Date?, nets: [Int], now: Date, calendar: Calendar) -> [JobPerk] {
        if !applies(to: contract) { return [] }
        let years: Int? = age(birth: birth, on: now, calendar: calendar)
        return [
            checkup(contract, contracts: facts.contracts, birth: birth, now: now, calendar: calendar),
            health(contract, contracts: facts.contracts, now: now, calendar: calendar),
            studyLeave(contract, facts: facts, now: now, calendar: calendar),
            training(contract, contracts: facts.contracts, age: years, now: now, calendar: calendar),
            bonus(nets: nets, age: years, now: now, calendar: calendar)
        ]
    }

    // MARK: Mutuelle

    /// Trois mois au plus, ou quinze heures par semaine au plus : l'employeur peut verser une part de ta propre mutuelle.
    static func isSmall(_ contract: ContractFact, calendar: Calendar) -> Bool {
        if contract.weeklyHours > 0 && contract.weeklyHours <= shortWeekHours { return true }
        guard let end = contract.end, let limit = calendar.date(byAdding: .month, value: 3, to: calendar.startOfDay(for: contract.start)) else { return false }
        return calendar.startOfDay(for: end) < limit
    }

    /// La dispense se demande à l'arrivée : deux mois après, c'est souvent trop tard.
    private static func health(_ contract: ContractFact, contracts: [ContractFact], now: Date, calendar: Calendar) -> JobPerk {
        let since: Int = calendar.dateComponents([.day], from: arrival(contract, contracts: contracts, calendar: calendar), to: now).day ?? 0
        let small: Bool = isSmall(contract, calendar: calendar)
        return JobPerk(kind: .health, value: small ? "Une part payée par ton taf" : "Déjà couvert ? Refuse-la",
                       detail: small ? "Si t'as déjà ta mutuelle à toi. Sinon, celle du taf est payée au moins à moitié."
                           : "Par exemple par celle du taf d'un parent. Demande la dispense, dès l'arrivée si possible.",
                       isOpen: since < 60, source: ContratSource(title: "Refuser la mutuelle (service-public F20740)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F20740"))
    }

    // MARK: Visite

    /// Trois mois après l'arrivée, deux en alternance, avant le premier jour quand on est mineur.
    static func checkupLimit(_ contract: ContractFact, contracts: [ContractFact], birth: Date?, calendar: Calendar) -> Date {
        let start: Date = arrival(contract, contracts: contracts, calendar: calendar)
        if let years = age(birth: birth, on: start, calendar: calendar), years < 18 { return start }
        return calendar.date(byAdding: .month, value: contract.kind == .apprentissage ? 2 : 3, to: start) ?? start
    }

    private static func checkup(_ contract: ContractFact, contracts: [ContractFact], birth: Date?, now: Date, calendar: Calendar) -> JobPerk {
        let start: Date = arrival(contract, contracts: contracts, calendar: calendar)
        let limit: Date = checkupLimit(contract, contracts: contracts, birth: birth, calendar: calendar)
        let day: String = DonneesText.day(limit, calendar: calendar)
        let isLate: Bool = limit < calendar.startOfDay(for: now)
        let isNear: Bool = ArgentPeriod.addDays(-30, to: limit, calendar: calendar) <= now
        let value: String = limit == start ? "Avant ton premier jour" : (isLate ? "Elle était à faire avant le \(day)" : (calendar.isDate(limit, inSameDayAs: now) ? "Dernier jour aujourd'hui" : "Avant le \(day)"))
        return JobPerk(kind: .checkup, value: value, detail: "Payée comme du taf. Une visite de moins de 5 ans pour le même genre de poste peut suffire.",
                       isOpen: isNear, source: ContratSource(title: "Visite d'information (service-public F34061)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F34061"))
    }

    // MARK: Formation

    /// 500 € par an dès le mi-temps, au prorata en dessous. `last` : dernier jour compté.
    static func trainingCents(contracts: [ContractFact], year: DateInterval, until last: Date? = nil, calendar: Calendar) -> Int {
        let close: Date = last.map { min($0, year.end) } ?? year.end
        let total: Int = max(1, calendar.dateComponents([.day], from: year.start, to: year.end).day ?? 365)
        let hours: Double = contracts.filter { applies(to: $0) }.reduce(0) { (sum: Double, one: ContractFact) -> Double in
            let from: Date = max(year.start, calendar.startOfDay(for: one.start))
            let to: Date = min(close, one.end.map { ArgentPeriod.addDays(1, to: calendar.startOfDay(for: $0), calendar: calendar) } ?? close)
            if to <= from { return sum }
            let days: Int = calendar.dateComponents([.day], from: from, to: to).day ?? 0
            return sum + one.weeklyHours * Double(days) / Double(total)
        }
        let share: Double = hours / fullWeekHours
        if share >= 0.5 { return yearCents }
        // Au centime d'euro supérieur, sans qu'une poussière de calcul en ajoute un.
        return Int((share * Double(yearCents) - 0.000_1).rounded(.up))
    }

    private static func training(_ contract: ContractFact, contracts: [ContractFact], age: Int?, now: Date, calendar: Calendar) -> JobPerk {
        let source: ContratSource = ContratSource(title: "Compte formation (service-public F10705)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F10705")
        let opens: Int = contract.kind == .apprentissage ? 15 : 16
        if let age = age, age < opens {
            return JobPerk(kind: .training, value: "Dès \(opens) ans", detail: "De l'argent pour te former, crédité chaque année travaillée.", isOpen: false, source: source)
        }
        let year: DateInterval = FactPeriods.year(now, calendar: calendar)
        let first: Date = contracts.filter { applies(to: $0) }.map { $0.start }.min() ?? contract.start
        var all: Int = 0
        for offset in stride(from: -40, through: 0, by: 1) {
            let one: DateInterval = FactPeriods.year(now, calendar: calendar, offset: offset)
            if one.end > first { all = min(maxCents, all + trainingCents(contracts: contracts, year: one, calendar: calendar)) }
        }
        let own: Int = trainingCents(contracts: contracts, year: year, calendar: calendar)
        if all == 0 {
            return JobPerk(kind: .training, value: "Jusqu'à \(euros(yearCents)) par an", detail: "Selon tes heures : la moitié d'un temps plein suffit pour tout avoir.", isOpen: false, source: source)
        }
        let number: Int = calendar.component(.year, from: now)
        let credited: String = "Pour \(number), versé entre fin janvier et mi-juin \(number + 1)."
        return JobPerk(kind: .training, value: "≈\u{00A0}\(rounded(own)) cette année", detail: all > own ? "\(credited) Depuis le début : ≈\u{00A0}\(rounded(all))." : credited,
                       isOpen: true, source: source)
    }

    // MARK: Révisions

    static func workedDays(_ facts: AppFacts, since start: Date, now: Date, calendar: Calendar) -> Int {
        return Set(facts.sessions.filter { $0.activity == .work && $0.start >= start && $0.start <= now }.map { calendar.startOfDay(for: $0.start) }).count
    }

    private static func studyLeave(_ contract: ContractFact, facts: AppFacts, now: Date, calendar: Calendar) -> JobPerk {
        if contract.kind == .apprentissage {
            return JobPerk(kind: .studyLeave, value: "\(studyDays) jours payés", detail: "Dans le mois avant l'examen final, en plus de tes congés.", isOpen: true,
                           source: ContratSource(title: "Révisions en alternance (article L6222-35)", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000021342274"))
        }
        let source: ContratSource = ContratSource(title: "Révisions des étudiants (loi 2015-990, article 296)", url: "https://www.legifrance.gouv.fr/loda/article_lc/LEGIARTI000030981867")
        let done: Int = workedDays(facts, since: arrival(contract, contracts: facts.contracts, calendar: calendar), now: now, calendar: calendar)
        let rule: String = "Pas payés, dans le mois avant tes examens. Études supérieures seulement."
        if done < studyStep {
            return JobPerk(kind: .studyLeave, value: "Encore \(DonneesText.plural(studyStep - done, "jour", "jours")) de taf", detail: "Puis \(studyDays) jours. \(rule)", isOpen: false,
                           progress: Double(done) / Double(studyStep), source: source)
        }
        return JobPerk(kind: .studyLeave, value: "\(studyDays) jours", detail: rule, isOpen: true, source: source)
    }

    // MARK: Prime d'activité

    /// Étudiant ou alternant : 55 % du SMIC brut sur 169 h, chaque mois.
    static func bonusFloorCents(on day: Date, calendar: Calendar) -> Int {
        let smic: Int = SmicReference.hourlyGross(on: day, calendar: calendar).map { PayMath.roundedCents($0) } ?? SmicReference.hourlyGrossCents
        return smic * 169 * 55 / 100
    }

    private static func bonus(nets: [Int], age: Int?, now: Date, calendar: Calendar) -> JobPerk {
        let source: ContratSource = ContratSource(title: "Prime d'activité des étudiants (service-public F33375)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F33375")
        if let age = age, age < 18 {
            return JobPerk(kind: .bonus, value: "Dès 18 ans", detail: "La CAF complète les petits salaires.", isOpen: false, source: source)
        }
        let floor: Int = bonusFloorCents(on: now, calendar: calendar)
        let least: Int = nets.min() ?? 0
        if nets.count >= 3 && least > floor {
            return JobPerk(kind: .bonus, value: "Tu peux la demander", detail: "Tes trois derniers mois dépassent \(euros(floor)) net. La CAF calcule le montant.", isOpen: true, source: source)
        }
        return JobPerk(kind: .bonus, value: "Dès \(euros(floor)) net par mois", detail: "Trois mois de suite, si t'es étudiant ou en alternance. Études finies : plus de minimum.", isOpen: false,
                       progress: min(1, max(0, Double(least) / Double(floor))), source: source)
    }

    /// Une estimation, à l'euro.
    private static func rounded(_ cents: Int) -> String { return euros((cents + 50) / 100 * 100) }

    /// « 500 € », « 1 162,80 € » : les centimes seulement s'il y en a.
    static func euros(_ cents: Int) -> String {
        var units: String = "\(cents / 100)"
        if units.count > 3 { units.insert("\u{202F}", at: units.index(units.endIndex, offsetBy: -3)) }
        let rest: Int = cents % 100
        return units + (rest == 0 ? "" : (rest < 10 ? ",0\(rest)" : ",\(rest)")) + "\u{00A0}€"
    }

    // MARK: Le message

    /// Nil : ça se demande en ligne, pas au taf.
    static func message(_ kind: JobPerkKind, contract: ContractFact, formal: Bool, name: String, calendar: Calendar) -> String? {
        let body: String
        switch kind {
        case .health:
            let more: Bool = isSmall(contract, calendar: calendar)
            body = formal ? "J'ai déjà une mutuelle. Pourriez-vous m'envoyer le formulaire de dispense pour celle de l'entreprise\(more ? ", et me dire si j'ai droit au versement santé" : "") ? Merci d'avance."
                : "J'ai déjà une mutuelle. Tu peux m'envoyer le formulaire de dispense pour celle de la boîte\(more ? ", et me dire si j'ai droit au versement santé" : "") ? Merci !"
        case .checkup:
            body = formal ? "Je n'ai pas encore passé ma visite d'information et de prévention à la médecine du travail. Savez-vous quand elle est prévue ? Merci d'avance."
                : "J'ai pas encore passé ma visite à la médecine du travail. Tu sais quand elle est prévue ? Merci !"
        case .studyLeave:
            let law: String = contract.kind == .apprentissage ? "l'article L6222-35 du Code du travail" : "l'article 296 de la loi du 6 août 2015"
            body = formal ? "J'ai bientôt des examens et je voudrais prendre mes \(studyDays) jours de révision, prévus par \(law). Je peux vous envoyer les dates et ma convocation. Merci d'avance."
                : "J'ai bientôt des examens et je voudrais prendre mes \(studyDays) jours de révision (c'est \(law)). Je t'envoie les dates et ma convocation. Merci !"
        case .training, .bonus: return nil
        }
        return "\(formal ? "Bonjour," : "Salut,")\n\(body)\(formal && !name.isEmpty ? "\n\(name)" : "")"
    }

    // MARK: Pour toi

    /// À l'arrivée, la mutuelle : après, elle est déjà retirée. Puis la visite, une fois sa date passée.
    static func nudge(_ facts: AppFacts, data: JobPerksData, birth: Date?, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let contract = facts.contract(on: now, calendar: calendar), applies(to: contract) else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let start: Date = arrival(contract, contracts: facts.contracts, calendar: calendar)
        let since: Int = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        if since >= 0 && since < 21 && !data.isDone(.health, contract: contract.id) {
            return ModuleNudge(id: "job_perks-health-\(contract.id.uuidString)", moduleID: "job_perks", priority: 64, symbol: JobPerkKind.health.symbol,
                               title: "T'as déjà une mutuelle ?", message: "Refuse celle du taf maintenant : le message est prêt")
        }
        let limit: Date = checkupLimit(contract, contracts: facts.contracts, birth: birth, calendar: calendar)
        let late: Int = calendar.dateComponents([.day], from: limit, to: today).day ?? 0
        // Commencé mineur : la date est celle du premier jour, on laisse trois semaines pour la mutuelle.
        if late > 0 && since >= 21 && since < 200 && !data.isDone(.checkup, contract: contract.id) {
            return ModuleNudge(id: "job_perks-checkup-\(contract.id.uuidString)", moduleID: "job_perks", priority: 58, symbol: JobPerkKind.checkup.symbol,
                               title: "Ta visite médicale, c'est fait ?", message: "Elle était à faire avant le \(DonneesText.day(limit, calendar: calendar))")
        }
        return nil
    }
}

/// Ce que t'as déjà réglé.
struct JobPerksData: Codable, Equatable {
    var done: [String] = []

    static func key(_ kind: JobPerkKind, contract: UUID) -> String { return kind.isPersonal ? kind.rawValue : "\(kind.rawValue)-\(contract.uuidString)" }

    func isDone(_ kind: JobPerkKind, contract: UUID) -> Bool { return done.contains(JobPerksData.key(kind, contract: contract)) }

    mutating func toggle(_ kind: JobPerkKind, contract: UUID) {
        let key: String = JobPerksData.key(kind, contract: contract)
        if let index = done.firstIndex(of: key) { done.remove(at: index) } else { done.append(key) }
    }

    static func load() -> JobPerksData {
        let file: JSONFileStore<JobPerksData> = ArgentStore.file("job_perks")
        return file.load(defaultValue: JobPerksData())
    }

    func save() {
        let file: JSONFileStore<JobPerksData> = ArgentStore.file("job_perks")
        file.save(self)
    }
}
