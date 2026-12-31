import Foundation

/// « Mêmes horaires que la semaine dernière, sauf samedi 10h-14h » : les créneaux déjà notés sont recopiés. Pur.
enum PlanningRepeat {
    struct Wish: Equatable {
        /// Lundis de la semaine à recopier et de celle à remplir.
        let source: Date
        let target: Date
        /// Jours retirés, 0 = lundi.
        let excluded: Set<Int>
        /// Le message sans la demande de recopie : ce qui reste corrige certains jours.
        let rest: String
    }

    private static let same: String = "(?:memes? (?:horaires?|planning|heures?|shifts?|creneaux|jours|chose|semaine)|pareil|idem|comme|identique)"
    private static let last: String = "(?:semaine|sem) (?:derniere|passee|precedente|d.avant|prec)\\b"
    private static let this: String = "cette (?:semaine|sem)\\b"
    private static let habit: String = "(?<!finis )(?<!finiras )(?<!fin )(?<!commences )(?<!commenceras )(?<!arrives )(?<!debut )comme d.hab(?:itude)?\\b|comme (?:toujours|chaque semaine)|horaires? habituels?|planning habituel"
    private static let next: String = "(?:semaine|sem) (?:prochaine|pro|suivante|d.apres)\\b|la prochaine semaine"

    /// nil si le message ne demande pas de recopier une semaine.
    static func find(_ text: String, week: Date, guessesWeek: Bool, known: [DateInterval], now: Date, calendar: Calendar) -> Wish? {
        let folded: String = DonneesText.fold(text.replacingOccurrences(of: "\n", with: " . "))
        let current: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let coming: Date = PlanningRules.shiftWeek(current, by: 1, calendar: calendar)
        let chosen: Date = PlanningRules.weekStart(for: week, calendar: calendar)
        var target: Date = guessesWeek && matches(next, folded) != nil ? coming : chosen
        let source: Date
        let phrase: String
        if let found = matches(same + "[^.!?]{0,16}?" + last, folded) {
            phrase = found
            source = PlanningRules.shiftWeek(target, by: -1, calendar: calendar)
        } else if let found = matches(same + "[^.!?]{0,16}?" + this, folded) {
            phrase = found
            source = current
            if target <= current { target = coming }
        } else if let found = matches(habit, folded) {
            phrase = found
            // La dernière semaine qui avait des créneaux.
            let before: [Date] = known.map { $0.start }.filter { $0 < target }
            source = before.max().map { PlanningRules.weekStart(for: $0, calendar: calendar) } ?? PlanningRules.shiftWeek(target, by: -1, calendar: calendar)
        } else {
            return nil
        }
        let wish: Wish = Wish(source: source, target: target, excluded: excluded(folded), rest: rest(folded, without: phrase))
        // Reçu en fin de semaine : tout serait déjà passé, c'est la semaine suivante.
        let moved: [DateInterval] = shifts(wish, known: known, calendar: calendar)
        if guessesWeek, !moved.isEmpty, target == current, moved.allSatisfy({ $0.end <= now }) {
            let isHabit: Bool = matches(habit, folded) != nil && matches(last, folded) == nil
            return Wish(source: isHabit ? source : current, target: coming, excluded: wish.excluded, rest: wish.rest)
        }
        return wish
    }

    /// Créneaux de la semaine source, aux mêmes heures dans la semaine visée.
    static func shifts(_ wish: Wish, known: [DateInterval], calendar: Calendar) -> [DateInterval] {
        let end: Date = PlanningRules.shiftWeek(wish.source, by: 1, calendar: calendar)
        let days: Int = calendar.dateComponents([.day], from: wish.source, to: wish.target).day ?? 7
        return known.filter { $0.start >= wish.source && $0.start < end }.sorted { $0.start < $1.start }.compactMap { (slot: DateInterval) -> DateInterval? in
            if wish.excluded.contains(ScheduleTextParser.weekdayIndex(slot.start, calendar)) { return nil }
            guard let from = calendar.date(byAdding: .day, value: days, to: slot.start), let to = calendar.date(byAdding: .day, value: days, to: slot.end), to > from else { return nil }
            return DateInterval(start: from, end: to)
        }
    }

    /// « sauf samedi 10h-14h » : l'heure écrite est la nouvelle, ce n'est pas un refus.
    private static func rest(_ folded: String, without phrase: String) -> String {
        return folded.replacingOccurrences(of: phrase, with: " ")
            .replacingOccurrences(of: "\\b(?:sauf|hormis|excepte|a part)(?: que)?\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: " . ", with: "\n")
    }

    /// « sauf samedi », « mais pas le lundi et mardi ».
    private static func excluded(_ folded: String) -> Set<Int> {
        let day: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|week.?end)"
        guard let part = matches("(?:sauf|hormis|excepte|mais pas|a part)(?: que)?(?: (?:le|les|du|au|pour|ce))? " + day + "(?:(?: ?,| et| ni)(?: (?:le|les|du))? " + day + ")*", folded) else { return [] }
        var days: Set<Int> = []
        for word in DonneesText.words(part) { if let index = ScheduleTextParser.weekday(ofWord: word) { days.insert(index) } }
        if part.contains("week") { days.formUnion([5, 6]) }
        return days
    }

    private static func matches(_ pattern: String, _ text: String) -> String? {
        return text.range(of: "\\b" + "(?:" + pattern + ")", options: .regularExpression).map { String(text[$0]) }
    }
}
