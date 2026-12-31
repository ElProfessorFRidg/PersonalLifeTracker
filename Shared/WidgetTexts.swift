import Foundation

/// Textes des widgets et de la Live Activity. Purs, testés. Tutoiement, pas de tiret cadratin, pas d'emoji.
enum WidgetTexts {
    static let openApp: String = "Ouvre l'app"
    static let openAppDetail: String = "Je n'ai pas encore tes données ici."
    static let moduleOff: String = "Active le module Widgets dans l'app"
    static let nothingRunning: String = "Rien en cours"
    static let nothingPlanned: String = "Rien de prévu"
    static let toConfirm: String = "Départ à confirmer"
    static let ended: String = "Session terminée"
    static func paused(since start: Date, calendar: Calendar) -> String {
        return "En pause depuis \(Formatting.clock(start, calendar: calendar))"
    }

    static let expired: String = "Affichage expiré, ouvre l'app pour le relancer"

    /// 0 donne "0 h", 45 donne "45 min", 74 donne "1 h 14".
    static func hours(_ minutes: Int) -> String {
        return minutes <= 0 ? "0 h" : Formatting.duration(minutes: minutes)
    }

    /// "18:00", "demain 08:00", "jeu. 08:00", "jeu. 26 08:00" au-delà de six jours.
    static func when(_ date: Date, now: Date, calendar: Calendar) -> String {
        let clock: String = Formatting.clock(date, calendar: calendar)
        let from: Date = calendar.startOfDay(for: now)
        let to: Date = calendar.startOfDay(for: date)
        let days: Int = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        if days == 0 { return clock }
        if days == 1 { return "demain \(clock)" }
        let names: [String] = ["dim.", "lun.", "mar.", "mer.", "jeu.", "ven.", "sam."]
        let index: Int = calendar.component(.weekday, from: date) - 1
        let name: String = names.indices.contains(index) ? names[index] : ""
        if days < 7 { return "\(name) \(clock)" }
        return "\(name) \(calendar.component(.day, from: date)) \(clock)"
    }

    /// "Aujourd'hui", "Demain", "Jeudi", "Jeudi 26" au-delà de six jours.
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days <= 0 { return "Aujourd'hui" }
        if days == 1 { return "Demain" }
        let names: [String] = ["Dimanche", "Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi"]
        let name: String = names[max(0, min(6, calendar.component(.weekday, from: date) - 1))]
        return days < 7 ? name : "\(name) \(calendar.component(.day, from: date))"
    }

    /// "Cours demain 08:00" ou "Rien de prévu".
    static func next(_ slot: WidgetSnapshot.Slot?, now: Date, calendar: Calendar) -> String {
        guard let slot = slot else { return nothingPlanned }
        return "\(slot.activity.title) \(when(slot.start, now: now, calendar: calendar))"
    }

    /// Rien de pointé : « Taf jusqu'à 21:00 » pendant un créneau prévu, sinon le prochain.
    static func idle(_ snapshot: WidgetSnapshot, now: Date, calendar: Calendar) -> String {
        guard let slot = snapshot.currentSlot(at: now) else { return next(snapshot.nextSlot(after: now), now: now, calendar: calendar) }
        return "\(slot.activity.title) jusqu'à \(when(slot.end, now: now, calendar: calendar))"
    }

    /// Ligne unique de l'écran verrouillé : "Taf jusqu'à 21:00", "Taf depuis 17:56" ou le prochain créneau.
    static func inline(_ snapshot: WidgetSnapshot, now: Date, calendar: Calendar) -> String {
        guard let r = snapshot.running else { return idle(snapshot, now: now, calendar: calendar) }
        if let end = r.plannedEnd, end > now {
            return "\(r.activity.title) jusqu'à \(when(end, now: now, calendar: calendar))"
        }
        return "\(r.activity.title) depuis \(Formatting.clock(r.start, calendar: calendar))"
    }

    /// "Fin prévue 21:00" ou "Fin inconnue" : on ne prétend jamais connaître la fin.
    static func plannedEnd(_ end: Date?, calendar: Calendar) -> String {
        guard let end = end else { return "Fin inconnue" }
        return "Fin prévue \(Formatting.clock(end, calendar: calendar))"
    }
}
