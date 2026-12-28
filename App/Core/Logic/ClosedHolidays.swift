import Foundation

/// Un férié qui tombe un jour où tu bosses d'habitude, sans rien de noté : magasin fermé ?
struct ClosedHoliday: Equatable, Identifiable {
    let name: String
    let day: Date
    let start: Date
    let end: Date
    var placeID: UUID? = nil
    var employerID: UUID? = nil
    /// Le créneau déjà au planning. Nil : tes heures habituelles, à y mettre.
    var shiftID: UUID? = nil
    /// Moins de trois mois de contrat : le jour à partir duquel un férié fermé sera payé. Nil : il l'est déjà.
    var paidFrom: Date? = nil

    var id: Date { return day }
    var minutes: Int { return Int(end.timeIntervalSince(start)) / 60 }
    var isPaid: Bool { return paidFrom == nil }
}

/// Jours fériés chômés. Pur. Code du travail L3133-2 (jamais à rattraper), L3133-3 (payés dès trois mois),
/// L3133-5 (1er mai, sans délai), L1251-18 (intérim, sans délai). Service-public F2405, relu le 26 décembre 2026.
enum ClosedHolidays {
    static let source: ContratSource = ContratSource(title: "Jours fériés (service-public F2405)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F2405")
    static let seniorityMonths: Int = 3
    /// Deux semaines avant et après : au-delà, tu ne sais pas encore, ou plus.
    static let window: Int = 14

    /// Ton taf ferme les fériés : tu en as noté un fermé, ou un férié tombé un de tes jours habituels est passé sans que tu bosses.
    /// Un seul férié travaillé suffit à dire non. Rien pour le savoir : non.
    static func areOff(facts: AppFacts, now: Date, calendar: Calendar) -> Bool {
        let work: [SessionFact] = facts.sessions.filter { $0.activity == .work }
        let since: Date = calendar.date(byAdding: .year, value: -1, to: now) ?? now
        func isMayFirst(_ day: Date) -> Bool { return calendar.component(.month, from: day) == 5 && calendar.component(.day, from: day) == 1 }
        if work.contains(where: { $0.start >= since && !isMayFirst($0.start) && SchoolCalendarRules.isPublicHoliday($0.start, calendar: calendar) }) { return false }
        if facts.leaves.contains(where: { $0.kind == LeaveKindChoice.holiday.rawValue && $0.startDay >= since }) { return true }
        guard let first = work.map({ $0.start }).min() else { return false }
        let years: [Int] = Array(Set([calendar.component(.year, from: since), calendar.component(.year, from: now)])).sorted()
        let past: [Date] = years.flatMap { SchoolCalendarRules.publicHolidays(year: $0, calendar: calendar) }.map { $0.day }
            .filter { $0 >= max(since, first) && $0 < calendar.startOfDay(for: now) && !isMayFirst($0) }
        return past.contains { (day: Date) -> Bool in
            LeaveIdeas.usualWeekdays(facts: facts, now: day, calendar: calendar).contains(calendar.component(.weekday, from: day))
                && !facts.leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
        }
    }

    static func find(facts: AppFacts, now: Date, calendar: Calendar) -> [ClosedHoliday] {
        let today: Date = calendar.startOfDay(for: now)
        let first: Date = ArgentPeriod.addDays(-window, to: today, calendar: calendar)
        let last: Date = ArgentPeriod.addDays(window, to: today, calendar: calendar)
        let years: Set<Int> = [calendar.component(.year, from: first), calendar.component(.year, from: last)]
        let near: [PublicHoliday] = years.sorted().flatMap { SchoolCalendarRules.publicHolidays(year: $0, calendar: calendar) }
            .filter { $0.day >= first && $0.day <= last }
        return near.compactMap { closed($0, facts: facts, today: today, now: now, calendar: calendar) }
    }

