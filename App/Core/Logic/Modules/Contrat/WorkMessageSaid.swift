import Foundation

/// « Je peux pas venir samedi », « j'aurai 20 min de retard » : ce que la phrase dit déjà entre dans le message. Pur.
struct WorkMessageSaid: Equatable {
    var day: Date? = nil
    var delay: Int? = nil
    var leave: DateInterval? = nil

    static func read(_ text: String, now: Date, calendar: Calendar) -> WorkMessageSaid {
        let words: [String] = DonneesText.words(text)
        let flat: String = DonneesText.fold(text)
        var said: WorkMessageSaid = WorkMessageSaid()
        // « Je veux partir en vacances du 3 au 10 août ? » : les dates commencent au mot « vacances ».
        let tail: String = flat.replacingOccurrences(of: "?", with: "").range(of: "\\b(?:vacances|conges?)\\b.*$", options: .regularExpression)
            .map { String(flat.replacingOccurrences(of: "?", with: "")[$0]) } ?? ""
        if let found = LeaveWish.read(tail, now: now, calendar: calendar) {
            said.leave = DateInterval(start: found.first, end: max(found.first, found.last))
        } else if DonneesText.hasStem(words, ["vacance", "conge"]), let index = DonneesText.months.firstIndex(where: { words.contains(DonneesText.fold($0)) }) {
            said.leave = firstWeek(of: index + 1, now: now, calendar: calendar)
        }
        if let day = AskContext.nextDay(words, now: now, calendar: calendar), day >= calendar.startOfDay(for: now) { said.day = day }
        if flat.contains("demi-heure") || flat.contains("demi heure") { said.delay = 30 }
        if flat.contains("quart d'heure") || flat.contains("1/4 d'heure") { said.delay = 15 }
        if let found = DonneesText.matches("\\b(\\d{1,3}) ?(?:min|mn|minutes?)\\b", in: flat).first, found.count > 1, let minutes = Int(found[1]), (1...180).contains(minutes) { said.delay = minutes }
        return said
    }

    /// Le créneau de ce jour-là, pour « je suis malade, je viendrai pas samedi ».
    func shift(in shifts: [ShiftFact], calendar: Calendar) -> ShiftFact? {
        guard let day = day else { return nil }
        return shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }.min { $0.start < $1.start }
    }

    /// « En août » : la première semaine entière, à déplacer.
    private static func firstWeek(of month: Int, now: Date, calendar: Calendar) -> DateInterval? {
        let current: DateComponents = calendar.dateComponents([.year, .month], from: now)
        let year: Int = (current.year ?? 2026) + (month <= (current.month ?? 1) ? 1 : 0)
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
        let shift: Int = (9 - calendar.component(.weekday, from: first)) % 7
        guard let monday = calendar.date(byAdding: .day, value: shift, to: first), let sunday = calendar.date(byAdding: .day, value: 6, to: monday) else { return nil }
        return DateInterval(start: monday, end: sunday)
    }
}
