import Foundation

/// Les collègues sur un planning d'équipe déjà lu : chaque autre ligne du tableau, avec ses créneaux (section 120). Pur.
enum ScheduleTeamReader {
    struct Mate: Equatable {
        let name: String
        var slots: [EchTeamSlot]
        /// Lundis couverts par le planning.
        let weeks: [Date]
        /// Faux si une case de sa ligne n'a pas été lue : un jour vide ne veut alors plus dire « libre ».
        let isComplete: Bool
        /// Les jours de ces cases : la personne est sur le planning, son horaire reste à voir.
        var unread: [Date] = []
    }

    /// Au-delà, ce n'est plus une équipe : une liste de clients ou de produits.
    static let maximum: Int = 60

    /// `options` : les mêmes que pour ta lecture, `mine` : ta ligne.
    static func mates(lines: [OCRTextLine], options: ScheduleParseOptions, rowNames: [String], mine: Int?) -> [Mate] {
        guard let mine = mine, rowNames.count >= 2, rowNames.count <= maximum else { return [] }
        let short: [String] = rowNames.map { shortName($0) }
        var result: [Mate] = []
        for index in rowNames.indices where index != mine && isPerson(rowNames[index]) {
            var one: ScheduleParseOptions = options
            one.forcedRowIndex = index
            let read: ScheduleParseResult = ScheduleReader.read(lines: lines, options: one)
            if read.failure != nil || read.rowNames != rowNames { continue }
            let slots: [EchTeamSlot] = read.shifts.filter { $0.level != .low }.map { (s: ParsedShift) -> EchTeamSlot in
                let span: (start: Date, end: Date) = s.interval(calendar: options.calendar)
                return EchTeamSlot(start: span.start, end: span.end)
            }
            let days: [Date] = read.shifts.map { $0.day } + read.restDays.map { $0.day } + [read.weekStart].compactMap { $0 }
            let weeks: Set<Date> = Set(days.map { PlanningRules.weekStart(for: $0, calendar: options.calendar) })
            if weeks.isEmpty { continue }
            let isShared: Bool = short.filter { $0.caseInsensitiveCompare(short[index]) == .orderedSame }.count > 1
            result.append(Mate(name: isShared ? tidy(rowNames[index]) : short[index], slots: slots, weeks: weeks.sorted(),
                               isComplete: read.unreadable.isEmpty && slots.count == read.shifts.count && read.matchesTotal != false,
                               unread: read.unreadable.map { $0.day } + read.shifts.filter { $0.level == .low }.map { $0.day }))
        }
        return result
    }

    /// Remplace les semaines lues de chacun, sans toucher aux autres semaines ni aux autres personnes.
    static func merging(_ team: [EchMember], mates: [Mate], calendar: Calendar) -> [EchMember] {
        var result: [EchMember] = team
        for mate in mates {
            for monday in mate.weeks {
                let next: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
                result = EchTeamRules.merging(result, name: mate.name, monday: monday,
                                              slots: mate.slots.filter { $0.start >= monday && $0.start < next }, calendar: calendar)
                if !mate.isComplete, let index = result.firstIndex(where: { $0.name.caseInsensitiveCompare(mate.name) == .orderedSame }) {
                    result[index].weeks.removeAll { $0 == monday }
                    result[index].unread = (result[index].unread ?? []) + mate.unread.filter { $0 >= monday && $0 < next }
                }
            }
        }
        return result
    }

    private static func isPerson(_ name: String) -> Bool {
        let letters: String = String(ScheduleTextParser.fold(name).filter { $0.isLetter || $0 == " " }).trimmingCharacters(in: .whitespaces)
        if letters.count < 2 { return false }
        let notPeople: Set<String> = ["total", "totaux", "besoin", "besoins", "effectif", "effectifs", "ouverture", "fermeture", "note", "notes", "date", "semaine"]
        return Set(letters.split(separator: " ").map { String($0) }).isDisjoint(with: notPeople)
    }

    /// « DUPONT Léa » donne « Léa D. », « LEA » donne « Lea ». Sans nom en capitales, on garde ce qui est écrit.
    static func shortName(_ raw: String) -> String {
        let words: [String] = tidyWords(raw)
        let isUpper: (String) -> Bool = { (w: String) -> Bool in w.filter { $0.isLetter }.count > 1 && w == w.uppercased() }
        let last: [String] = words.filter(isUpper)
        let first: [String] = words.filter { !isUpper($0) }
        guard !last.isEmpty, first.contains(where: { $0.filter { $0.isLetter }.count > 1 }), let initial = last[0].first else { return tidy(raw) }
        return "\(first.joined(separator: " ")) \(initial)."
    }

    private static func tidy(_ raw: String) -> String {
        return tidyWords(raw).map { (w: String) -> String in w.count > 2 && w == w.uppercased() ? w.capitalized : w }.joined(separator: " ")
    }

    private static func tidyWords(_ raw: String) -> [String] {
        return raw.replacingOccurrences(of: ",", with: " ").split(separator: " ").map { String($0) }
    }
}
