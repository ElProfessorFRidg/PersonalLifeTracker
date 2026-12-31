import Foundation

/// Un départ prêt à toucher sur un écran encore vide : la date, la durée et le lieu sont déjà remplis.
struct Starter: Identifiable, Equatable {
    let id: String
    let title: String
    var detail: String? = nil
    let start: Date
    let end: Date
    /// Session ou créneau d'origine.
    var sourceID: UUID? = nil
}

/// Ce que l'app connaît déjà et qui peut remplir un écran vide. Pur.
enum Starters {
    static let limit: Int = 3

    /// Carnet d'échanges : tes prochains créneaux de taf, ceux qu'un collègue peut prendre.
    static func swaps(facts: AppFacts, now: Date, calendar: Calendar) -> [Starter] {
        let end: Date = now.addingTimeInterval(21 * 86_400)
        return facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work && $0.start > now && $0.start < end }
            .sorted { $0.start < $1.start }.prefix(limit)
            .map { (s: ShiftFact) -> Starter in
                Starter(id: s.id.uuidString, title: title(s.start, calendar: calendar), detail: hours(s.start, s.end, calendar: calendar),
                        start: s.start, end: s.end, sourceID: s.id)
            }
    }

    /// Notes de journée : une ligne par jour, avec ses lieux. Un seul lieu : la note s'y rattache.
    static func notes(facts: AppFacts, now: Date, calendar: Calendar) -> [Starter] {
        var result: [Starter] = []
        for s in facts.sessions.sorted(by: { $0.start > $1.start }) {
            guard let end = s.end, s.start > now.addingTimeInterval(-7 * 86_400) else { continue }
            let name: String = s.placeName ?? s.activity.title
            if let last = result.last, calendar.isDate(last.start, inSameDayAs: s.start) {
                let places: String = last.detail ?? ""
                if places.components(separatedBy: ", ").contains(name) { continue }
                // Du plus tôt au plus tard. Plusieurs lieux : la note est celle du jour.
                result[result.count - 1] = Starter(id: last.id, title: last.title, detail: "\(name), \(places)", start: s.start, end: last.end, sourceID: nil)
                continue
            }
            if result.count >= limit { break }
            result.append(Starter(id: s.id.uuidString, title: title(s.start, calendar: calendar), detail: name, start: s.start, end: end, sourceID: s.id))
        }
        return result
    }

    /// Périodes bloquées : le prochain week-end, les soirs de fête et le prochain férié.
    static func blocks(now: Date, calendar: Calendar) -> [Starter] {
        let today: Date = calendar.startOfDay(for: now)
        var result: [Starter] = []
        // Le samedi et le dimanche, c'est le week-end d'après qui se prépare.
        let weekday: Int = calendar.component(.weekday, from: today)
        let toSaturday: Int = weekday == 1 ? 6 : (weekday == 7 ? 7 : 7 - weekday)
        if let saturday = calendar.date(byAdding: .day, value: toSaturday, to: today), let sunday = calendar.date(byAdding: .day, value: 1, to: saturday) {
            result.append(Starter(id: "weekend", title: "Le week-end", detail: "\(title(saturday, calendar: calendar)) et dimanche", start: saturday, end: sunday))
        }
        for offset in 0...45 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let c: DateComponents = calendar.dateComponents([.month, .day], from: day)
            let eve: String? = c.month == 12 && c.day == 24 ? "Le réveillon de Noël" : (c.month == 12 && c.day == 31 ? "Le réveillon du 31" : nil)
            if let eve = eve {
                result.append(Starter(id: "eve\(c.day ?? 0)", title: eve, detail: title(day, calendar: calendar), start: day, end: day))
            } else if offset > 0, let holiday = SchoolCalendarRules.holiday(on: day, calendar: calendar) {
                result.append(Starter(id: "holiday\(offset)", title: holiday.name, detail: title(day, calendar: calendar), start: day, end: day))
            }
        }
        return Array(result.sorted { $0.start < $1.start }.prefix(limit))
    }

    /// Emploi du temps : les cours que l'app t'a vu suivre ces deux dernières semaines, et qui n'y sont pas encore.
    /// Les heures sont ramenées à la demi-heure : on arrive à 8 h 05 au cours de 8 h.
    static func classes(facts: AppFacts, known: [SchoolCourse], now: Date, calendar: Calendar) -> [SchoolCourse] {
        if known.count > 5 { return [] }
        var result: [SchoolCourse] = []
        for s in facts.sessions.sorted(by: { $0.start > $1.start }) {
            guard s.activity == .education, let end = s.end, s.start > now.addingTimeInterval(-14 * 86_400) else { continue }
            let weekday: Int = (calendar.component(.weekday, from: s.start) + 5) % 7 + 1
            let start: Int = halfHour(s.start, calendar: calendar)
            let finish: Int = min(start + max(30, halfHour(minutes: Int(end.timeIntervalSince(s.start)) / 60)), 24 * 60)
            let isTaken: Bool = (known + result).contains { $0.weekday == weekday && $0.startMinutes < finish && start < $0.endMinutes }
            if isTaken || finish <= start { continue }
            result.append(SchoolCourse(subject: "", weekday: weekday, startMinutes: start, endMinutes: finish, placeUID: s.placeID))
        }
        return result.sorted { ($0.weekday, $0.startMinutes) < ($1.weekday, $1.startMinutes) }
    }

    private static func halfHour(_ date: Date, calendar: Calendar) -> Int {
        return halfHour(minutes: calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date))
    }

    private static func halfHour(minutes: Int) -> Int { return (minutes + 15) / 30 * 30 }

    private static func title(_ date: Date, calendar: Calendar) -> String {
        return DonneesText.capitalized(DonneesText.dayTitle(date, calendar: calendar))
    }

    private static func hours(_ start: Date, _ end: Date, calendar: Calendar) -> String {
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }
}
