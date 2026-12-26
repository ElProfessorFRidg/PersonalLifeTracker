import Foundation

/// Photographie écrite par l'app et lue par les widgets. Valeurs simples seulement : l'extension n'ouvre jamais la base.
/// Les totaux n'incluent PAS la session en cours : le widget l'ajoute selon l'heure de l'affichage.
struct WidgetSnapshot: Codable, Equatable {
    static let currentVersion: Int = 1

    struct Running: Codable, Equatable {
        var id: UUID
        var activityRaw: String
        var placeName: String?
        var start: Date
        var plannedEnd: Date?

        var activity: ActivityType { return ActivityType(rawValue: activityRaw) ?? .unknown }
    }

    struct Day: Codable, Equatable {
        var date: Date
        var workMinutes: Int
        var studyMinutes: Int
    }

    struct Slot: Codable, Equatable {
        var start: Date
        var end: Date
        var activityRaw: String
        /// Une session finie l'a déjà couvert : parti plus tôt, il n'est plus en cours.
        var isDone: Bool? = nil

        var activity: ActivityType { return ActivityType(rawValue: activityRaw) ?? .unknown }
    }

    var version: Int = WidgetSnapshot.currentVersion
    var generatedAt: Date
    var moduleEnabled: Bool
    var running: Running?
    var weekStart: Date
    var weekEnd: Date
    /// Jours de la semaine en cours, sessions terminées seulement.
    var days: [Day]
    /// Créneaux à venir, du plus proche au plus lointain.
    var upcoming: [Slot]
    /// « Pour toi », calculé d'avance par l'app. Nil : écrit par une version d'avant.
    var picks: [WidgetPickMoment]? = nil

    /// L'objectif d'épargne en cours. Une part, jamais un montant : tout le monde voit l'écran d'accueil.
    struct Jar: Codable, Equatable {
        var name: String
        /// De 0 à 1.
        var share: Double
        var symbol: String

        /// Atteint seulement à 100 %, jamais arrondi vers le haut.
        var percent: Int { return min(100, max(0, Int(share * 100))) }
    }

    /// Nil : pas d'objectif, fonction coupée, ou écrit par une version d'avant.
    var jar: Jar? = nil
    /// Nil : pas d'examen, fonction coupée, ou écrit par une version d'avant.
    var exam: Exam? = nil
    /// Nil : fonction coupée, ou écrit par une version d'avant.
    var bigDays: [BigDay]? = nil
    /// Planning d'aujourd'hui aux deux semaines qui viennent, cours compris. Nil : écrit par une version d'avant.
    var plan: [Slot]? = nil
    /// Nil : fonction coupée, ou écrit par une version d'avant.
    var city: City? = nil
    /// Nil : fonction coupée, ou écrit par une version d'avant.
    var tasks: [TodoLine]? = nil
    /// Nil : jour de paie pas réglé, fonction coupée, ou écrit par une version d'avant.
    var payday: Payday? = nil

    // MARK: Calculs à l'heure de l'affichage

    /// Minutes de taf ou de cours du jour de `now`. Une session de nuit ne compte que sa part du jour.
    func todayMinutes(_ activity: ActivityType, now: Date, calendar: Calendar) -> Int {
        let done: Int = days
            .filter { calendar.isDate($0.date, inSameDayAs: now) }
            .reduce(0) { (sum: Int, d: Day) -> Int in sum + WidgetSnapshot.minutes(of: d, activity) }
        return done + runningMinutes(activity, since: calendar.startOfDay(for: now), now: now)
    }

    /// Minutes de la semaine de `now`. Si la semaine a changé depuis l'écriture, on repart de zéro.
    func weekMinutes(_ activity: ActivityType, now: Date) -> Int {
        if now >= weekEnd { return runningMinutes(activity, since: weekEnd, now: now) }
        let done: Int = days.reduce(0) { (sum: Int, d: Day) -> Int in sum + WidgetSnapshot.minutes(of: d, activity) }
        return done + runningMinutes(activity, since: weekStart, now: now)
    }

    func picks(at now: Date) -> [WidgetPick] { return WidgetPickMoment.current(picks ?? [], at: now) }

    /// Rien de pointé, mais un créneau prévu tourne : le widget dit sa fin, pas le créneau d'après.
    func currentSlot(at now: Date) -> Slot? {
        if running != nil { return nil }
        return (plan ?? []).first(where: { $0.start <= now && $0.end > now && $0.isDone != true })
    }

