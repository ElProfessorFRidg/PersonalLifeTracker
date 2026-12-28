import Foundation

// Logique pure : journal de contrat, contacts, stage, expériences, entretien, vérification avant signature.

struct CTJournalEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var date: Date
    var employerID: UUID? = nil
    var kind: String = "Note"
    var title: String
    var note: String = ""

    /// Une ligne tirée du contrat garde le même numéro d'un affichage à l'autre : la frise ne se redessine pas.
    func numbered(_ contract: UUID, _ rank: UInt8) -> CTJournalEntry {
        var copy: CTJournalEntry = self
        var bytes: uuid_t = contract.uuid
        bytes.15 ^= rank
        copy.id = UUID(uuid: bytes)
        return copy
    }
}

/// Où en est le contrat en cours : ce qui est passé, et ce qui reste s'il a une fin.
struct CTStanding: Equatable {
    let days: Int
    let caption: String
    /// Nil pour un CDI : rien à remplir.
    let share: Double?
}

struct CTContact: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var role: String = "Collègue"
    var phone: String = ""
    var note: String = ""
    var employerID: UUID? = nil
}

struct CTInternDay: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var date: Date
    var tasks: String = ""
    var skills: String = ""
    var difficulties: String = ""
    var learned: String = ""
    var validated: Bool = false
}

struct CTExperience: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: String
    var organisation: String
    var period: String = ""
    var missions: String = ""
}

enum ContratDocs {
    /// Dates clés tirées des contrats (début, fin d'essai, fin), ajoutées au journal sans être enregistrées.
    static func contractEntries(facts: AppFacts) -> [CTJournalEntry] {
        var result: [CTJournalEntry] = []
        for c in facts.contracts {
            let name: String = c.employerName ?? c.kind.title
            result.append(CTJournalEntry(date: c.start, employerID: c.employerID, kind: "Contrat", title: "Début : \(name)").numbered(c.id, 1))
            if let t = c.trialEnd {
                result.append(CTJournalEntry(date: t, employerID: c.employerID, kind: "Contrat", title: "Fin de période d'essai : \(name)").numbered(c.id, 2))
            }
            if let e = c.end {
                result.append(CTJournalEntry(date: e, employerID: c.employerID, kind: "Contrat", title: "Fin de contrat : \(name)").numbered(c.id, 3))
            }
        }
        return result
    }

