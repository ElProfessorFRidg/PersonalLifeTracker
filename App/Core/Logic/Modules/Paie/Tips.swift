import Foundation

/// Les pourboires d'un service.
struct Tip: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var date: Date
    var cents: Int
    /// Le service auquel ils vont. Nil : aucun trouvé ce jour-là.
    var sessionID: UUID? = nil
}

struct TipsData: Codable, Equatable {
    var tips: [Tip] = []

    static func load() -> TipsData {
        let file: JSONFileStore<TipsData> = ArgentStore.file("tips")
        return file.load(defaultValue: TipsData())
    }

    func save() {
        let file: JSONFileStore<TipsData> = ArgentStore.file("tips")
        file.save(self)
    }
}

/// Ce que les pourboires disent des services. Pur.
enum Tips {
    /// Les pièces et billets à toucher, du plus petit au plus grand.
    static let pieces: [Int] = [20, 50, 100, 200, 500, 1000, 2000]
    /// Une journée de semaine compte à partir de deux services : une seule bonne soirée ne fait pas une règle.
    static let minimumShifts: Int = 2

    static func total(_ tips: [Tip], in period: DateInterval) -> Int {
        return tips.reduce(0) { $0 + ($1.date >= period.start && $1.date < period.end ? $1.cents : 0) }
    }

    /// D'où chercher le service : maintenant, ou la fin d'un jour passé.
    static func spot(_ day: Date?, now: Date, calendar: Calendar) -> Date {
        return day.flatMap { calendar.date(bySettingHour: 23, minute: 59, second: 0, of: $0) } ?? now
    }

