import Foundation

/// Quand sonner avant un rendez-vous.
enum AppointmentLead: Int, CaseIterable, Identifiable {
    case hour = 60
    case twoHours = 120
    case eve = -1
    case none = 0

    static let key: String = "plt.appointments.lead"
    static var saved: AppointmentLead { return (UserDefaults.standard.object(forKey: key) as? Int).flatMap { AppointmentLead(rawValue: $0) } ?? .hour }

    var id: Int { return rawValue }

    var title: String {
        switch self {
        case .hour: return "1\u{00A0}h avant"
        case .twoHours: return "2\u{00A0}h avant"
        case .eve: return "La veille"
        case .none: return "Aucun"
        }
    }
}

/// Module appointments : les moments à toi posés au planning. Ils vivent avec les créneaux, sans compter d'heures. Pur.
enum Appointments {
    static let moduleID: String = "appointments"
    static let source: String = "moment"
    static let durations: [Int] = [30, 45, 60, 90, 120, 180, 240]

    /// Ceux qui viennent, ou en cours. Une leçon de conduite a déjà son écran.
    static func upcoming(_ shifts: [ShiftFact], now: Date) -> [ShiftFact] {
        return shifts.filter { $0.activity == .personal && !$0.note.isEmpty && $0.end > now && $0.source != Driving.moduleID }.sorted { $0.start < $1.start }
    }

    // MARK: Ce qui revient

    enum Line: Equatable, Identifiable {
        case one(ShiftFact)
        /// « Foot, encore 6 » : les fois suivantes, repliées.
        case more(name: String, count: Int, last: Date)

        var id: String {
            switch self {
            case .one(let shift): return shift.id.uuidString
            case .more(let name, _, _): return "more-" + name
            }
        }
    }

    /// Foot chaque mardi : les deux prochains se voient, la suite se déplie. Un moment qui tombe sur autre chose ne se cache jamais.
    static func lines(_ list: [ShiftFact], opened: Set<String>, isClash: (ShiftFact) -> Bool) -> [Line] {
        let shown: Int = 2
        let groups: [String: [ShiftFact]] = Dictionary(grouping: list) { DonneesText.fold($0.note) }
        var hidden: Set<UUID> = []
        var after: [UUID: Line] = [:]
        for (key, all) in groups where all.count > shown + 1 && !opened.contains(key) {
            let folded: [ShiftFact] = all.dropFirst(shown).filter { !isClash($0) }
            guard folded.count > 1, let last = folded.last else { continue }
            hidden.formUnion(folded.map { $0.id })
            after[all[shown - 1].id] = .more(name: all[0].note, count: folded.count, last: last.start)
        }
        return list.filter { !hidden.contains($0.id) }.flatMap { (one: ShiftFact) -> [Line] in [.one(one)] + (after[one.id].map { [$0] } ?? []) }
    }

    /// Toutes les fois à venir du même moment, celle-là comprise.
    static func series(of one: ShiftFact, in shifts: [ShiftFact], now: Date) -> [ShiftFact] {
        return upcoming(shifts, now: now).filter { DonneesText.fold($0.note) == DonneesText.fold(one.note) && $0.source == one.source }
    }