    /// Heures de taf atteintes, le jour où elles l'ont été.
    static func milestones(facts: AppFacts, now: Date, calendar: Calendar) -> [CTJournalEntry] {
        guard let hours = Trophees.all(facts: facts, now: now, calendar: calendar).first(where: { $0.kind == .hours }) else { return [] }
        return zip(TropheeKind.hours.levels, hours.dates).filter { $0.0 >= 100 }.map { (level: Int, day: Date) -> CTJournalEntry in
            let mark: UUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(truncatingIfNeeded: level >> 8), UInt8(truncatingIfNeeded: level)))
            return CTJournalEntry(id: mark, date: day, kind: "Contrat", title: "\(level) h de taf")
        }
    }

    static func span(facts: AppFacts, now: Date, calendar: Calendar) -> CTStanding? {
        guard let contract = facts.job(on: now, calendar: calendar) else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        func days(_ from: Date, _ to: Date) -> Int {
            return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0)
        }
        let name: String = contract.employerName ?? contract.kind.title
        guard let end = contract.end else {
            return CTStanding(days: days(contract.start, today), caption: contract.employerName == nil ? "en poste, \(name)" : "chez \(name)", share: nil)
        }
        let left: Int = days(today, end)
        let whole: Int = max(1, days(contract.start, end))
        return CTStanding(days: left, caption: "avant la fin", share: min(1, max(0, 1 - Double(left) / Double(whole))))
    }

    static func journalText(_ entries: [CTJournalEntry], calendar: Calendar) -> String {
        return entries.sorted { $0.date < $1.date }.map { (e: CTJournalEntry) -> String in
            let year: Int = calendar.component(.year, from: e.date)
            let head: String = "\(Formatting.dayTitle(e.date, calendar: calendar)) \(year) · \(e.kind) · \(e.title)"
            return e.note.isEmpty ? head : head + "\n  " + e.note
        }.joined(separator: "\n")
    }

    /// Numéro nettoyé pour un lien tel: ou sms: (chiffres et + initial). Vide si rien d'exploitable.
    static func dialable(_ phone: String) -> String {
        var out: String = ""
        for ch in phone {
            if ch.isASCII && ch.isNumber { out.append(ch) } else if ch == "+" && out.isEmpty { out.append(ch) }
        }
        return out == "+" ? "" : out
    }

    static func lateMessage(arrival: Date, calendar: Calendar) -> String {
        return "Je vais arriver vers \(Formatting.clock(arrival, calendar: calendar)), pardon pour l'attente."
    }

    /// À qui écrire pour un retard : le responsable d'abord, sinon le premier contact avec un numéro.
    static func managerToWarn(_ contacts: [CTContact]) -> CTContact? {
        let reachable: [CTContact] = contacts.filter { !dialable($0.phone).isEmpty }
        return reachable.first(where: { $0.role == "Responsable" }) ?? reachable.first
    }

    /// Ouvre Messages avec le texte prêt. Rien ne part sans ton appui sur envoyer.
    static func messageURL(phone: String, text: String) -> URL? {
        let number: String = dialable(phone)
        if number.isEmpty { return nil }
        let encoded: String = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "sms:\(number)&body=\(encoded)")
    }

    static func internSheet(_ days: [CTInternDay], minutesByDay: [Date: Int], week: DateInterval, calendar: Calendar) -> String {
        var lines: [String] = ["Fiche d'activités, semaine du \(Formatting.dayTitle(week.start, calendar: calendar))"]
        var total: Int = 0
        for day in FactPeriods.days(in: week, calendar: calendar) {
            let minutes: Int = minutesByDay[day] ?? 0
            let entry: CTInternDay? = days.first(where: { calendar.isDate($0.date, inSameDayAs: day) })
            if minutes == 0 && entry == nil { continue }
            total += minutes
            lines.append("")
            lines.append("\(Formatting.dayTitle(day, calendar: calendar)) : \(Formatting.duration(minutes: minutes))")
            if let e = entry {
                if !e.tasks.isEmpty { lines.append("Tâches : \(e.tasks)") }
                if !e.skills.isEmpty { lines.append("Compétences : \(e.skills)") }
                if !e.difficulties.isEmpty { lines.append("Difficultés : \(e.difficulties)") }
                if !e.learned.isEmpty { lines.append("Appris : \(e.learned)") }
            }
        }
        lines.append("")
        lines.append("Total : \(Formatting.duration(minutes: total))")
        lines.append("")
        lines.append("Signature du tuteur : ______________________")
        return lines.joined(separator: "\n")
    }

    /// Phrase de CV : heures entières arrondies à l'inférieur, pour ne rien gonfler.
    static func experienceSentence(organisation: String, minutes: Int, first: Date, last: Date, calendar: Calendar) -> String {
        let months: Int = max(1, (calendar.dateComponents([.month], from: first, to: last).month ?? 0) + 1)
        return "\(minutes / 60) h de travail chez \(organisation), sur environ \(months) mois."
    }

    /// Texte d'un CV à partir des heures mesurées et des expériences ajoutées à la main.
    static func experienceExport(measured: [String], past: [CTExperience]) -> String {
        var lines: [String] = measured
        for e in past {
            // Un baby-sitting n'a pas d'entreprise.
            var line: String = [e.role, e.organisation].filter { !$0.isEmpty }.joined(separator: ", ")
            if !e.period.isEmpty { line += " (\(e.period))" }
            if !e.missions.isEmpty { line += " : \(e.missions)" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// Carnet complet pour le rapport de stage, du plus ancien au plus récent.
    static func internJournal(_ days: [CTInternDay], calendar: Calendar) -> String {
        var lines: [String] = ["Carnet de stage"]
        for e in days.sorted(by: { $0.date < $1.date }) {
            lines.append("")
            lines.append("\(Formatting.dayTitle(e.date, calendar: calendar)) \(calendar.component(.year, from: e.date))")
            if !e.tasks.isEmpty { lines.append("Tâches : \(e.tasks)") }
            if !e.skills.isEmpty { lines.append("Compétences : \(e.skills)") }
            if !e.difficulties.isEmpty { lines.append("Difficultés : \(e.difficulties)") }
            if !e.learned.isEmpty { lines.append("Appris : \(e.learned)") }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Entretien

    enum InterviewModel: String, CaseIterable, Identifiable {
        case hire
        case raise
        case hours
        case trial

        var id: String { rawValue }

        var title: String {
            switch self {
            case .hire: return "Embauche"
            case .raise: return "Augmentation"
            case .hours: return "Changer mes heures"
            case .trial: return "Fin d'essai"
            }
        }

        /// Pour un sélecteur à quatre segments : ne doit pas être tronqué.
        var shortTitle: String {
            switch self {
            case .hire: return "Embauche"
            case .raise: return "Salaire"
            case .hours: return "Heures"
            case .trial: return "Essai"
            }
        }
    }

    private static func decimal(_ value: Double) -> String {
        return String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// Un centime sous le SMIC se dit : « 0 % d'écart » le cacherait.
    private static func smicText(_ rate: Double) -> String {
        let cents: Int = Int((rate * 100).rounded()) - Int((ContratLaw.smicHourlyGross * 100).rounded())
        if cents < 0 { return "\(decimal(Double(-cents) / 100))\u{00A0}€ sous le SMIC" }
        if cents == 0 { return "au SMIC" }
        let percent: Int = Int((Double(cents) / ContratLaw.smicHourlyGross).rounded())
        return percent == 0 ? "juste au-dessus du SMIC" : "\(percent)\u{00A0}% au-dessus du SMIC"
    }

    /// Ce qu'on te demandera, du plus sûr au plus délicat.
    static let hireQuestions: [(id: String, title: String)] = [
        ("self", "Présente-toi en une minute"),
        ("why", "Pourquoi ici ?"),
        ("past", "Raconte ton dernier job"),
        ("good", "Trois qualités, avec une preuve"),
        ("bad", "Un point à améliorer"),
        ("rush", "Un gros coup de rush : tu fais quoi ?"),
        ("free", "Quand es-tu disponible ?"),
        ("ask", "Ta question pour eux")
    ]

    /// Tes preuves pour une embauche : ce que tes heures montrent déjà.
    static func hireFacts(facts: AppFacts, now: Date, calendar: Calendar) -> [String] {
        var counts: [TropheeKind: Int] = [:]
        for one in Trophees.all(facts: facts, now: now, calendar: calendar) { counts[one.kind] = one.count }
        func line(_ kind: TropheeKind, from least: Int, _ text: (Int) -> String) -> String? {
            let count: Int = counts[kind] ?? 0
            return count >= least ? text(count) : nil
        }
        return [
            line(.hours, from: 1) { "\(DonneesText.plural($0, "heure", "heures")) de travail \($0 == 1 ? "faite" : "faites")." },
            line(.onTime, from: 5) { "À l'heure \($0) fois." },
            line(.mornings, from: 3) { "\($0) débuts avant 8 h." },
            line(.evenings, from: 3) { "\($0) fins après 21 h." },
            line(.sundays, from: 2) { "\($0) dimanches travaillés." },
            line(.holidays, from: 2) { "\($0) jours fériés travaillés." },
            line(.both, from: 3) { "\($0) journées avec cours et travail." }
        ].compactMap { $0 }
    }

    static func interviewFacts(model: InterviewModel, facts: AppFacts, now: Date, calendar: Calendar) -> [String] {
        if model == .hire { return hireFacts(facts: facts, now: now, calendar: calendar) }
        var lines: [String] = []
        let contract: ContractFact? = facts.job(on: now, calendar: calendar)
        if let c = contract {
            let months: Int = calendar.dateComponents([.month], from: c.start, to: now).month ?? 0
            lines.append("Contrat \(c.kind.title) commencé il y a \(max(0, months)) mois.")
        }
        var weekly: [Int] = []
        for offset in -4 ... -1 {
            weekly.append(facts.minutes(in: FactPeriods.week(now, calendar: calendar, offset: offset), activity: .work, now: now, calendar: calendar))
        }
        // Une semaine vide (avant l'app, congé) n'est pas une semaine à 0 h.
        weekly = weekly.filter { $0 > 0 }
        if !weekly.isEmpty {
            let average: String = DonneesText.glued(Formatting.duration(minutes: weekly.reduce(0, +) / weekly.count))
            let span: String = weekly.count == 1 ? "\(average) la dernière semaine notée." : "Sur les \(weekly.count) dernières semaines notées : \(average) par semaine en moyenne."
            lines.append(span)
        }
        switch model {
        case .hire: break
        case .raise:
            if let c = contract, let rate = facts.hourlyGross(on: now, contract: c) {
                lines.append("Taux actuel : \(decimal(rate))\u{00A0}€ brut de l'heure, \(smicText(rate)) (\(decimal(ContratLaw.smicHourlyGross))\u{00A0}€).")
            }
        case .hours:
            if let c = contract, c.weeklyHours > 0, !weekly.isEmpty {
                let over: Int = weekly.filter { Double($0) > c.weeklyHours * 60 }.count
                lines.append("Quota du contrat : \(Formatting.duration(minutes: Int(c.weeklyHours * 60))). Dépassé \(DonneesText.plural(over, "semaine", "semaines")) sur \(weekly.count).")
            }
            lines.append("Un changement d'heures passe par un accord des deux côtés, à vérifier dans ton contrat.")
        case .trial:
            if let end = contract?.trialEnd {
                lines.append("Fin de période d'essai : \(Formatting.dayTitle(end, calendar: calendar)).")
            }
        }
        return lines
    }

    // MARK: Vérification avant signature

    static let checklist: [(id: String, title: String, question: String)] = [
        ("rate", "Taux horaire brut", "Quel est le taux horaire brut ?"),
        ("hours", "Heures et répartition", "Combien d'heures par semaine, et quels jours ?"),
        ("trial", "Période d'essai", "Y a-t-il une période d'essai, de quelle durée ?"),
        ("pause", "Pauses", "Comment sont organisées les pauses ?"),
        ("notice", "Délai de prévenance du planning", "Combien de temps à l'avance le planning est-il donné ?"),
        ("leaveNotice", "Préavis", "Quel préavis en cas de départ ?"),
        ("cddEnd", "Prime de fin de CDD", "Une prime de fin de contrat est-elle prévue ?"),
        ("maxHours", "Durées maximales", "Quelles sont les durées maximales par jour et par semaine ?"),
        ("convention", "Convention collective et IDCC", "Quelle convention collective s'applique (numéro IDCC) ?"),
        ("leave", "Congés", "Comment les congés sont-ils comptés et posés ?"),
        ("premium", "Majorations", "Quelles majorations pour le dimanche, les fériés, la nuit ?")
    ]

    /// nil : taux pas saisi. Vrai si le taux est sous le SMIC général.
    static func isBelowSmic(rate: Double?) -> Bool? {
        guard let r = rate, r > 0 else { return nil }
        return r < ContratLaw.smicHourlyGross - 0.0001
    }

    /// Maximum légal d'essai, en jours calendaires approximatifs, pour un CDD : 1 jour par semaine, 14 jours ou 1 mois.
    static func cddTrialMaxDays(start: Date, end: Date, calendar: Calendar) -> Int {
        let days: Int = (calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0) + 1
        let sixMonths: Date = calendar.date(byAdding: .month, value: 6, to: calendar.startOfDay(for: start)) ?? end
        let cap: Int = calendar.startOfDay(for: end) < sixMonths ? 14 : 31
        return min(cap, max(0, days / 7))
    }

    static func questionsDraft(statuses: [String: String]) -> String {
        let open: [String] = checklist.filter { (statuses[$0.id] ?? "check") != "present" }.map { "- \($0.question)" }
        if open.isEmpty { return "" }
        return "Bonjour,\nAvant de signer, pourriez-vous me préciser ces points ?\n" + open.joined(separator: "\n") + "\nMerci d'avance."
    }
}
