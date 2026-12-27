import Foundation

/// Tes vœux, gardés ici seulement : rien ne part vers Parcoursup.
struct ParcoursupData: Codable, Equatable {
    enum State: String, Codable, CaseIterable {
        case draft, confirmed, waiting, yes, no

        var title: String {
            switch self {
            case .draft: return "À confirmer"
            case .confirmed: return "Confirmé"
            case .waiting: return "En attente"
            case .yes: return "Proposition"
            case .no: return "Refus"
            }
        }
    }

    struct Wish: Codable, Equatable, Identifiable {
        var id: String = UUID().uuidString
        var name: String
        var state: State = .draft
        /// Les vœux en apprentissage ont leur propre limite de 10.
        var isApprentice: Bool = false
    }

    var wishes: [Wish] = []

    static func load() -> ParcoursupData {
        let file: JSONFileStore<ParcoursupData> = ArgentStore.file("parcoursup")
        return file.load(defaultValue: ParcoursupData())
    }

    func save() {
        let file: JSONFileStore<ParcoursupData> = ArgentStore.file("parcoursup")
        file.save(self)
    }
}

/// Une étape du calendrier.
struct ParcoursupStep: Identifiable, Equatable {
    let id: String
    let title: String
    /// Complète « 24 jours » : « avant l'ouverture des vœux ».
    let countdown: String
    let date: Date
    /// Vrai : après cette date, c'est trop tard.
    let isDeadline: Bool
}

/// Session 2027, à l'heure de Paris. Arrêté du 10 décembre 2026 et parcoursup.gouv.fr, lus le 25 décembre 2026.
enum Parcoursup {
    static let sourceURL: String = "https://www.legifrance.gouv.fr/jorf/id/JORFTEXT000055253305"
    static let limit: Int = 10

    static func steps(calendar: Calendar) -> [ParcoursupStep] {
        func step(_ id: String, _ title: String, _ countdown: String, _ year: Int, _ month: Int, _ day: Int, deadline: Bool = false) -> ParcoursupStep? {
            let parts: DateComponents = DateComponents(year: year, month: month, day: day, hour: deadline ? 23 : 0, minute: deadline ? 59 : 0)
            return calendar.date(from: parts).map { ParcoursupStep(id: id, title: title, countdown: countdown, date: $0, isDeadline: deadline) }
        }
        return [
            step("map", "Carte des formations", "avant la carte des formations", 2026, 12, 17),
            step("open", "Inscription et vœux ouverts", "avant l'ouverture des vœux", 2027, 1, 18),
            step("wishes", "Dernier jour pour tes vœux", "pour faire tes vœux", 2027, 3, 11, deadline: true),
            step("confirm", "Dernier jour pour confirmer", "pour confirmer tes vœux", 2027, 4, 1, deadline: true),
            step("answers", "Premières réponses", "avant les premières réponses", 2027, 6, 1),
            step("rank", "Dernier jour pour classer les vœux en attente", "pour classer tes vœux en attente", 2027, 6, 7, deadline: true),
            step("extra", "Phase complémentaire", "avant la phase complémentaire", 2027, 6, 10),
            step("results", "Résultats du bac", "avant les résultats du bac", 2027, 7, 6),
            step("end", "Fin des réponses", "avant la fin des réponses", 2027, 7, 10)
        ].compactMap { $0 }
    }

    static func next(now: Date, calendar: Calendar) -> ParcoursupStep? {
        return steps(calendar: calendar).first { $0.date > now }
    }

