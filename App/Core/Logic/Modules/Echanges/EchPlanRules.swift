import Foundation

struct EchBusy: Codable, Equatable {
    var start: Date
    var end: Date
}

/// Repos quotidien de référence (C. trav. L3131-1 : 11 heures consécutives). Non revérifié en ligne : à vérifier, dérogations possibles.
enum EchRest {
    static let minimumHours: Int = 11

    /// Vrai si [start, end) laisse moins de 11 h avec un autre créneau.
    static func isShort(start: Date, end: Date, others: [EchBusy]) -> Bool {
        let gap: TimeInterval = TimeInterval(minimumHours * 3600)
        return others.contains { (o: EchBusy) -> Bool in
            if o.end <= start { return start.timeIntervalSince(o.end) < gap }
            if o.start >= end { return o.start.timeIntervalSince(end) < gap }
            return false
        }
    }
}

struct EchPlanRequest: Equatable {
    var monday: Date
    var targetMinutes: Int
    var shiftMinutes: Int
    var startHour: Int
    var startMinute: Int = 0
    /// 0 = lundi ... 6 = dimanche.
    var avoidedDays: Set<Int> = []
}

struct EchProposal: Equatable, Identifiable {
    var id: String { return name }
    let name: String
    let slots: [EchBusy]
    var minutes: Int { return slots.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) / 60 } }
}

enum EchPlanRules {
    /// Jusqu'à 3 plannings déterministes. Contraintes jamais violées : pas de chevauchement avec `busy` ou `blocked`,
    /// 11 h entre deux journées de taf, un seul créneau par jour, pas avant `now`.
    /// `habits` : tes horaires de chaque jour de la semaine. Quand on les connaît, la première proposition est ta semaine à toi.
    static func proposals(_ request: EchPlanRequest, busy: [EchBusy], work: [EchBusy], blocked: [EchBusy],
                          habits: [Int: [PlanningHabitHours]] = [:], now: Date, calendar: Calendar) -> [EchProposal] {
        if request.targetMinutes <= 0 || request.shiftMinutes <= 0 { return [] }
        func fits(_ start: Date, _ end: Date, _ slots: [EchBusy]) -> Bool {
            if start <= now || (busy + blocked + work).contains(where: { $0.start < end && start < $0.end }) { return false }
            if work.contains(where: { calendar.isDate($0.start, inSameDayAs: start) }) { return false }
            return !EchRest.isShort(start: start, end: end, others: work + slots)
        }
        let strategies: [(String, [Int], Int)] = [
            ("Début de semaine", [0, 1, 2, 3, 4, 5, 6], request.shiftMinutes),
            ("Fin de semaine", [5, 6, 4, 3, 2, 1, 0], request.shiftMinutes),
            ("Réparti", [0, 2, 4, 1, 3, 5, 6], max(120, request.shiftMinutes * 2 / 3))
        ]
        var result: [EchProposal] = []
        let usual: [EchBusy] = habitual(request, habits: habits, calendar: calendar, fits: fits)
        if !usual.isEmpty { result.append(EchProposal(name: "Comme d'habitude", slots: usual)) }
        for strategy in strategies {
            var remaining: Int = request.targetMinutes
            var slots: [EchBusy] = []
            for day in strategy.1 where remaining > 0 && !request.avoidedDays.contains(day) {
                let minutes: Int = min(strategy.2, max(remaining, 120))
                guard let date = calendar.date(byAdding: .day, value: day, to: request.monday),
                      let start = calendar.date(bySettingHour: request.startHour, minute: request.startMinute, second: 0, of: date) else { continue }
                let end: Date = start.addingTimeInterval(Double(minutes) * 60)
                if !fits(start, end, slots) { continue }
                slots.append(EchBusy(start: start, end: end))
                remaining -= minutes
            }
            slots.sort { $0.start < $1.start }
            if !slots.isEmpty && !result.contains(where: { $0.slots == slots }) {
                result.append(EchProposal(name: strategy.0, slots: slots))
            }
        }
        return result
    }

