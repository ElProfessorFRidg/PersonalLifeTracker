import Foundation

enum DetectionNotificationKind: String, Equatable {
    case arrival
    case departure
}

/// Texte d'une notification.
struct DetectionNotificationText: Equatable {
    let title: String
    let body: String
}

/// Ce que dit la notification d'une arrivée ou d'un départ.
enum DetectionNotice: Equatable {
    /// Une question, avec l'heure du planning quand un créneau correspond.
    case question(planned: Date?)
    /// Comme prévu : rien à répondre. `end` nil pour une arrivée.
    case asPlanned(start: Date, end: Date?, planned: Date)
    /// L'arrivée ou la sortie n'a pas été vue : l'heure est une proposition. `seenAt` : quand on t'a vu.
    case missed(seenAt: Date)
}

/// Règles pures des notifications de détection (section 45). Foundation seulement.
enum DetectionNotificationRules {

    // MARK: Limites (choix de l'app : la spec demande une fréquence maximale par jour et des heures silencieuses sans chiffres)

    /// Nombre maximal de notifications de détection par jour : 6.
    static let maxPerDay: Int = 6
    /// Début des heures silencieuses : 22:00.
    static let quietStartHour: Int = 22
    /// Fin des heures silencieuses : 05:00 (pas de notification de 22:00 à 04:59).
    static let quietEndHour: Int = 5

    enum Verdict: Equatable {
        case send
        case dailyLimitReached
        case quietHours
        /// L'utilisateur a coupé ce type.
        case mutedType
        /// Mode vacances en cours.
        case vacation
    }

    static func isQuietHour(_ date: Date, calendar: Calendar, preferences: NotificationPreferences = .standard) -> Bool {
        if !preferences.quietHoursOn || preferences.quietStartHour == preferences.quietEndHour { return false }
        let hour: Int = calendar.component(.hour, from: date)
        if preferences.quietStartHour < preferences.quietEndHour {
            return hour >= preferences.quietStartHour && hour < preferences.quietEndHour
        }
        return hour >= preferences.quietStartHour || hour < preferences.quietEndHour
    }

    /// Décide si on peut envoyer maintenant. `sentDates` : les dates des notifications déjà envoyées.
    static func verdict(now: Date, sentDates: [Date], calendar: Calendar,
                        preferences: NotificationPreferences = .standard,
                        kind: DetectionNotificationKind? = nil,
                        isOnVacation: Bool = false) -> Verdict {
        if isOnVacation { return .vacation }
        if let kind = kind, !preferences.allows(kind.rawValue) { return .mutedType }
        if isQuietHour(now, calendar: calendar, preferences: preferences) { return .quietHours }
        var today: Int = 0
        for d in sentDates where calendar.isDate(d, inSameDayAs: now) {
            today += 1
        }
        if today >= preferences.maxPerDay { return .dailyLimitReached }
        return .send
    }

    // MARK: Zone de doute

    /// Vrai si la borne tombe en zone de doute (:15 à :45), selon la règle de la section 13.
    static func isInDoubtZone(_ date: Date, calendar: Calendar) -> Bool {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        let minutes: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        switch FullHourRounding.normalize(minutesFromMidnight: minutes) {
        case .doubt: return true
        case .rounded: return false
        }
    }

    // MARK: Choix de l'heure depuis la notification

    static let confirmCategory: String = "plt.detection.confirm"
    /// Rien à répondre : seulement « Corriger ».
    static let noticeCategory: String = "plt.detection.notice"
    static let doubtCategoryPrefix: String = "plt.detection.doubt."
    static let hourBeforeActionID: String = "plt.action.hour.before"
    static let hourAfterActionID: String = "plt.action.hour.after"

    /// iOS fige les boutons par catégorie : une catégorie par heure du jour, pour écrire la vraie heure sur chaque bouton.
    static func doubtCategory(hour: Int) -> String { return doubtCategoryPrefix + "\(hour)" }

    static func category(for bound: Date, asksHour: Bool, calendar: Calendar) -> String {
        guard asksHour, isInDoubtZone(bound, calendar: calendar) else { return confirmCategory }
        return doubtCategory(hour: calendar.component(.hour, from: bound))
    }

    /// « Compter 17:00 » et « Compter 18:00 ».
    static func hourTitles(hour: Int) -> (before: String, after: String) {
        return (hourTitle(hour), hourTitle((hour + 1) % 24))
    }

    private static func hourTitle(_ hour: Int) -> String {
        return "Compter \(hour < 10 ? "0" : "")\(hour):00"
    }

    /// Heure pleine choisie par ce bouton pour cette borne. nil si ce n'est pas un choix d'heure, ou si l'heure a été corrigée entre-temps.
    static func chosenHour(actionID: String, bound: Date, calendar: Calendar) -> Date? {
        guard actionID == hourBeforeActionID || actionID == hourAfterActionID,
              let choices = SessionDurations.doubtChoices(for: bound, calendar: calendar) else { return nil }
        return actionID == hourBeforeActionID ? choices.floor : choices.ceil
    }

