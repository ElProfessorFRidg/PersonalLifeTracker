import Foundation

/// Un job à qui donner un planning lu.
struct PlanningJob: Identifiable, Equatable {
    /// L'employeur.
    let id: UUID
    let name: String
    let words: Set<String>
    let places: [UUID]
    /// Ses créneaux connus, pour reconnaître ses heures.
    let known: [DateInterval]

    /// Un créneau sans lieu ni employeur peut être à lui.
    func owns(employerID: UUID?, placeID: UUID?) -> Bool {
        if let employer = employerID { return employer == id }
        return placeID.map { places.contains($0) } ?? true
    }
}

/// Deux jobs ou plus : à qui est ce planning ? Le nom écrit d'abord, puis les heures habituelles. Dans le doute, l'app demande. Pur.
enum PlanningJobs {
    static func of(_ facts: AppFacts, now: Date, calendar: Calendar) -> [PlanningJob] {
        let from: Date = now.addingTimeInterval(-60 * 86_400)
        let to: Date = now.addingTimeInterval(60 * 86_400)
        return AskJobs.split(facts, now: now, calendar: calendar).compactMap { (job: AskJob) -> PlanningJob? in
            guard let contract = job.facts.contracts.last(where: { $0.employerID != nil }), let employer = contract.employerID else { return nil }
            let known: [DateInterval] = job.facts.shifts.filter { $0.activity == .work && $0.start > from && $0.start < to && $0.end > $0.start }
                .map { DateInterval(start: $0.start, end: $0.end) }
            return PlanningJob(id: employer, name: job.name, words: job.words, places: contract.placeIDs, known: known)
        }
    }

    static func guess(_ text: String, slots: [DateInterval], jobs: [PlanningJob], calendar: Calendar) -> PlanningJob? {
        if jobs.count < 2 { return jobs.first }
        let words: Set<String> = Set(DonneesText.words(text))
        let named: [PlanningJob] = jobs.filter { !$0.words.isDisjoint(with: words) }
        if named.count == 1 { return named.first }
        if slots.isEmpty { return nil }
        let scores: [(job: PlanningJob, count: Int)] = jobs.map { (job: PlanningJob) -> (job: PlanningJob, count: Int) in
            (job, slots.filter { looks($0, like: job.known, calendar: calendar) }.count)
        }.sorted { $0.count > $1.count }
        guard scores[0].count > scores[1].count, scores[0].count * 2 > slots.count else { return nil }
        return scores[0].job
    }

    /// Déjà bossé à ces heures-là, à une demi-heure près, le même jour de la semaine.
    private static func looks(_ slot: DateInterval, like known: [DateInterval], calendar: Calendar) -> Bool {
        func minutes(_ date: Date) -> Int { return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
        let weekday: Int = calendar.component(.weekday, from: slot.start)
        return known.contains { (k: DateInterval) -> Bool in
            calendar.component(.weekday, from: k.start) == weekday && abs(minutes(k.start) - minutes(slot.start)) <= 30 && abs(minutes(k.end) - minutes(slot.end)) <= 30
        }
    }
}