    /// Tes jours, à tes heures, entiers : un créneau habituel ne se coupe pas, quitte à finir une heure au-dessus.
    private static func habitual(_ request: EchPlanRequest, habits: [Int: [PlanningHabitHours]], calendar: Calendar,
                                 fits: (Date, Date, [EchBusy]) -> Bool) -> [EchBusy] {
        var remaining: Int = request.targetMinutes
        var slots: [EchBusy] = []
        for day in 0..<7 where remaining > 0 && !request.avoidedDays.contains(day) {
            guard let date = calendar.date(byAdding: .day, value: day, to: request.monday) else { continue }
            for hours in habits[day] ?? [] where hours.lengthMinutes <= remaining + 60 {
                guard let slot = PlanningHabits.interval(hours, on: date, calendar: calendar), fits(slot.start, slot.end, slots) else { continue }
                slots.append(EchBusy(start: slot.start, end: slot.end))
                remaining -= hours.lengthMinutes
                break
            }
        }
        return slots
    }
}

enum EchAvailability: String, Codable, CaseIterable {
    case free
    case rather
    case busy

    var title: String {
        switch self {
        case .free: return "Dispo"
        case .rather: return "Plutôt pas"
        case .busy: return "Pas dispo"
        }
    }

    var next: EchAvailability {
        switch self {
        case .free: return .rather
        case .rather: return .busy
        case .busy: return .free
        }
    }
}

struct EchBand: Equatable {
    let name: String
    let fromHour: Int
    let toHour: Int
}

enum EchAvailabilityRules {
    static let bands: [EchBand] = [
        EchBand(name: "matin", fromHour: 8, toHour: 12),
        EchBand(name: "après-midi", fromHour: 12, toHour: 18),
        EchBand(name: "soir", fromHour: 18, toHour: 22)
    ]

    static func key(day: Date, band: Int, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)-\(band)"
    }

    static func interval(day: Date, band: EchBand, calendar: Calendar) -> EchBusy {
        return EchBusy(start: ScheduleTextParser.date(day: day, minutes: band.fromHour * 60, calendar: calendar),
                       end: ScheduleTextParser.date(day: day, minutes: band.toHour * 60, calendar: calendar))
    }

    /// Calcul automatique : pris = pas dispo ; blocage souple, événement souple ou moins de 11 h de repos = plutôt pas.
    static func status(day: Date, band: EchBand, busy: [EchBusy], soft: [EchBusy], work: [EchBusy], calendar: Calendar) -> EchAvailability {
        let slot: EchBusy = interval(day: day, band: band, calendar: calendar)
        let overlaps: (EchBusy) -> Bool = { $0.start < slot.end && slot.start < $0.end }
        if busy.contains(where: overlaps) { return .busy }
        if soft.contains(where: overlaps) { return .rather }
        let otherDays: [EchBusy] = work.filter { !calendar.isDate($0.start, inSameDayAs: day) }
        if EchRest.isShort(start: slot.start, end: slot.end, others: otherDays) { return .rather }
        return .free
    }

    /// Une ligne ou une colonne d'un coup : tout pris d'abord, puis tout libre, puis retour au calcul (nil).
    static func sweep(_ shown: [EchAvailability], computed: [EchAvailability]) -> EchAvailability? {
        if shown.contains(where: { $0 != .busy }) { return shown.allSatisfy({ $0 == .free }) && shown != computed ? nil : .busy }
        return .free
    }

    static func message(days: [Date], statuses: [[EchAvailability]], calendar: Calendar) -> String {
        var lines: [String] = ["Bonjour, voici mes disponibilités :"]
        for (day, row) in zip(days, statuses) {
            var parts: [String] = []
            for (band, status) in zip(bands, row) where status != .busy {
                let text: String = "\(band.name) (\(band.fromHour) h à \(band.toHour) h)"
                parts.append(status == .rather ? "\(text), si besoin" : text)
            }
            lines.append("\(DonneesText.dayTitle(day, calendar: calendar)) : \(parts.isEmpty ? "pas disponible" : parts.joined(separator: " ; "))")
        }
        return lines.joined(separator: "\n")
    }
}