    func nextSlot(after now: Date) -> Slot? {
        return upcoming.first(where: { $0.start > now })
    }

    /// Même contenu sans tenir compte de l'heure d'écriture : évite de recharger les widgets pour rien.
    func hasSameContent(as other: WidgetSnapshot) -> Bool {
        var a: WidgetSnapshot = self
        var b: WidgetSnapshot = other
        a.generatedAt = Date(timeIntervalSince1970: 0)
        b.generatedAt = Date(timeIntervalSince1970: 0)
        return a == b
    }

    private static func minutes(of day: Day, _ activity: ActivityType) -> Int {
        switch activity {
        case .work: return day.workMinutes
        case .education: return day.studyMinutes
        case .shopping, .personal, .travel, .unknown: return 0
        }
    }

    private func runningMinutes(_ activity: ActivityType, since bound: Date, now: Date) -> Int {
        guard let r = running, r.activity == activity else { return 0 }
        return max(0, Int(now.timeIntervalSince(max(r.start, bound)))) / 60
    }
}

/// Ce que le widget sait au moment d'afficher.
enum WidgetContent: Equatable {
    /// Aucun passage depuis l'app, ou données illisibles : « Ouvre l'app ».
    case unavailable
    case moduleOff
    case ready(WidgetSnapshot)

    static func from(data: Data?) -> WidgetContent {
        guard let data = data,
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              snapshot.version == WidgetSnapshot.currentVersion else { return .unavailable }
        return snapshot.moduleEnabled ? .ready(snapshot) : .moduleOff
    }

    /// Plusieurs passages possibles, dont un ancien après une nouvelle signature : le plus récent gagne.
    static func newest(_ list: [Data]) -> WidgetContent {
        let readable: [Data] = list.filter { from(data: $0) != .unavailable }
        let latest: Data? = readable.max { (a: Data, b: Data) -> Bool in writtenAt(a) < writtenAt(b) }
        return from(data: latest)
    }

    private static func writtenAt(_ data: Data) -> Date {
        return (try? JSONDecoder().decode(WidgetSnapshot.self, from: data))?.generatedAt ?? Date.distantPast
    }
}

enum WidgetSnapshotFile {
    /// Ce que l'extension peut lire maintenant.
    static func content() -> WidgetContent {
        return WidgetContent.newest(WidgetChannel.read(.snapshot))
    }

    static func write(_ snapshot: WidgetSnapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        return WidgetChannel.write(data, .snapshot)
    }
}

/// Le widget note quand il a lu les données : l'app sait ainsi si le partage marche vraiment.
enum WidgetReceipt {
    static func save(_ date: Date) {
        guard let data = try? JSONEncoder().encode([date]) else { return }
        _ = WidgetChannel.write(data, .receipt)
    }

    static func last() -> Date? {
        return newest(WidgetChannel.read(.receipt))
    }

    static func newest(_ list: [Data]) -> Date? {
        return list.compactMap { (try? JSONDecoder().decode([Date].self, from: $0))?.first }.max()
    }
}

/// Instants où l'affichage doit changer. Les chronos sont natifs, seuls les totaux ont besoin de ces entrées.
enum WidgetTimelinePlan {
    static let runningStep: TimeInterval = 15 * 60
    static let runningEntries: Int = 24

    static func dates(snapshot: WidgetSnapshot, now: Date, calendar: Calendar) -> [Date] {
        let today: Date = calendar.startOfDay(for: now)
        let midnight: Date = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        var extra: [Date] = [midnight]
        extra += snapshot.upcoming.map { $0.start }
        extra += (snapshot.picks ?? []).map { $0.from }
        extra += (snapshot.plan ?? []).flatMap { [$0.start, $0.end] }
        if let r = snapshot.running {
            for i in 1...runningEntries { extra.append(now.addingTimeInterval(Double(i) * runningStep)) }
            if let end = r.plannedEnd { extra.append(end) }
        }
        let limit: Date = snapshot.running == nil ? midnight : now.addingTimeInterval(Double(runningEntries) * runningStep)
        let kept: Set<Date> = Set(extra.filter { $0 > now && $0 <= limit })
        return [now] + kept.sorted()
    }
}