    /// Le taf, le cours ou l'autre rendez-vous qui tombe dessus.
    static func clash(id: UUID?, start: Date, end: Date, facts: AppFacts, calendar: Calendar) -> ShiftFact? {
        return facts.shifts.filter { $0.id != id && $0.start < end && $0.end > start && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
            .min { $0.start < $1.start }
    }

    static func clashText(_ shift: ShiftFact) -> String {
        if shift.activity == .work { return "ton taf tombe dessus" }
        return shift.activity == .education ? "t'as cours" : "déjà pris"
    }

    static func hours(_ start: Date, _ end: Date, calendar: Calendar) -> String {
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }

    static func daysLeft(_ start: Date, now: Date, calendar: Calendar) -> Int {
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: start)).day ?? 0
    }

    /// « Dans 45 min », « À 15:00 », « Demain », « Dans 3 jours ».
    static func when(_ shift: ShiftFact, now: Date, calendar: Calendar) -> String {
        if shift.start <= now { return "C'est maintenant" }
        let minutes: Int = Int(shift.start.timeIntervalSince(now) / 60)
        if minutes < 60 { return "Dans \(max(1, minutes)) min" }
        let days: Int = daysLeft(shift.start, now: now, calendar: calendar)
        if days == 0 { return "À \(Formatting.clock(shift.start, calendar: calendar))" }
        return days == 1 ? "Demain" : "Dans \(days) jours"
    }

    /// Une révision a son propre rappel, un entretien d'embauche aussi. Trop tôt le matin : la veille au soir.
    static func reminders(_ shifts: [ShiftFact], lead: AppointmentLead, now: Date, calendar: Calendar) -> [ModuleReminder] {
        if lead == .none { return [] }
        return upcoming(shifts, now: now).filter { $0.source != "job_hunt" && $0.note != StudySlotsRules.reservedNote }.prefix(12).compactMap { (one: ShiftFact) -> ModuleReminder? in
            let clock: String = Formatting.clock(one.start, calendar: calendar)
            let early: Date = one.start.addingTimeInterval(-Double(max(0, lead.rawValue)) * 60)
            let isEve: Bool = lead == .eve || calendar.component(.hour, from: early) < 8 || !calendar.isDate(early, inSameDayAs: one.start)
            let date: Date? = isEve
                ? calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: one.start)).flatMap { calendar.date(bySettingHour: 18, minute: 30, second: 0, of: $0) }
                : early
            guard let ring = date, ring > now else { return nil }
            return ModuleReminder(key: one.id.uuidString, date: ring, title: one.note, body: isEve ? "Demain à \(clock)." : "À \(clock).")
        }
    }

    /// Du taf dessus se dit tôt, tant que ça se change. Sinon, le jour même.
    static func nudge(facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let next: [ShiftFact] = upcoming(facts.shifts, now: now).filter { $0.start > now && $0.source != "job_hunt" && $0.note != StudySlotsRules.reservedNote }
        for one in next where daysLeft(one.start, now: now, calendar: calendar) <= 14 {
            guard let shift = clash(id: one.id, start: one.start, end: one.end, facts: facts, calendar: calendar), shift.activity != .personal else { continue }
            return ModuleNudge(id: "appointments-clash-\(one.id.uuidString)", moduleID: moduleID, priority: 73, symbol: PersonalMoment.symbol(one.note), tone: .danger,
                               title: one.note, message: "\(DonneesText.capitalized(DonneesText.day(one.start, calendar: calendar))), \(clashText(shift))")
        }
        guard let first = next.first, daysLeft(first.start, now: now, calendar: calendar) == 0 else { return nil }
        return ModuleNudge(id: "appointments-\(first.id.uuidString)", moduleID: moduleID, priority: 76, symbol: PersonalMoment.symbol(first.note), tone: .accent,
                           title: first.note, message: "Aujourd'hui à \(Formatting.clock(first.start, calendar: calendar))")
    }

    /// « C'est quand le dentiste ? » : même réponse que pour un jour J, avec l'heure.
    static func asBigDays(_ shifts: [ShiftFact], now: Date, calendar: Calendar) -> [BigDay] {
        return upcoming(shifts, now: now).map { BigDay(id: $0.id.uuidString, name: "\($0.note), \(Formatting.clock($0.start, calendar: calendar))", date: $0.start, symbol: PersonalMoment.symbol($0.note)) }
    }

    /// « J'ai un rendez-vous quand ? »
    static func answer(_ shifts: [ShiftFact], now: Date, calendar: Calendar) -> String {
        guard let next = upcoming(shifts, now: now).first else { return "Aucun rendez-vous noté. Écris « dentiste jeudi 15h » et c'est posé." }
        return "\(next.note), \(DonneesText.day(next.start, calendar: calendar)) à \(Formatting.clock(next.start, calendar: calendar))."
    }
}