    private static func closed(_ holiday: PublicHoliday, facts: AppFacts, today: Date, now: Date, calendar: Calendar) -> ClosedHoliday? {
        let day: Date = calendar.startOfDay(for: holiday.day)
        guard let contract = facts.contract(on: day, calendar: calendar), contract.kind != .stage,
              !facts.leaves.contains(where: { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }),
              !facts.sessions.contains(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }) else { return nil }
        let from: Date? = paidFrom(day, contract: contract, contracts: facts.contracts, calendar: calendar)
        if let shift = facts.shifts.first(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }) {
            // Prévu et pas encore passé : tu y vas, rien à demander.
            if shift.end > now { return nil }
            return ClosedHoliday(name: holiday.name, day: day, start: shift.start, end: shift.end, placeID: shift.placeID,
                                 employerID: shift.employerID ?? contract.employerID, shiftID: shift.id, paidFrom: from)
        }
        guard let usual = PlanningHabits.expected(on: day, shifts: LivedShifts.habits(facts, now: now, calendar: calendar), now: now, calendar: calendar) else { return nil }
        return ClosedHoliday(name: holiday.name, day: day, start: usual.start, end: usual.end, placeID: usual.placeID, employerID: contract.employerID, paidFrom: from)
    }

    /// Les contrats chez le même employeur s'additionnent.
    static func paidFrom(_ day: Date, contract: ContractFact, contracts: [ContractFact], calendar: Calendar) -> Date? {
        let parts: DateComponents = calendar.dateComponents([.month, .day], from: day)
        if contract.kind == .interim || (parts.month == 5 && parts.day == 1) { return nil }
        let start: Date = calendar.startOfDay(for: contract.start)
        let before: Int = contracts.filter { $0.id != contract.id && $0.employerID != nil && $0.employerID == contract.employerID && $0.start < contract.start }
            .reduce(0) { (sum: Int, one: ContractFact) -> Int in
                let end: Date = min(start, one.end.map { ArgentPeriod.addDays(1, to: calendar.startOfDay(for: $0), calendar: calendar) } ?? start)
                return sum + max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: one.start), to: end).day ?? 0)
            }
        guard let full = calendar.date(byAdding: .month, value: seniorityMonths, to: start) else { return nil }
        let from: Date = ArgentPeriod.addDays(-before, to: full, calendar: calendar)
        return day >= from ? nil : from
    }

    static let nudgePrefix: String = "holiday_closed-"

    static func nudge(_ facts: AppFacts, now: Date, calendar: Calendar, worked: Set<String> = []) -> ModuleNudge? {
        let limit: Date = ArgentPeriod.addDays(1, to: calendar.startOfDay(for: now), calendar: calendar)
        // Dès la veille, et le plus récent d'abord.
        guard let one = find(facts: facts, now: now, calendar: calendar).last(where: { $0.day <= limit && $0.isPaid && !worked.contains(HolidayWorkedAnswers.id($0.day)) }) else { return nil }
        let day: String = DonneesText.dayTitle(one.day, calendar: calendar)
        return ModuleNudge(id: "\(nudgePrefix)\(Int(one.day.timeIntervalSince1970))", moduleID: "holiday_outlook", priority: 80, symbol: "flag",
                           title: "\(one.name), magasin fermé ?", message: "\(DonneesText.capitalized(day)) : \(Formatting.duration(minutes: one.minutes)) à te payer quand même")
    }
}

/// « Non, j'ai bossé » : le magasin était ouvert ce férié.
enum HolidayWorkedAnswers {
    static let key: String = "plt.holiday.worked"

    static func id(_ day: Date) -> String { return "\(Int(day.timeIntervalSince1970))" }

    static func load(_ defaults: UserDefaults = UserDefaults.standard) -> Set<String> {
        return Set((defaults.string(forKey: key) ?? "").split(separator: "\n").map { String($0) })
    }

    static func add(_ day: Date, defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(load(defaults).union([id(day)]).sorted().suffix(40).joined(separator: "\n"), forKey: key)
    }
}
