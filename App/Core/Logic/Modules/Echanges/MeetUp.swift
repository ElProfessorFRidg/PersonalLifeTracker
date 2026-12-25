import Foundation

/// Les heures prises d'une personne sur deux semaines, assez court pour tenir dans un code à montrer.
/// Seulement « pris » ou « libre » par demi-heure, de 8 h à minuit : ni lieu, ni employeur, ni matière.
struct MeetCode: Equatable {
    var name: String
    /// Jours depuis le 1er janvier 2020 : le même nombre sur les deux iPhones.
    var firstDay: Int
    /// Un masque par jour, un bit par demi-heure prise. Nil : planning pas encore connu.
    var days: [UInt32?]

    static let horizon: Int = 14
    static let slots: Int = 32
    static let openingHour: Int = 8
    private static let version: UInt8 = 1

    func mask(on day: Int) -> UInt32? {
        let index: Int = day - firstDay
        return days.indices.contains(index) ? days[index] : nil
    }

    // MARK: Écrire et lire

    var token: String {
        var known: UInt16 = 0
        var masks: [UInt8] = []
        for (i, mask) in days.prefix(MeetCode.horizon).enumerated() {
            guard let mask = mask else { continue }
            known |= 1 << UInt16(i)
            masks += [UInt8(mask >> 24), UInt8(mask >> 16 & 255), UInt8(mask >> 8 & 255), UInt8(mask & 255)]
        }
        let first: UInt16 = UInt16(clamping: firstDay)
        let head: [UInt8] = [MeetCode.version, UInt8(first >> 8), UInt8(first & 255), UInt8(known >> 8), UInt8(known & 255)]
        return Data(head + masks).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init(name: String, firstDay: Int, days: [UInt32?]) {
        self.name = name
        self.firstDay = firstDay
        self.days = days
    }

    /// Nil pour tout ce qui n'est pas exactement un code : il vient de l'extérieur.
    init?(token: String, name: String) {
        guard token.count <= 100 else { return nil }
        var text: String = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text) else { return nil }
        let bytes: [UInt8] = [UInt8](data)
        guard bytes.count >= 5, bytes[0] == MeetCode.version else { return nil }
        let known: UInt16 = UInt16(bytes[3]) << 8 | UInt16(bytes[4])
        guard known != 0, known >> UInt16(MeetCode.horizon) == 0, bytes.count == 5 + known.nonzeroBitCount * 4 else { return nil }
        var at: Int = 5
        var days: [UInt32?] = []
        for i in 0..<MeetCode.horizon {
            guard known & (1 << UInt16(i)) != 0 else { days.append(nil); continue }
            days.append(bytes[at..<(at + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            at += 4
        }
        self.init(name: FirstName.cleaned(name), firstDay: Int(bytes[1]) << 8 | Int(bytes[2]), days: days)
    }

    // MARK: Le lien

    static let moduleID: String = "meet_up"

    var link: String {
        var parts: URLComponents = URLComponents()
        parts.scheme = WidgetLink.scheme
        parts.host = ""
        parts.path = "/\(MeetCode.moduleID)"
        parts.queryItems = [URLQueryItem(name: "c", value: token)] + (name.isEmpty ? [] : [URLQueryItem(name: "n", value: name)])
        return parts.string ?? ""
    }

    /// Le code dans un lien scanné, ou au milieu d'un message collé.
    static func find(in text: String) -> MeetCode? {
        let words: [String] = text.prefix(4000).components(separatedBy: .whitespacesAndNewlines)
        for word in words where word.contains("\(moduleID)?") {
            guard let start = word.range(of: "\(WidgetLink.scheme):"), let url = URLComponents(string: String(word[start.lowerBound...])),
                  let token = url.queryItems?.first(where: { $0.name == "c" })?.value else { continue }
            if let code = MeetCode(token: token, name: url.queryItems?.first { $0.name == "n" }?.value ?? "") { return code }
        }
        return nil
    }

    // MARK: Le mien

    static func dayNumber(_ date: Date, calendar: Calendar) -> Int {
        let origin: Date = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1)) ?? date
        return calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: date)).day ?? 0
    }

    static func date(_ day: Int, calendar: Calendar) -> Date {
        let origin: Date = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1)) ?? Date(timeIntervalSince1970: 0)
        return calendar.date(byAdding: .day, value: day, to: origin) ?? origin
    }

    /// `known` : jours dont le planning est connu. Une semaine vide n'est pas une semaine libre.
    static func make(name: String, busy: [DateInterval], now: Date, calendar: Calendar, known: (Date) -> Bool) -> MeetCode {
        let first: Int = dayNumber(now, calendar: calendar)
        let days: [UInt32?] = (0..<horizon).map { (offset: Int) -> UInt32? in
            let day: Date = date(first + offset, calendar: calendar)
            guard known(day) else { return nil }
            return busy.reduce(UInt32(0)) { $0 | mask($1, on: day, calendar: calendar) }
        }
        return MeetCode(name: FirstName.cleaned(name), firstDay: first, days: days)
    }

    private static func mask(_ busy: DateInterval, on day: Date, calendar: Calendar) -> UInt32 {
        let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        guard busy.duration > 0, busy.start < next, busy.end > day else { return 0 }
        func minutes(_ date: Date) -> Int {
            if date <= day { return 0 }
            if date >= next { return 24 * 60 }
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        // Une demi-heure entamée est prise.
        let from: Int = max(0, (minutes(busy.start) - openingHour * 60) / 30)
        let to: Int = min(slots, Int((Double(minutes(busy.end) - openingHour * 60) / 30).rounded(.up)))
        guard to > from else { return 0 }
        return (from..<to).reduce(UInt32(0)) { $0 | 1 << UInt32($1) }
    }
}

