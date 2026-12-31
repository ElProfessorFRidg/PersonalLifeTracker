import Foundation

struct BackupNudgeState: Equatable {
    var hasFolder: Bool
    var lastSuccess: Date?
}

/// Messages d'Accueil du groupe : un au plus par module, seulement quand il y a quelque chose à faire.
enum DonneesNudges {
    static let backupMinSessions: Int = 5
    static let backupOldDays: Int = 7

    static func all(facts: AppFacts, active: Set<String>, backup: BackupNudgeState, now: Date, calendar: Calendar) -> [ModuleNudge] {
        var list: [ModuleNudge] = []
        if active.contains("data_trust"), let n = endOfMonth(facts, now: now, calendar: calendar) { list.append(n) }
        if active.contains("folder_backup"), let n = backupNudge(facts, state: backup, now: now, calendar: calendar) { list.append(n) }
        if active.contains("break_in"), let n = breakIn(facts, now: now, calendar: calendar) { list.append(n) }
        return list
    }

    /// Deux derniers jours du mois et trois premiers du suivant : c'est là que les heures partent à l'employeur.
    private static func endOfMonth(_ facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let current: DateInterval = FactPeriods.month(now, calendar: calendar)
        let day: Int = calendar.component(.day, from: now)
        let count: Int = FactPeriods.days(in: current, calendar: calendar).count
        let month: DateInterval
        if day <= 3 { month = FactPeriods.month(now, calendar: calendar, offset: -1) }
        else if day >= count - 1 { month = current }
        else { return nil }
        let waiting: Int = facts.sessions.filter { (s: SessionFact) -> Bool in
            return s.activity == .work && s.end != nil && s.start >= month.start && s.start < month.end
                && (!s.isConfirmed || DataTrustRules.isDoubtful(s, base: facts.base, calendar: calendar))
        }.count
        if waiting == 0 { return nil }
        let c: DateComponents = calendar.dateComponents([.year, .month], from: month.start)
        return ModuleNudge(id: "data_trust-\(c.year ?? 0)-\(c.month ?? 0)", moduleID: "data_trust", priority: 70, symbol: "checkmark.shield",
                           tone: .work, title: DonneesText.plural(waiting, "session à vérifier", "sessions à vérifier"),
                           message: "Avant d'envoyer tes heures de \(DonneesText.months[max(0, min(11, (c.month ?? 1) - 1))]).")
    }

    private static func backupNudge(_ facts: AppFacts, state: BackupNudgeState, now: Date, calendar: Calendar) -> ModuleNudge? {
        if !state.hasFolder {
            if facts.sessions.count < backupMinSessions { return nil }
            return ModuleNudge(id: "folder_backup-setup", moduleID: "folder_backup", priority: 40, symbol: "folder.badge.plus",
                               title: "Tes heures ne sont que sur ce téléphone", message: "Choisis un dossier, je m'occupe du reste.")
        }
        guard let last = state.lastSuccess else { return nil }
        let age: Int = SnapshotPlan.ageInDays(of: last, now: now, calendar: calendar)
        if age < backupOldDays { return nil }
        let c: DateComponents = calendar.dateComponents([.year, .weekOfYear], from: now)
        return ModuleNudge(id: "folder_backup-old-\(c.year ?? 0)-\(c.weekOfYear ?? 0)", moduleID: "folder_backup", priority: 60, symbol: "externaldrive.badge.exclamationmark",
                           tone: .danger, title: "Sauvegarde en retard", message: "La dernière date d'il y a \(age) jours.")
    }

    /// Une fois par jour au plus : l'identifiant contient la date.
    private static func breakIn(_ facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let state: BreakInState = BreakInRules.state(sessions: facts.sessions, events: [], now: now, calendar: calendar)
        if state.isFinished || state.questions.isEmpty { return nil }
        let n: Int = state.questions.count
        return ModuleNudge(id: "break_in-\(DonneesText.shortDate(now, calendar: calendar))", moduleID: "break_in", priority: 50, symbol: "leaf",
                           title: n > 1 ? "\(n) arrivées à confirmer" : "1 arrivée à confirmer", message: "Ça m'apprend à mieux te suivre. 10 secondes.")
    }
}