    // MARK: Textes (tutoiement)

    /// "au taf", "en cours", "à Carrefour" (le nom est ajouté entre parenthèses pour taf et cours s'il apporte quelque chose).
    static func placePhraseAt(name: String, type: PlaceType) -> String {
        switch type {
        case .taf: return withName("au taf", name: name, generic: "taf")
        case .cours: return withName("en cours", name: name, generic: "cours")
        case .courses, .domicile, .sport, .sortie, .autre: return "à \(name)"
        }
    }

    /// "du taf", "du cours", "de Carrefour".
    static func placePhraseFrom(name: String, type: PlaceType) -> String {
        switch type {
        case .taf: return withName("du taf", name: name, generic: "taf")
        case .cours: return withName("du cours", name: name, generic: "cours")
        case .courses, .domicile, .sport, .sortie, .autre: return "de \(name)"
        }
    }

    private static func withName(_ phrase: String, name: String, generic: String) -> String {
        let clean: String = PlaceRules.cleanedName(name)
        if clean.isEmpty || PlaceRules.comparisonKey(clean) == generic { return phrase }
        return "\(phrase) (\(clean))"
    }

    /// Texte quand l'arrivée ou le départ suit le planning et que rien n'est demandé.
    static func plannedText(kind: DetectionNotificationKind, placeName: String, placeType: PlaceType, start: Date, end: Date?,
                            planned: Date, calendar: Calendar) -> DetectionNotificationText {
        let arrival: String = Formatting.clock(start, calendar: calendar)
        guard kind == .departure, let end = end else {
            return DetectionNotificationText(title: "Arrivée notée",
                                             body: "T'es arrivé \(placePhraseAt(name: placeName, type: placeType)) à \(arrival), prévu à \(Formatting.clock(planned, calendar: calendar)).")
        }
        let name: String = placeType == .cours ? "Cours" : "Taf"
        let note: String = DetectionPlanning.isOnTime(end, planned: planned) ? "comme prévu" : "fin prévue à \(Formatting.clock(planned, calendar: calendar))"
        return DetectionNotificationText(title: "C'est compté",
                                         body: "\(name) de \(arrival) à \(Formatting.clock(end, calendar: calendar)), \(note).")
    }

    /// Texte quand l'arrivée ou la sortie n'a pas été vue : l'heure est une proposition.
    static func missedText(kind: DetectionNotificationKind, placeName: String, placeType: PlaceType, bound: Date, seenAt: Date,
                           calendar: Calendar) -> DetectionNotificationText {
        if kind == .arrival {
            let at: String = placePhraseAt(name: placeName, type: placeType)
            return DetectionNotificationText(title: "Arrivée pas vue",
                                             body: "Vu \(at) à \(Formatting.clock(seenAt, calendar: calendar)). Là depuis \(Formatting.clock(bound, calendar: calendar)) ?")
        }
        let place: String = placePhraseFrom(name: placeName, type: placeType)
        return DetectionNotificationText(title: "Départ pas vu",
                                         body: "Ton départ \(place) m'a échappé. Fini à \(Formatting.clock(bound, calendar: calendar)) ?")
    }

    /// Texte pour une arrivée ou un départ. Dans la zone de doute, on invite à choisir l'heure au lieu de demander "c'est bon ?".
    /// `asksHour` : faux en base exacte, où il n'y a rien à choisir. `planned` : heure du planning, quand un créneau correspond.
    static func text(kind: DetectionNotificationKind, placeName: String, placeType: PlaceType,
                     bound: Date, planned: Date? = nil, asksHour: Bool = true, calendar: Calendar) -> DetectionNotificationText {
        let clock: String = Formatting.clock(bound, calendar: calendar) + (planned.map { ", prévu à \(Formatting.clock($0, calendar: calendar))" } ?? "")
        let question: String = planned == nil ? ", c'est bon ?" : ". C'est bon ?"
        let doubt: Bool = asksHour && isInDoubtZone(bound, calendar: calendar)
        switch kind {
        case .arrival:
            let place: String = placePhraseAt(name: placeName, type: placeType)
            if doubt {
                return DetectionNotificationText(title: "Quelle heure d'arrivée ?",
                                                 body: "Ton arrivée \(place) est vers \(clock). Tu choisis l'heure ?")
            }
            return DetectionNotificationText(title: "Arrivée détectée",
                                             body: "T'es arrivé \(place) à \(clock)\(question)")
        case .departure:
            let place: String = placePhraseFrom(name: placeName, type: placeType)
            if doubt {
                return DetectionNotificationText(title: "Quelle heure de départ ?",
                                                 body: "Ton départ \(place) est vers \(clock). Tu choisis l'heure ?")
            }
            return DetectionNotificationText(title: "Départ détecté",
                                             body: "T'es parti \(place) à \(clock)\(question)")
        }
    }
}