/// Un moment libre pour tout le monde.
struct MeetSlot: Equatable, Identifiable {
    let day: Int
    /// Demi-heures depuis 8 h, fin exclue.
    let from: Int
    let to: Int

    var id: Int { return day * 100 + from }
    var hours: Double { return Double(to - from) / 2 }

    func start(_ calendar: Calendar) -> Date { return at(from, calendar) }
    func end(_ calendar: Calendar) -> Date { return at(to, calendar) }

    private func at(_ slot: Int, _ calendar: Calendar) -> Date {
        let day: Date = MeetCode.date(day, calendar: calendar)
        let minutes: Int = MeetCode.openingHour * 60 + slot * 30
        if minutes >= 24 * 60 { return calendar.date(byAdding: .day, value: 1, to: day) ?? day }
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
    }
}

enum MeetUp {
    /// Une heure et demie au moins : en dessous, le trajet mange tout.
    static let minimum: Int = 3

    /// Les demi-heures libres pour tous, nil si l'un des plannings n'est pas connu ce jour-là.
    static func freeMask(_ codes: [MeetCode], day: Int, now: Date, calendar: Calendar) -> UInt32? {
        var busy: UInt32 = 0
        for code in codes {
            guard let mask = code.mask(on: day) else { return nil }
            busy |= mask
        }
        let today: Int = MeetCode.dayNumber(now, calendar: calendar)
        if day < today { return nil }
        if day == today {
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: now)
            let gone: Int = max(0, min(MeetCode.slots, ((c.hour ?? 0) - MeetCode.openingHour) * 2 + ((c.minute ?? 0) + 29) / 30))
            for slot in 0..<gone { busy |= 1 << UInt32(slot) }
        }
        return ~busy
    }

    static func slots(_ codes: [MeetCode], day: Int, now: Date, calendar: Calendar) -> [MeetSlot] {
        guard let free = freeMask(codes, day: day, now: now, calendar: calendar) else { return [] }
        var result: [MeetSlot] = []
        var start: Int? = nil
        for slot in 0...MeetCode.slots {
            let isFree: Bool = slot < MeetCode.slots && free & (1 << UInt32(slot)) != 0
            if isFree { start = start ?? slot } else if let from = start {
                if slot - from >= minimum { result.append(MeetSlot(day: day, from: from, to: slot)) }
                start = nil
            }
        }
        return result
    }

    static func days(from now: Date, calendar: Calendar) -> [Int] {
        let first: Int = MeetCode.dayNumber(now, calendar: calendar)
        return Array(first..<(first + MeetCode.horizon))
    }

    static func all(_ codes: [MeetCode], now: Date, calendar: Calendar) -> [MeetSlot] {
        return days(from: now, calendar: calendar).flatMap { slots(codes, day: $0, now: now, calendar: calendar) }
    }

    /// Le plus simple à proposer : une soirée ou un week-end, assez long, et bientôt.
    static func best(_ slots: [MeetSlot], now: Date, calendar: Calendar) -> MeetSlot? {
        let today: Int = MeetCode.dayNumber(now, calendar: calendar)
        func score(_ slot: MeetSlot) -> Double {
            let weekday: Int = calendar.component(.weekday, from: MeetCode.date(slot.day, calendar: calendar))
            let evening: Int = slot.to - max(slot.from, 20)
            var value: Double = min(slot.hours, 5)
            if weekday == 1 || weekday == 7 { value += 2 }
            if evening >= 4 { value += weekday == 6 || weekday == 7 ? 3 : 2 }
            return value - Double(slot.day - today) * 0.3
        }
        return slots.max { score($0) == score($1) ? $0.id > $1.id : score($0) < score($1) }
    }

    // MARK: Les mots

    /// « dès 18:00 », « jusqu'à 12:00 », « toute la journée », « de 14:00 à 17:00 ».
    static func hoursText(_ slot: MeetSlot) -> String {
        func clock(_ value: Int) -> String { return Formatting.clock(minutesFromMidnight: MeetCode.openingHour * 60 + value * 30) }
        if slot.from == 0 && slot.to == MeetCode.slots { return "toute la journée" }
        if slot.to == MeetCode.slots { return "dès \(clock(slot.from))" }
        if slot.from == 0 { return "jusqu'à \(clock(slot.to))" }
        return "de \(clock(slot.from)) à \(clock(slot.to))"
    }

    static func dayText(_ day: Int, now: Date, calendar: Calendar) -> String {
        let left: Int = day - MeetCode.dayNumber(now, calendar: calendar)
        if left == 0 { return "Aujourd'hui" }
        if left == 1 { return "Demain" }
        return DonneesText.capitalized(DonneesText.day(MeetCode.date(day, calendar: calendar), calendar: calendar))
    }

    static func people(_ names: [String]) -> String {
        let shown: [String] = names.map { $0.isEmpty ? "ton pote" : $0 }
        guard let last = shown.last else { return "" }
        return shown.count == 1 ? last : shown.dropLast().joined(separator: ", ") + " et " + last
    }

    /// « Toi, Léa et Tom ».
    static func everyone(_ names: [String]) -> String {
        return (names.count == 1 ? "Toi et " : "Toi, ") + people(names)
    }

    static func proposal(_ slot: MeetSlot, now: Date, calendar: Calendar) -> String {
        return "On se voit \(dayText(slot.day, now: now, calendar: calendar).lowercased()) \(hoursText(slot)) ?"
    }

    /// Le message sert aussi à qui n'a pas l'app : les moments libres sont écrits au-dessus du lien.
    static func invitation(_ mine: MeetCode, now: Date, calendar: Calendar) -> String {
        let free: [MeetSlot] = all([mine], now: now, calendar: calendar)
        let evenings: [MeetSlot] = free.filter { (slot: MeetSlot) -> Bool in
            let weekday: Int = calendar.component(.weekday, from: MeetCode.date(slot.day, calendar: calendar))
            return weekday == 1 || weekday == 7 || slot.to - max(slot.from, 20) >= 4
        }
        let lines: [String] = evenings.prefix(6).map { "\(dayText($0.day, now: now, calendar: calendar)) \(hoursText($0))" }
        return (["On se voit quand ? Je suis libre :"] + lines + ["", mine.link]).joined(separator: "\n")
    }
}