    /// Le service qui vient de finir ou qui tourne, sinon le dernier du même jour.
    static func session(for date: Date, facts: AppFacts, now: Date, calendar: Calendar) -> SessionFact? {
        let work: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.start <= date }
        guard let last = work.max(by: { $0.start < $1.start }) else { return nil }
        let end: Date = last.end ?? now
        let isClose: Bool = date <= end || date.timeIntervalSince(end) < 12 * 3600
        return isClose || calendar.isDate(last.start, inSameDayAs: date) ? last : nil
    }

    /// Un service et ce qu'il a rapporté en pourboires.
    struct Shift: Equatable {
        let start: Date
        let minutes: Int
        let cents: Int
    }

    /// Tous les services depuis le premier pourboire noté : un service sans rien compte pour zéro.
    static func shifts(_ tips: [Tip], facts: AppFacts, now: Date) -> [Shift] {
        guard let first = tips.map({ $0.date }).min() else { return [] }
        let bySession: [UUID: Int] = tips.reduce(into: [:]) { (sums: inout [UUID: Int], tip: Tip) in
            if let id = tip.sessionID { sums[id, default: 0] += tip.cents }
        }
        return facts.sessions.compactMap { (session: SessionFact) -> Shift? in
            guard session.activity == .work, let end = session.end, end > session.start, end > first || bySession[session.id] != nil else { return nil }
            return Shift(start: session.start, minutes: Int(end.timeIntervalSince(session.start) / 60), cents: bySession[session.id] ?? 0)
        }
    }

    /// Ce qu'une heure rapporte en plus, en centimes. Nil sans une heure de service.
    static func perHour(_ shifts: [Shift]) -> Int? {
        let minutes: Int = shifts.reduce(0) { $0 + $1.minutes }
        return minutes < 60 ? nil : Int((Double(shifts.reduce(0) { $0 + $1.cents }) * 60 / Double(minutes)).rounded())
    }

    /// Par jour de la semaine, lundi en premier : centimes par heure, nil sans assez de services.
    static func byWeekday(_ shifts: [Shift], calendar: Calendar) -> [Int?] {
        return (0..<7).map { (index: Int) -> Int? in
            let same: [Shift] = shifts.filter { (calendar.component(.weekday, from: $0.start) + 5) % 7 == index }
            return same.count < minimumShifts ? nil : perHour(same)
        }
    }

    /// « Le samedi rapporte le plus ». Nil tant qu'un seul jour est comparable, ou à égalité.
    static func bestDay(_ days: [Int?]) -> Int? {
        let known: [(index: Int, cents: Int)] = days.enumerated().compactMap { (index: Int, cents: Int?) in cents.map { (index: index, cents: $0) } }
        guard known.count >= 2, let top = known.max(by: { $0.cents < $1.cents }), top.cents > 0,
              known.filter({ $0.cents == top.cents }).count == 1 else { return nil }
        return top.index
    }

    /// Le tas à poser dans le verre pour cette somme, les plus grosses d'abord.
    static func change(_ cents: Int) -> [Int] {
        var left: Int = cents
        var result: [Int] = []
        for piece in pieces.reversed() {
            while left >= piece && result.count < 40 {
                result.append(piece)
                left -= piece
            }
        }
        return result
    }

    static func isNote(_ piece: Int) -> Bool { return piece >= 500 }

    // MARK: Le tas dans le verre

    /// Une place par pièce : `x` de -1 à 1 depuis le milieu, `y` depuis le fond, en points pour un verre de 100 de large au fond.
    struct Place: Equatable {
        let x: Double
        let y: Double
        let angle: Double
    }

    static let mostCoins: Int = 34
    static let mostNotes: Int = 7

    /// Les pièces tombent là où le tas est le plus bas, le milieu d'abord. Les billets se plantent derrière, en éventail.
    static func pile(_ pieces: [Int]) -> [Place] {
        let columns: [Double] = [0, -0.42, 0.42, -0.8, 0.8]
        var heights: [Double] = [0, 2, 3, 5, 6]
        var notes: Int = 0
        return pieces.enumerated().map { (index: Int, piece: Int) -> Place in
            let jitter: Double = Double((index * 37 + piece) % 11) / 11 - 0.5
            if isNote(piece) {
                let turn: Double = Double((notes + 1) / 2) * (notes % 2 == 0 ? 1 : -1)
                notes += 1
                return Place(x: turn * 0.2, y: 34 + abs(turn) * -3, angle: turn * 9 + jitter * 4)
            }
            let low: Int = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let y: Double = heights[low] + radius(piece)
            heights[low] += radius(piece) * 1.25
            return Place(x: columns[low] + jitter * 0.1, y: y, angle: jitter * 50)
        }
    }

    static func radius(_ piece: Int) -> Double {
        switch piece {
        case 200: return 14.5
        case 100: return 13
        case 50: return 13.5
        default: return 12
        }
    }

    static func pieceText(_ piece: Int) -> String { return piece < 100 ? "\(piece) c" : "\(piece / 100) €" }

    /// Un service fini il y a moins de trois heures, sans pourboire noté. Seulement pour qui en note déjà.
    static func nudge(_ data: TipsData, facts: AppFacts, now: Date) -> ModuleNudge? {
        guard !data.tips.isEmpty, let last = facts.sessions.filter({ $0.activity == .work && $0.end != nil }).max(by: { $0.start < $1.start }),
              let end = last.end, now >= end, now.timeIntervalSince(end) < 3 * 3600, last.end.map({ $0.timeIntervalSince(last.start) >= 3600 }) ?? false,
              !data.tips.contains(where: { $0.sessionID == last.id }) else { return nil }
        return ModuleNudge(id: "tips-\(last.id.uuidString)", moduleID: "tips", priority: 66, symbol: "eurosign.circle", title: "T'as eu des pourboires ?",
                           message: "Service fini à \(Formatting.clock(end, calendar: Calendar.current))")
    }

    // MARK: Un lieu à pourboires

    private static let placeWords: Set<String> = ["resto", "restaurant", "bar", "cafe", "brasserie", "bistro", "bistrot", "pizzeria", "creperie", "glacier", "hotel", "pub",
                                                  "burger", "traiteur", "coiffure", "coiffeur", "livraison", "terrasse", "salon"]

    /// Le nom du lieu parle de service en salle.
    static func fits(_ place: String) -> Bool {
        return ModuleCatalog.normalize(place).split(whereSeparator: { !$0.isLetter }).contains { placeWords.contains(String($0)) }
    }
}
