import Foundation

struct CVSchool: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var title: String
    var place: String = ""
    var period: String = ""
}

/// Ce que tu ajoutes à un employeur que l'app connaît déjà.
struct CVJob: Codable, Equatable {
    var role: String = ""
    var missions: String = ""
}

/// Tout ce qui ne se devine pas. Reste sur l'iPhone.
struct CVData: Codable, Equatable {
    var name: String = ""
    /// Ce que tu cherches.
    var headline: String = ""
    var phone: String = ""
    var email: String = ""
    var city: String = ""
    /// Nil : la formation devinée depuis l'examen choisi.
    var schools: [CVSchool]? = nil
    var languages: String = ""
    var assets: String = ""
    var hobbies: String = ""
    var tint: Int = 0
    var jobs: [String: CVJob] = [:]
    /// Employeurs laissés hors du CV.
    var hidden: [String] = []

    static func load() -> CVData {
        let file: JSONFileStore<CVData> = ArgentStore.file("cv")
        return file.load(defaultValue: CVData())
    }

    func save() {
        let file: JSONFileStore<CVData> = ArgentStore.file("cv")
        file.save(self)
    }
}

struct CVEntry: Equatable, Identifiable {
    let id: String
    let role: String
    let place: String
    let period: String
    let missions: String
    /// Lu dans tes contrats et tes sessions, pas saisi à la main.
    let isMeasured: Bool
}

/// La feuille prête à dessiner. Pur.
struct CVSheet: Equatable {
    static let tints: Int = 5
    /// Au-delà, la page déborde.
    static let maxJobs: Int = 5
    static let maxSchools: Int = 3

    var name: String = ""
    var headline: String = ""
    var contacts: [String] = []
    var jobs: [CVEntry] = []
    var schools: [CVSchool] = []
    var languages: [String] = []
    var assets: [String] = []
    var hobbies: [String] = []
    var tint: Int = 0

    init(data: CVData, jobs: [CVEntry], guessedName: String?, guessedSchool: CVSchool?) {
        name = CVSheet.clean(data.name).isEmpty ? guessedName ?? "" : CVSheet.clean(data.name)
        headline = CVSheet.clean(data.headline)
        contacts = [data.phone, data.email, data.city].map { CVSheet.clean($0) }.filter { !$0.isEmpty }
        self.jobs = Array(jobs.prefix(CVSheet.maxJobs))
        schools = Array((data.schools ?? [guessedSchool].compactMap { $0 }).prefix(CVSheet.maxSchools))
        languages = CVSheet.items(data.languages)
        assets = CVSheet.items(data.assets)
        hobbies = CVSheet.items(data.hobbies)
        tint = max(0, min(CVSheet.tints - 1, data.tint))
    }

    /// Peu de lignes : le texte grandit pour remplir la feuille. Beaucoup : il rétrécit un peu, tout tient.
    var textScale: Double {
        // La plus grande taille qui tient : en grandissant, les lignes se coupent plus tôt.
        for step in stride(from: 28, to: 17, by: -1) {
            let scale: Double = Double(step) / 20
            if height(at: scale) <= 640 { return scale }
        }
        return 0.85
    }

    /// Hauteur du texte sous le bandeau, mesurée sur les captures : une ligne compte 48 caractères à taille normale.
    private func height(at scale: Double) -> Double {
        func lines(_ text: String, _ width: Double, atMost limit: Int) -> Double {
            return Double(min(limit, Int((Double(text.count) * scale / width).rounded(.up))))
        }
        let job: Double = jobs.reduce(0) { (sum: Double, one: CVEntry) -> Double in
            let title: Double = max(1, lines(one.role, 42, atMost: 2))
            let place: Double = max(1, lines("\(one.place), \(one.period)", 48, atMost: 2))
            return sum + 19 + 17 * title + 14 * place + 14.5 * lines(one.missions, 48, atMost: 3)
        }
        let school: Double = schools.reduce(0) { (sum: Double, one: CVSchool) -> Double in
            return sum + 31 + 17 * max(1, lines(one.title, 42, atMost: 2))
        }
        let blocks: [[String]] = [contacts, languages, assets, hobbies]
        let side: Double = blocks.reduce(0) { $0 + 48 + 24 * Double(min(8, max(1, $1.count))) }
        return scale * max(100 + job + school, side)
    }

