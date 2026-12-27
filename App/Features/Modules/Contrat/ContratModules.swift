import SwiftUI

/// Contrat et parcours : point d'entrée unique des modules de ce groupe.
enum ContratModules: ModuleGroup {
    static let ids: [String] = [
        "multi_employer",
        "contract_journal",
        "contract_check",
        "internship_log",
        "interview_prep",
        "job_hunt",
        "experience_log",
        "work_contacts",
        "extra_time",
        "multi_site",
        "rest_alert",
        "age_rules",
        "constraint_counters",
        "leaving_job",
        "work_messages",
        "till_codes",
        "job_perks"
    ]

    /// Écran d'un module, nil tant qu'il n'est pas construit.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "multi_employer": return AnyView(CTMultiEmployerView())
        case "contract_journal": return AnyView(CTJournalView())
        case "contract_check": return AnyView(CTContractCheckView())
        case "internship_log": return AnyView(CTInternshipView())
        case "interview_prep": return AnyView(CTInterviewView())
        case "job_hunt": return AnyView(CTJobHuntView())
        case "experience_log": return AnyView(CTExperienceView())
        case "work_contacts": return AnyView(CTContactsView())
        case "work_messages": return AnyView(WorkMessageView())
        case "till_codes": return AnyView(TillCodesView())
        case "extra_time": return AnyView(CTExtraTimeView())
        case "multi_site": return AnyView(CTMultiSiteView())
        case "rest_alert": return AnyView(CTRestView())
        case "age_rules": return AnyView(CTAgeView())
        case "constraint_counters": return AnyView(CTCountersView())
        case "job_perks": return AnyView(JobPerksView())
        case "leaving_job": return AnyView(LeavingJobView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        var result: [ModuleNudge] = []
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let weekKey: Int = Int(week.start.timeIntervalSince1970)
        if active.contains("employment"), let found = ContractContinuation.find(facts: facts, now: now, calendar: calendar, finished: ContractEndedAnswers.load()) {
            result.append(ModuleNudge(id: "employment-\(found.contract.id.uuidString)", moduleID: "employment", priority: 100,
                                      symbol: "doc.text", tone: .danger,
                                      title: "\(found.isMission ? "Mission finie" : "Contrat terminé") le \(DonneesText.day(found.end, calendar: calendar))",
                                      message: found.isMission ? "T'as encore du taf après. Nouvelle mission ?" : "Tu y bosses encore. Renouvelé, ou CDI ?"))
        }
        if active.contains("contract_hours"), let found = HoursRaise.nudge(facts, now: now, calendar: calendar) { result.append(found) }
        if active.contains("leave"), let found = SickPay.nudge(facts, now: now, calendar: calendar) { result.append(found) }
        if active.contains("leave") || active.contains("holiday_outlook"), let found = ClosedHolidays.nudge(facts, now: now, calendar: calendar, worked: HolidayWorkedAnswers.load()) { result.append(found) }
        if active.contains("employment"), let found = JobPerks.nudge(facts, data: JobPerksData.load(), birth: CTPrefs.birthDate(), now: now, calendar: calendar) { result.append(found) }
        if active.contains(TillCodes.moduleID), let found = TillCodes.nudge(TillCodesData.load(), facts: facts, now: now, calendar: calendar) { result.append(found) }
        if active.contains("job_hunt"), let found = JobHunt.nudge(JobHuntData.load(), now: now, calendar: calendar) { result.append(found) }
        if active.contains("rest_alert") {
            let days: Set<Date> = ContratWork.workedDays(ContratWork.spans(facts: facts, now: now, calendar: calendar), calendar: calendar)
            let count: Int = days.filter { $0 >= week.start && $0 < week.end }.count
            if count > ContratLaw.maxWorkDaysPerCalendarWeek {
                result.append(ModuleNudge(id: "rest_alert-\(weekKey)", moduleID: "rest_alert", priority: 70, symbol: "bed.double",
                                          tone: .danger, title: "Aucun jour de repos cette semaine",
                                          message: "7 jours travaillés ou prévus. Jette un œil à ton planning."))
            }
        }
        if active.contains("multi_employer") {
            let overlaps: [CTOverlap] = ContratWork.overlaps(facts: facts, since: now, now: now).filter { $0.planned }
            if let first = overlaps.first {
                result.append(ModuleNudge(id: "multi_employer-\(Int(first.start.timeIntervalSince1970))", moduleID: "multi_employer",
                                          priority: 70, symbol: "exclamationmark.triangle", tone: .danger,
                                          title: "Créneaux qui se chevauchent",
                                          message: "\(DonneesText.capitalized(DonneesText.nearDay(first.start, now: now, calendar: calendar))), deux créneaux de taf se marchent dessus."))
            }
        }
        if active.contains("age_rules"), let birth = CTPrefs.birthDate(),
           let change = ContratAge.nextChange(birth: birth, after: now, calendar: calendar),
           change.date.timeIntervalSince(now) < 7 * 86_400 {
            result.append(ModuleNudge(id: "age_rules-\(change.age)", moduleID: "age_rules", priority: 40, symbol: "birthday.cake",
                                      title: "Tes repères changent bientôt",
                                      message: "À \(change.age) ans, certaines règles de travail ne sont plus les mêmes."))
        }
        return result
    }
}