// MARK: Le carnet

struct MeetFriend: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var token: String
    /// Compté dans la comparaison.
    var isOn: Bool = true

    var code: MeetCode? { return MeetCode(token: token, name: name) }

    /// Tout est passé : il faut un code plus récent.
    func isOver(now: Date, calendar: Calendar) -> Bool {
        guard let code = code, let last = code.days.lastIndex(where: { $0 != nil }) else { return true }
        return code.firstDay + last < MeetCode.dayNumber(now, calendar: calendar)
    }
}

struct MeetData: Codable, Equatable {
    static let maxFriends: Int = 12
    var friends: [MeetFriend] = []

    private static let file: JSONFileStore<MeetData> = JSONFileStore<MeetData>(fileName: "module_meet_up.json")

    static func load() -> MeetData { return file.load(defaultValue: MeetData()) }
    func save() { _ = MeetData.file.save(self) }

    /// Le même prénom : son planning a changé, il remplace l'ancien.
    mutating func receive(_ code: MeetCode) {
        for i in friends.indices { friends[i].isOn = false }
        if let index = friends.firstIndex(where: { DonneesText.fold($0.name) == DonneesText.fold(code.name) }) {
            friends[index].token = code.token
            friends[index].isOn = true
            friends.insert(friends.remove(at: index), at: 0)
        } else {
            friends.insert(MeetFriend(name: code.name, token: code.token), at: 0)
            friends = Array(friends.prefix(MeetData.maxFriends))
        }
    }
}