    /// Ce qui empêche encore de l'envoyer, le plus gênant d'abord. Nil : il est prêt.
    var missing: String? {
        if name.isEmpty { return "ton nom" }
        if contacts.isEmpty { return "un téléphone ou un e-mail" }
        if let job = jobs.first(where: { $0.role.isEmpty }) { return job.place.isEmpty ? "ton poste" : "ton poste chez \(job.place)" }
        if jobs.isEmpty && schools.isEmpty { return "une expérience ou une formation" }
        return nil
    }

    var fileName: String {
        let safe: String = name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: " ")
        return safe.isEmpty ? "CV.pdf" : "CV \(safe).pdf"
    }

    static func clean(_ text: String) -> String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// « Anglais B2, espagnol » : un élément par virgule ou par ligne, la première lettre en majuscule.
    static func items(_ text: String) -> [String] {
        return text.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { DonneesText.capitalized(clean($0)) }.filter { !$0.isEmpty }
    }

    // MARK: Expériences

    /// Tes employeurs connus, en cours d'abord. `sessions` : tes sessions de taf finies et confirmées, par employeur.
    static func measured(contracts: [ContractFact], sessions: [String: [SessionFact]], data: CVData, now: Date, calendar: Calendar) -> [CVEntry] {
        var names: [String] = []
        for name in contracts.filter({ $0.start <= now }).compactMap({ $0.employerName }) + sessions.keys.sorted() where !name.isEmpty && !names.contains(name) {
            names.append(name)
        }
        var found: [(entry: CVEntry, start: Date, end: Date?)] = []
        for name in names where !data.hidden.contains(name) {
            let own: [ContractFact] = contracts.filter { $0.employerName == name && $0.start <= now }
            let done: [Date] = (sessions[name] ?? []).map { $0.start }
            guard let start = (own.isEmpty ? done : own.map { $0.start }).min() else { continue }
            var end: Date? = nil
            if own.isEmpty {
                // Sans contrat noté, 45 jours sans y aller : c'est fini.
                if let last = done.max(), now.timeIntervalSince(last) > 45 * 86_400 { end = last }
            } else if !own.contains(where: { $0.end == nil }), let last = own.compactMap({ $0.end }).max(), last < now {
                end = last
            }
            let job: CVJob = data.jobs[name] ?? CVJob()
            let entry: CVEntry = CVEntry(id: name, role: clean(job.role).isEmpty ? defaultRole(own.last?.kind) : clean(job.role), place: name,
                                         period: period(from: start, to: end, calendar: calendar), missions: clean(job.missions), isMeasured: true)
            found.append((entry, start, end))
        }
        return found.sorted { (a, b) -> Bool in
            let first: Date = a.end ?? .distantFuture, second: Date = b.end ?? .distantFuture
            return first != second ? first > second : a.start > b.start
        }.map { $0.entry }
    }

    static func typed(_ past: [CTExperience]) -> [CVEntry] {
        return past.map { CVEntry(id: $0.id.uuidString, role: clean($0.role), place: clean($0.organisation), period: clean($0.period), missions: clean($0.missions), isMeasured: false) }
    }

    private static func defaultRole(_ kind: ContractKind?) -> String {
        switch kind {
        case .stage?: return "Stage"
        case .apprentissage?: return "Alternance"
        default: return ""
        }
    }

    /// « Depuis septembre 2025 », « Juin à août 2025 », « Juillet 2025 ».
    static func period(from start: Date, to end: Date?, calendar: Calendar) -> String {
        func month(_ date: Date) -> String { return DonneesText.months[calendar.component(.month, from: date) - 1] }
        let year: Int = calendar.component(.year, from: start)
        guard let end = end else { return "Depuis \(month(start)) \(year)" }
        let last: Int = calendar.component(.year, from: end)
        if year != last { return "\(DonneesText.capitalized(month(start))) \(year) à \(month(end)) \(last)" }
        if month(start) == month(end) { return "\(DonneesText.capitalized(month(start))) \(year)" }
        return "\(DonneesText.capitalized(month(start))) à \(month(end)) \(year)"
    }

    // MARK: Formation

    /// L'examen choisi dit ton diplôme et son année.
    static func school(from period: ExamPeriod?, now: Date, calendar: Calendar) -> CVSchool? {
        guard let period = period, BacRules.isBac(period) else { return nil }
        let year: Int = calendar.component(.year, from: period.endDay)
        return CVSchool(id: "guess", title: period.title.lowercased().hasPrefix("bac") ? period.title : "Bac \(period.title)", place: "",
                        period: period.endDay < now ? "\(year)" : "En cours, \(year)")
    }
}
