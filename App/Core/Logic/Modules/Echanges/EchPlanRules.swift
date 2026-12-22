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
    /// 0 = lundi ... 6 = dimanche.
    var avoidedDays: Set<Int> = []
}

struct EchProposal: Equatable, Identifiable {
    var id: String { return name }
    let name: String
    let why: String
    let slots: [EchBusy]
    var minutes: Int { return slots.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) / 60 } }
}

enum EchPlanRules {
    /// Jusqu'à 3 plannings déterministes. Contraintes jamais violées : pas de chevauchement avec `busy` ou `blocked`,
    /// 11 h entre deux journées de taf, un seul créneau par jour, pas avant `now`.
    static func proposals(_ request: EchPlanRequest, busy: [EchBusy], work: [EchBusy], blocked: [EchBusy],
                          now: Date, calendar: Calendar) -> [EchProposal] {
        if request.targetMinutes <= 0 || request.shiftMinutes <= 0 { return [] }
        let strategies: [(String, String, [Int], Int)] = [
            ("Début de semaine", "Remplit d'abord les premiers jours, pour garder la fin libre.", [0, 1, 2, 3, 4, 5, 6], request.shiftMinutes),
            ("Fin de semaine", "Remplit d'abord le week-end et la fin de semaine.", [5, 6, 4, 3, 2, 1, 0], request.shiftMinutes),
            ("Réparti", "Des créneaux plus courts, un jour sur deux d'abord.", [0, 2, 4, 1, 3, 5, 6], max(120, request.shiftMinutes * 2 / 3))
        ]
        var result: [EchProposal] = []
        for strategy in strategies {
            var remaining: Int = request.targetMinutes
            var slots: [EchBusy] = []
            for day in strategy.2 where remaining > 0 && !request.avoidedDays.contains(day) {
                let minutes: Int = min(strategy.3, max(remaining, 120))
                guard let date = calendar.date(byAdding: .day, value: day, to: request.monday),
                      let start = calendar.date(bySettingHour: request.startHour, minute: 0, second: 0, of: date) else { continue }
                let end: Date = start.addingTimeInterval(Double(minutes) * 60)
                if start <= now { continue }
                if (busy + blocked + work).contains(where: { $0.start < end && start < $0.end }) { continue }
                if work.contains(where: { calendar.isDate($0.start, inSameDayAs: start) }) { continue }
                if EchRest.isShort(start: start, end: end, others: work + slots) { continue }
                slots.append(EchBusy(start: start, end: end))
                remaining -= minutes
            }
            slots.sort { $0.start < $1.start }
            if !slots.isEmpty && !result.contains(where: { $0.slots == slots }) {
                result.append(EchProposal(name: strategy.0, why: strategy.1, slots: slots))
            }
        }
        return result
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

    static func message(days: [Date], statuses: [[EchAvailability]], calendar: Calendar) -> String {
        var lines: [String] = ["Bonjour, voici mes disponibilités :"]
        for (day, row) in zip(days, statuses) {
            var parts: [String] = []
            for (band, status) in zip(bands, row) where status != .busy {
                let text: String = "\(band.name) (\(band.fromHour) h à \(band.toHour) h)"
                parts.append(status == .rather ? "\(text), si besoin" : text)
            }
            lines.append("\(Formatting.dayTitle(day, calendar: calendar)) : \(parts.isEmpty ? "pas disponible" : parts.joined(separator: " ; "))")
        }
        return lines.joined(separator: "\n")
    }
}
