import Foundation

/// Un événement du Calendrier de l'iPhone, réduit à ce que le planning utilise.
struct CalendarPlanningEvent: Equatable {
    let calendarID: String
    let title: String
    let start: Date
    let end: Date
    var isAllDay: Bool = false
    var isCancelled: Bool = false
}

/// Ce que l'utilisateur a choisi pour un calendrier.
struct CalendarPlanningSource: Codable, Equatable {
    var activityRaw: String
    /// Vide : tous les événements.
    var keyword: String = ""
    var placeUID: UUID? = nil

    var activity: ActivityType { return ActivityType(rawValue: activityRaw) ?? .work }
}

struct CalendarPlanningState: Codable, Equatable {
    var sources: [String: CalendarPlanningSource] = [:]
    /// Créneaux déjà repris, par calendrier : un créneau que tu supprimes ici ne revient pas.
    var known: [String: [String]] = [:]
}

struct CalendarPlanningShift: Equatable {
    let start: Date
    let end: Date
    let activity: ActivityType
    let placeUID: UUID?
    let note: String
}

struct CalendarPlanningChange: Equatable {
    var added: [CalendarPlanningShift] = []
    var removed: [UUID] = []
    var state: CalendarPlanningState
}

/// Planning qui suit le Calendrier de l'iPhone. Pur : seul le futur change, jamais un créneau saisi ou modifié à la main.
enum CalendarPlanningRules {
    static let shiftSource: String = "calendar"
    static let horizonDays: Int = 60
    static let minMinutes: Int = 15
    static let maxHours: Int = 16

    static func key(activity: ActivityType, start: Date, end: Date, note: String) -> String {
        return "\(activity.rawValue)|\(Int(start.timeIntervalSince1970) / 60)|\(Int(end.timeIntervalSince1970) / 60)|\(note)"
    }

    /// `available` : calendriers encore présents sur l'iPhone. Un calendrier disparu ne vide pas le planning.
    static func change(events: [CalendarPlanningEvent], available: Set<String>, shifts: [ShiftFact],
                       state: CalendarPlanningState, now: Date) -> CalendarPlanningChange {
        var result: CalendarPlanningChange = CalendarPlanningChange(state: state)
        var taken: [ShiftFact] = shifts
        for id in available.sorted() {
            let before: Set<String> = Set(state.known[id] ?? [])
            let wanted: [CalendarPlanningShift] = state.sources[id].map { planned(events.filter { $0.calendarID == id }, source: $0) } ?? []
            let keys: Set<String> = Set(wanted.map { key(activity: $0.activity, start: $0.start, end: $0.end, note: $0.note) })
            for s in shifts where s.source == shiftSource && s.start > now {
                let own: String = key(activity: s.activity, start: s.start, end: s.end, note: s.note)
                if before.contains(own) && !keys.contains(own) && !result.removed.contains(s.id) { result.removed.append(s.id) }
            }
            taken.removeAll { result.removed.contains($0.id) }
            for w in wanted where w.end > now && !before.contains(key(activity: w.activity, start: w.start, end: w.end, note: w.note)) {
                if taken.contains(where: { $0.start == w.start && $0.end == w.end && $0.activity == w.activity }) { continue }
                result.added.append(w)
                taken.append(ShiftFact(start: w.start, end: w.end, activity: w.activity))
            }
            result.state.known[id] = keys.isEmpty ? nil : keys.sorted()
        }
        return result
    }

    /// Événements repris comme créneaux. Journées entières, annulations et durées impossibles écartées.
    static func planned(_ events: [CalendarPlanningEvent], source: CalendarPlanningSource) -> [CalendarPlanningShift] {
        let word: String = folded(source.keyword)
        return events.filter { (e: CalendarPlanningEvent) -> Bool in
            let minutes: Double = e.end.timeIntervalSince(e.start) / 60
            if e.isAllDay || e.isCancelled || minutes < Double(minMinutes) || minutes > Double(maxHours * 60) { return false }
            let title: String = folded(e.title)
            if isCancelledTitle(title) { return false }
            return word.isEmpty || title.contains(word)
        }.map { (e: CalendarPlanningEvent) -> CalendarPlanningShift in
            // Le titre d'un cours est sa matière. Celui d'un créneau de taf répète les heures.
            let note: String = source.activity == .education ? String(e.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) : ""
            return CalendarPlanningShift(start: e.start, end: e.end, activity: source.activity, placeUID: source.placeUID, note: note)
        }.sorted { $0.start < $1.start }
    }

    /// « COURS ANNULÉ », « Prof. absent » : les emplois du temps en ligne gardent l'événement et changent son titre.
    private static func isCancelledTitle(_ title: String) -> Bool {
        return ["annule", "prof absent", "prof. absent", "professeur absent", "cancelled", "canceled"].contains(where: { title.contains($0) })
    }

    /// Ce que le nom du calendrier laisse penser, pour le mettre en premier. Jamais choisi à ta place.
    static func looksUseful(_ title: String) -> Bool {
        let words: [String] = ["pronote", "ecole directe", "ecoledirecte", "emploi du temps", "edt", "cours", "lycee", "fac", "univ",
                               "skello", "combo", "planning", "travail", "taf", "boulot", "shift", "work", "job", "horaire"]
        let name: String = folded(title)
        return words.contains(where: { name.contains($0) })
    }

    private static func folded(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
    }
}
