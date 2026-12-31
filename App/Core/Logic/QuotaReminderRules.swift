import Foundation

/// « Plus que 2 h avant ton quota de la semaine », à la minute où ça arrive pendant la session (scénario AN). Pur.
enum QuotaReminderRules {
    /// Une session oubliée ne doit pas sonner le lendemain.
    static let horizon: TimeInterval = 12 * 3600

    /// `doneMinutes` : fait cette semaine, session en cours comprise. Un seuil déjà passé ne sonne plus : une seule fois par seuil.
    static func reminders(doneMinutes: Int, limitMinutes: Int, thresholds: [Int], now: Date) -> [ModuleReminder] {
        if limitMinutes <= 0 { return [] }
        return Set(thresholds).sorted(by: >).compactMap { (left: Int) -> ModuleReminder? in
            let wait: Int = limitMinutes - left - doneMinutes
            guard left >= 0, wait > 0, TimeInterval(wait * 60) <= horizon else { return nil }
            let title: String = ContractHoursText.alertTitle(left == 0 ? .reached : .remaining(minutes: left))
            return ModuleReminder(key: "quota\(left)", date: now.addingTimeInterval(TimeInterval(wait * 60)), title: title,
                                  body: "\(ContractHoursText.hours(limitMinutes - left)) faites sur \(ContractHoursText.hours(limitMinutes)).")
        }
    }
}