    static func days(to step: ParcoursupStep, now: Date, calendar: Calendar) -> Int {
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: step.date)).day ?? 0)
    }

    /// Part du chemin faite entre chaque étape et la suivante.
    static func progress(_ steps: [ParcoursupStep], now: Date) -> [Double] {
        return steps.indices.map { (index: Int) -> Double in
            guard index + 1 < steps.count else { return 0 }
            let length: Double = steps[index + 1].date.timeIntervalSince(steps[index].date)
            return min(1, max(0, now.timeIntervalSince(steps[index].date) / max(1, length)))
        }
    }

    /// Avant le 1er juin on confirme, après on reçoit des réponses.
    static func states(now: Date, calendar: Calendar) -> [ParcoursupData.State] {
        let isAnswering: Bool = steps(calendar: calendar).first { $0.id == "answers" }.map { now >= $0.date } ?? false
        return isAnswering ? [.waiting, .yes, .no] : [.draft, .confirmed]
    }

    /// Une étape déjà réglée ne sonne plus.
    static func isDone(_ step: ParcoursupStep, data: ParcoursupData) -> Bool {
        switch step.id {
        case "wishes": return data.wishes.filter { !$0.isApprentice }.count >= limit
        case "confirm": return !data.wishes.isEmpty && !data.wishes.contains { $0.state == .draft }
        case "rank": return !data.wishes.isEmpty && !data.wishes.contains { $0.state == .waiting || $0.state == .confirmed }
        default: return false
        }
    }

    private static func body(_ step: ParcoursupStep, data: ParcoursupData) -> String {
        switch step.id {
        case "wishes":
            let count: Int = data.wishes.count
            return count == 0 ? "Aucun vœu dans ta liste pour l'instant." : "\(DonneesText.plural(count, "vœu", "vœux")) dans ta liste."
        case "confirm":
            let left: [ParcoursupData.Wish] = data.wishes.filter { $0.state == .draft }
            return left.isEmpty ? "Un vœu non confirmé n'est pas examiné." : "À confirmer : " + left.prefix(3).map { $0.name }.joined(separator: ", ") + (left.count > 3 ? "..." : ".")
        case "rank": return "Classe ceux que tu veux garder en attente."
        case "open": return "Tu peux créer ton dossier et faire tes vœux."
        case "answers": return "Les formations commencent à répondre."
        case "results": return "Ensuite, inscris-toi dans la formation que tu as choisie."
        default: return "Regarde ton dossier."
        }
    }

    /// Une date limite : une semaine avant (le classement n'ouvre que trois jours avant) et la veille à 18 h, puis le jour même à midi. Une ouverture : le jour même à midi.
    static func reminders(data: ParcoursupData, now: Date, calendar: Calendar) -> [ModuleReminder] {
        var list: [ModuleReminder] = []
        for step in steps(calendar: calendar) where step.date > now || calendar.isDate(step.date, inSameDayAs: now) {
            if isDone(step, data: data) || ["extra", "end", "map"].contains(step.id) { continue }
            let moments: [(before: Int, hour: Int, title: String)] = step.isDeadline
                ? [step.id == "rank" ? (3, 12, "dans 3 jours") : (7, 18, "dans 7 jours"), (1, 18, "demain"), (0, 12, "ce soir à 23:59")]
                : [(0, 12, "c'est aujourd'hui")]
            for moment in moments {
                guard let day = calendar.date(byAdding: .day, value: -moment.before, to: calendar.startOfDay(for: step.date)),
                      let date = calendar.date(bySettingHour: moment.hour, minute: 0, second: 0, of: day), date > now else { continue }
                list.append(ModuleReminder(key: "\(step.id)-\(moment.before)", date: date, title: "Parcoursup : \(moment.title)",
                                           body: "\(step.title). \(body(step, data: data))"))
            }
        }
        return Array(list.sorted { $0.date < $1.date }.prefix(5))
    }

    /// Sur l'Accueil : la dernière semaine d'une date limite, puis le jour d'une ouverture.
    static func nudge(data: ParcoursupData, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let step = steps(calendar: calendar).first(where: { ($0.date > now || calendar.isDate($0.date, inSameDayAs: now)) && !isDone($0, data: data) }) else { return nil }
        let left: Int = days(to: step, now: now, calendar: calendar)
        guard left <= (step.isDeadline ? 7 : 1) else { return nil }
        let lead: String = left == 0 ? "Aujourd'hui" : (left == 1 ? "Demain" : "Dans \(left) jours")
        return ModuleNudge(id: "parcoursup-\(step.id)\(left <= 1 ? "-fin" : "")", moduleID: "parcoursup", priority: step.isDeadline ? (left <= 1 ? 90 : 70) : 40,
                           symbol: "signpost.right", tone: .study, title: step.title, message: "\(lead). \(body(step, data: data))")
    }
}
