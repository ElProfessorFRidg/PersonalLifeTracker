import Foundation
import SwiftData

/// Programme l'alerte de quota pendant une session de taf, app ouverte ou non. Aucun rappel hors session.
enum QuotaReminder {
    static let moduleID: String = "contract_hours"

    static func list(facts all: AppFacts, now: Date, calendar: Calendar) -> [ModuleReminder] {
        guard ModuleFlag.isEnabled(moduleID), let running = all.running, running.activity == .work,
              let contract = all.contract(on: now, placeID: running.placeID, calendar: calendar), let employer = contract.employerID else { return [] }
        // Deux jobs : les heures de celui où tu es, face à son contrat.
        var facts: AppFacts = all.only(contract, on: now, calendar: calendar)
        // Le service en cours compte même vu par le GPS et pas encore confirmé, sinon le rappel sonnerait trop tard.
        for index in facts.sessions.indices where facts.sessions[index].isRunning { facts.sessions[index].isConfirmed = true }
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let done: Int = facts.minutes(in: week, activity: .work, now: now, calendar: calendar)
        // Même limite que Mon contrat : les créneaux tombés sur un congé ne sont plus à faire.
        let parts = ContractHoursInputs.split(shifts: facts.shifts, leaves: facts.leaves, employerID: employer, calendar: calendar)
        let target: HoursWeekTarget? = ContractHoursBalance.target(
            contract: ContractHoursInputs.contract(contract, among: facts.contracts, calendar: calendar), week: week,
            sessions: ContractHoursInputs.sessions(facts.sessions, base: facts.base, now: now, calendar: calendar),
            leave: parts.leave, now: now, calendar: calendar)
        return QuotaReminderRules.reminders(doneMinutes: done, limitMinutes: target?.minutes ?? 0,
                                            thresholds: ContratHeuresSettings.activeThresholds(for: employer), now: now)
    }

    static func sync(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        await ModuleReminderScheduler.replace(moduleID: moduleID, with: list(facts: facts, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    /// Arrivée, départ, démarrage ou arrêt : relu depuis la base, l'écran n'est pas forcément ouvert.
    static func sessionChanged(context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current) {
        guard ModuleFlag.isEnabled(moduleID) else { return }
        let week: Date = FactPeriods.week(now, calendar: calendar).start
        let sessions = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate >= week || $0.endDate == nil },
                                                    sortBy: [SortDescriptor(\WorkSession.startDate)])
        let unpaid: [UUID: [BreakInterval]] = UnpaidBreaks.bySession()
        var facts: AppFacts = AppFacts()
        facts.base = AppSettings().calculationBase
        facts.sessions = ((try? context.fetch(sessions)) ?? []).map { (s: WorkSession) -> SessionFact in
            SessionFact(id: s.uid, activity: s.activity, start: s.startDate, end: s.endDate, chosenStart: s.chosenStart,
                        chosenEnd: s.chosenEnd, isConfirmed: s.isConfirmed, placeID: s.place?.uid, unpaid: unpaid[s.uid] ?? [])
        }
        facts.contracts = ((try? context.fetch(FetchDescriptor<Contract>())) ?? []).map { (c: Contract) -> ContractFact in
            ContractFact(id: c.uid, start: c.startDate, end: c.endDate, weeklyHours: c.weeklyHours, employerID: c.employer?.uid, placeIDs: c.placeUIDs)
        }
        facts.shifts = ((try? context.fetch(FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.end > week }))) ?? [])
            .map { (s: PlannedShift) -> ShiftFact in ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, employerID: s.employerUID) }
        facts.leaves = ((try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []).map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
        let known: AppFacts = facts
        Task { await sync(facts: known, now: now, calendar: calendar) }
    }
}
