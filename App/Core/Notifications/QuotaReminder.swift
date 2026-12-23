import Foundation
import SwiftData

/// Programme l'alerte de quota pendant une session de taf, app ouverte ou non. Aucun rappel hors session.
enum QuotaReminder {
    static let moduleID: String = "contract_hours"

    static func list(facts: AppFacts, now: Date, calendar: Calendar) -> [ModuleReminder] {
        guard ModuleFlag.isEnabled(moduleID), facts.running?.activity == .work,
              let contract = facts.contract(on: now, calendar: calendar), let employer = contract.employerID else { return [] }
        let done: Int = facts.minutes(in: FactPeriods.week(now, calendar: calendar), activity: .work, now: now, calendar: calendar)
        return QuotaReminderRules.reminders(doneMinutes: done, limitMinutes: Int((contract.weeklyHours * 60).rounded()),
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
                        chosenEnd: s.chosenEnd, isConfirmed: s.isConfirmed, unpaid: unpaid[s.uid] ?? [])
        }
        facts.contracts = ((try? context.fetch(FetchDescriptor<Contract>())) ?? []).map { (c: Contract) -> ContractFact in
            ContractFact(id: c.uid, start: c.startDate, end: c.endDate, weeklyHours: c.weeklyHours, employerID: c.employer?.uid)
        }
        let known: AppFacts = facts
        Task { await sync(facts: known, now: now, calendar: calendar) }
    }
}
