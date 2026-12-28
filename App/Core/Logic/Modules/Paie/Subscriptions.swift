import Foundation

/// Tous les combien ça part.
enum SubscriptionRhythm: String, Codable, CaseIterable {
    case week, month, quarter, year

    var title: String {
        switch self {
        case .week: return "Semaine"
        case .month: return "Mois"
        case .quarter: return "Trimestre"
        case .year: return "Année"
        }
    }

    /// « par mois ».
    var each: String {
        switch self {
        case .week: return "par semaine"
        case .month: return "par mois"
        case .quarter: return "par trimestre"
        case .year: return "par an"
        }
    }

    /// Combien de fois par an.
    var perYear: Int {
        switch self {
        case .week: return 52
        case .month: return 12
        case .quarter: return 4
        case .year: return 1
        }
    }
}

struct Subscription: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var cents: Int
    var rhythm: SubscriptionRhythm = .month
    /// Un jour où ça part, passé ou futur. Pour un essai : le premier jour payant.
    var anchor: Date? = nil
    var isTrial: Bool = false
    var made: Date
    var stoppedAt: Date? = nil
}

struct SubscriptionsData: Codable, Equatable {
    var items: [Subscription] = []

    private static let file: JSONFileStore<SubscriptionsData> = JSONFileStore<SubscriptionsData>(fileName: "module_subscriptions.json")

    static func load() -> SubscriptionsData { return file.load(defaultValue: SubscriptionsData()) }
    func save() { SubscriptionsData.file.save(self) }
}

/// Ce qu'une phrase veut faire.
enum SubscriptionWish: Equatable {
    case add(Subscription)
    /// Le même nom avec un autre prix ou une autre date.
    case change(Subscription)
    case stop(name: String)
}

/// « Spotify 5,99 par mois », « essai Disney jusqu'au 3 janvier », « j'ai résilié la salle ». Pur.
enum Subscriptions {
    static let moduleID: String = "subscriptions"
    static let suggestions: [String] = ["Spotify", "Netflix", "Forfait", "Salle de sport", "Disney+", "Amazon Prime", "iCloud", "YouTube", "ChatGPT", "Xbox"]

    /// Lu le 26 décembre 2026.
    static let leavingSource: ContratSource = ContratSource(title: "Résilier en ligne, Service-Public", url: "https://www.service-public.fr/particuliers/actualites/A16599")

    // MARK: Ce qui part

    /// Ramené au mois, arrondi au centime.
    static func monthly(_ item: Subscription) -> Int { return Int((Double(item.cents * item.rhythm.perYear) / 12).rounded()) }

    static func open(_ data: SubscriptionsData) -> [Subscription] { return data.items.filter { $0.stoppedAt == nil }.sorted { monthly($0) == monthly($1) ? $0.name < $1.name : monthly($0) > monthly($1) } }
    static func stopped(_ data: SubscriptionsData) -> [Subscription] { return data.items.filter { $0.stoppedAt != nil }.sorted { ($0.stoppedAt ?? $0.made) > ($1.stoppedAt ?? $1.made) } }

    /// Un essai ne coûte rien tant qu'il court.
    static func isFree(_ item: Subscription, now: Date, calendar: Calendar) -> Bool {
        guard item.isTrial, let first = item.anchor else { return item.isTrial }
        return calendar.startOfDay(for: first) > calendar.startOfDay(for: now)
    }

    static func total(_ data: SubscriptionsData, now: Date, calendar: Calendar) -> Int {
        return open(data).filter { !isFree($0, now: now, calendar: calendar) }.reduce(0) { $0 + monthly($1) }
    }

    /// Ce que tu gardes chaque mois depuis que t'as arrêté, sur un an.
    static func kept(_ data: SubscriptionsData, now: Date) -> Int {
        return stopped(data).filter { now.timeIntervalSince($0.stoppedAt ?? $0.made) < 366 * 86_400 }.reduce(0) { $0 + monthly($1) }
    }

    /// Le prochain jour où ça part, aujourd'hui compris. Compté depuis le premier : le 31 reste le 31.
    static func next(_ item: Subscription, now: Date, calendar: Calendar) -> Date? {
        guard let anchor = item.anchor else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let first: Date = calendar.startOfDay(for: anchor)
        if first >= today { return first }
        let days: Int = calendar.dateComponents([.day], from: first, to: today).day ?? 0
        // Un peu avant la bonne case, puis on avance.
        var step: Int = max(0, days * item.rhythm.perYear / 366 - 1)
        while step < 6_000 {
            guard let date = moved(first, by: step, item.rhythm, calendar: calendar) else { return nil }
            if date >= today { return date }
            step += 1
        }
        return nil
    }

    /// Ce qui part vraiment entre deux dates. Sans jour connu : la part d'un mois.
    static func charged(_ data: SubscriptionsData, in interval: DateInterval, calendar: Calendar) -> Int {
        return open(data).reduce(0) { (sum: Int, item: Subscription) -> Int in
            guard item.anchor != nil else { return sum + (item.isTrial ? 0 : monthly(item)) }
            var count: Int = 0
            var day: Date = interval.start
            while let date = next(item, now: day, calendar: calendar), date < interval.end, let after = calendar.date(byAdding: .day, value: 1, to: date) {
                count += 1
                day = after
            }
            return sum + count * item.cents
        }
    }

    private static func moved(_ date: Date, by count: Int, _ rhythm: SubscriptionRhythm, calendar: Calendar) -> Date? {
        switch rhythm {
        case .week: return calendar.date(byAdding: .day, value: 7 * count, to: date)
        case .month: return calendar.date(byAdding: .month, value: count, to: date)
        case .quarter: return calendar.date(byAdding: .month, value: 3 * count, to: date)
        case .year: return calendar.date(byAdding: .year, value: count, to: date)
        }
    }

    static func daysLeft(_ item: Subscription, now: Date, calendar: Calendar) -> Int? {
        return next(item, now: now, calendar: calendar).flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: $0).day }
    }

    /// « Essai jusqu'au 3 janvier », « part demain », « part le 12 ».
    static func when(_ item: Subscription, now: Date, calendar: Calendar) -> String? {
        guard let date = next(item, now: now, calendar: calendar), let left = daysLeft(item, now: now, calendar: calendar) else { return item.isTrial ? "Essai gratuit" : nil }
        if isFree(item, now: now, calendar: calendar) { return left == 1 ? "Payant demain" : "Payant dans \(left) jours" }
        if left == 0 { return "Part aujourd'hui" }
        if left == 1 { return "Part demain" }
        if item.rhythm == .year || left > 27 { return "Part le \(DonneesText.ordinal(Formatting.formatter("d MMMM", calendar: calendar).string(from: date)))" }
        let day: Int = calendar.component(.day, from: date)
        return left < 8 ? "Part dans \(left) jours" : "Part le \(day == 1 ? "1er" : "\(day)")"
    }

    // MARK: Changer

    static func applied(_ wish: SubscriptionWish, to data: SubscriptionsData, now: Date) -> SubscriptionsData {
        var next: SubscriptionsData = data
        switch wish {
        case .add(let item):
            next.items.append(item)
        case .change(let item):
            if let index = next.items.firstIndex(where: { $0.id == item.id }) { next.items[index] = item }
        case .stop(let name):
            for index in next.items.indices where next.items[index].stoppedAt == nil && same(next.items[index].name, name) { next.items[index].stoppedAt = now }
        }
        return next
    }

    private static func same(_ one: String, _ other: String) -> Bool { return DonneesText.words(one) == DonneesText.words(other) }

    // MARK: Lire

    private static let starters: Set<String> = ["note", "ajoute", "que", "je", "j", "ai", "paie", "paye", "pris", "prends", "suis", "abonne", "abonnee", "un", "une", "mon", "ma", "mes", "le", "la", "l", "les", "nouvel", "nouveau", "abonnement", "abo", "a", "au", "aux", "chez", "pour", "de", "d", "du"]
    private static let tail: Set<String> = ["a", "au", "pour", "de", "d", "coute", "est", "fait", "me", "m", "renouvele", "le", "la", "et", "en", "chaque", "tous", "toutes", "les", "du", "mon", "abonnement", "abo", "gratuit", "gratuite", "puis", "apres", "jusqu", "€", "euro", "euros", "eur", "mensuel", "annuel", "se", "part", "prelevement", "preleve", "je", "suis", "c"]
    private static let stops: [String] = ["j ai resilie", "je resilie", "j ai annule mon abonnement", "j ai arrete mon abonnement", "je me suis desabonne de", "je me suis desabonnee de", "je suis desabonne de", "je me desabonne de", "resilie"]
    /// Ces mots parlent d'autre chose qu'un abonnement.
    private static let others: Set<String> = ["gagne", "gagner", "touche", "salaire", "taf", "travail", "bosse", "heure", "heures", "cote", "dois", "doit", "doivent", "loyer", "epargne", "mets", "economise", "essence", "smic", "rappelle", "rappel", "poche", "bourse", "aide", "apl"]

    /// `isHome` : dans l'écran, « Spotify 5,99 » suffit. Ailleurs, la phrase doit parler d'un abonnement.
    static func read(_ line: String, in data: SubscriptionsData, isHome: Bool = false, now: Date, calendar: Calendar) -> SubscriptionWish? {
        if line.contains("?") || line.contains("=") || line.count > 120 { return nil }
        let words: [String] = DonneesText.words(line)
        let folded: String = " " + words.joined(separator: " ") + " "
        if words.contains("combien") { return nil }
        if let stop = stops.first(where: { folded.hasPrefix(" \($0) ") }) {
            let rest: String = String(folded.dropFirst(stop.count + 2))
            let asked: [String] = trimmed(rest.split(separator: " ").map { String($0) }, starters)
            guard let found = open(data).first(where: { same($0.name, asked.joined(separator: " ")) }) ?? open(data).first(where: { !asked.isEmpty && Set(asked).isSubset(of: Set(DonneesText.words($0.name))) }) else { return nil }
            return .stop(name: found.name)
        }
        let rhythm: SubscriptionRhythm? = self.rhythm(folded, line: line)
        // « Mon loyer 420 par mois » part tous les mois lui aussi. « J'ai payé mon loyer » est une dépense.
        if !Set(words).subtracting(rhythm != nil && !words.contains("reste") ? ["loyer"] : []).isDisjoint(with: others) { return nil }
        // La période d'essai du contrat n'est pas un abonnement.
        let isTrial: Bool = words.contains("essai") && !words.contains("periode")
        let saysIt: Bool = words.contains { ["abonnement", "abo", "abonne", "abonnee"].contains($0) }
        guard isHome || saysIt || rhythm != nil && price(line) != nil || isTrial && (words.contains("gratuit") || folded.contains(" jusqu ")) else { return nil }
        let cents: Int? = price(line)
        if cents == nil && !isTrial { return nil }
        let day: Date? = date(words, folded: folded, isTrial: isTrial, now: now, calendar: calendar)
        guard let name = name(line, isTrial: isTrial) else { return nil }
        if let known = open(data).first(where: { same($0.name, name) }) {
            var item: Subscription = known
            if let cents = cents { item.cents = cents }
            if let rhythm = rhythm { item.rhythm = rhythm }
            if let day = day { item.anchor = day }
            if isTrial { item.isTrial = true }
            return item == known ? nil : .change(item)
        }
        return .add(Subscription(name: name, cents: cents ?? 0, rhythm: rhythm ?? .month, anchor: day, isTrial: isTrial, made: now))
    }

    private static func rhythm(_ folded: String, line: String) -> SubscriptionRhythm? {
        let raw: String = DonneesText.fold(line).replacingOccurrences(of: " ", with: "")
        func says(_ parts: [String]) -> Bool { return parts.contains { folded.contains(" \($0) ") } }
        if says(["par mois", "chaque mois", "tous les mois", "mensuel", "mensuelle", "du mois"]) || raw.contains("/mois") { return .month }
        if says(["par an", "chaque annee", "tous les ans", "par annee", "annuel", "annuelle", "l annee"]) || raw.hasSuffix("/an") || raw.contains("/an ") { return .year }
        if says(["par trimestre", "tous les trimestres", "tous les 3 mois", "tous les trois mois"]) || raw.contains("/trimestre") { return .quarter }
        if says(["par semaine", "chaque semaine", "toutes les semaines"]) || raw.contains("/semaine") { return .week }
        return nil
    }

    /// Le nombre avec « € » ou une virgule d'abord, sinon le dernier qui n'est pas une date. « 12,99 », « 10€ », « 8€50 ».
    private static func price(_ line: String) -> Int? {
        let parts: [String] = line.lowercased().split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" || $0 == "/" }).map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".!;:()\"")) }
        var plain: Int? = nil
        for (index, part) in parts.enumerated() {
            guard part.first?.isNumber == true else { continue }
            let follower: String = index + 1 < parts.count ? DonneesText.fold(parts[index + 1]) : ""
            let isMoney: Bool = part.contains("€") || part.contains(",") || part.contains(".") || part.hasSuffix("eur") || part.hasSuffix("euros") || ["€", "euro", "euros", "eur", "balles"].contains(follower)
            let number: String = part.replacingOccurrences(of: "(?:e|eur|euros?|€)$", with: "", options: .regularExpression)
            guard let cents = ArgentParse.cents(number), cents > 0, cents <= 500_000 else { continue }
            if isMoney { return cents }
            let before: String = index > 0 ? DonneesText.fold(parts[index - 1]) : ""
            let isDay: Bool = before == "le" || before == "au" && !["par", ""].contains(follower) || DonneesText.months.contains { DonneesText.fold($0) == follower } || ["jours", "jour", "mois", "semaines", "go"].contains(follower) || part.hasSuffix("er")
            if !isDay { plain = cents }
        }
        return plain
    }

    /// « le 12 », « jusqu'au 3 janvier », « 7 jours » d'essai.
    private static func date(_ words: [String], folded: String, isTrial: Bool, now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        if isTrial {
            for (index, word) in words.enumerated().dropLast() {
                let count: Int? = Int(word) ?? (word == "un" || word == "une" ? 1 : nil)
                guard let count = count, (1...365).contains(count) else { continue }
                switch words[index + 1] {
                case "jour", "jours": return calendar.date(byAdding: .day, value: count, to: today)
                case "semaine", "semaines": return calendar.date(byAdding: .day, value: 7 * count, to: today)
                case "mois": return calendar.date(byAdding: .month, value: count, to: today)
                default: continue
                }
            }
        }
        if words.contains("demain") { return calendar.date(byAdding: .day, value: 1, to: today) }
        let own: [String] = words.map { $0 == "au" ? "le" : $0 }
        guard let found = AskContext.namedDay(own, now: now, calendar: calendar, future: true) else { return nil }
        // « Jusqu'au 3 » : le 3 est encore gratuit.
        return isTrial && folded.contains(" jusqu ") ? calendar.date(byAdding: .day, value: 1, to: found) : found
    }

    private static func trimmed(_ words: [String], _ out: Set<String>) -> [String] {
        return Array(words.drop { out.contains($0) })
    }

    /// Le nom tel que tu l'écris : ce qui reste avant le prix et la date.
    private static func name(_ line: String, isTrial: Bool) -> String? {
        let raws: [String] = line.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "'", with: "' ").split(separator: " ").map { String($0) }
        var kept: [String] = []
        for raw in raws {
            let clean: String = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,!;:()\"'"))
            let word: String = DonneesText.fold(clean)
            if word.isEmpty { continue }
            if kept.isEmpty && (starters.contains(word) || isTrial && ["essai", "gratuit", "gratuite", "jours", "jour", "mois", "semaine", "semaines"].contains(word)) { continue }
            // « 7 jours », « 10 € » d'abord : le nom vient après.
            if clean.first?.isNumber == true || clean == "€" || clean.hasPrefix("€") {
                if kept.isEmpty { continue }
                break
            }
            if kept.isEmpty && ["par", "euros", "euro", "chaque", "an", "mois", "semaine", "trimestre"].contains(word) { continue }
            if !kept.isEmpty && (word == "par" || word == "jusqu" || word == "essai" || word == "chaque" || word == "tous" || word == "le" && kept.count > 0) { break }
            kept.append(clean)
        }
        while let last = kept.last, tail.contains(DonneesText.fold(last)) { kept.removeLast() }
        guard (1...4).contains(kept.count) else { return nil }
        let text: String = kept.joined(separator: " ").replacingOccurrences(of: "' ", with: "'")
        guard text.count >= 2, text.contains(where: { $0.isLetter }) else { return nil }
        return suggestions.first { DonneesText.fold($0) == DonneesText.fold(text) } ?? DonneesText.capitalized(text)
    }

    // MARK: Dire

    static func title(_ wish: SubscriptionWish, money: (Int) -> String) -> String {
        switch wish {
        case .add(let item), .change(let item): return item.cents > 0 ? "\(item.name), \(money(item.cents)) \(item.rhythm.each)" : "\(item.name), essai gratuit"
        case .stop(let name): return "\(name), résilié"
        }
    }

    static func detail(_ wish: SubscriptionWish, in data: SubscriptionsData, now: Date, calendar: Calendar, money: (Int) -> String) -> String {
        switch wish {
        case .add(let item): return when(item, now: now, calendar: calendar) ?? "Ajouter à tes abonnements"
        case .change(let item): return when(item, now: now, calendar: calendar) ?? "Mettre à jour"
        case .stop(let name):
            guard let item = open(data).first(where: { same($0.name, name) }), item.cents > 0 else { return "L'enlever de tes abonnements" }
            return "\(money(item.cents * item.rhythm.perYear)) gardés par an"
        }
    }

    /// Un loyer ne se résilie pas par un petit message.
    static func isRent(_ item: Subscription) -> Bool { return DonneesText.words(item.name).contains("loyer") }

    /// Le message pour arrêter, déjà écrit.
    static func message(_ item: Subscription) -> String {
        return "Bonjour, je souhaite résilier mon abonnement \(item.name) dès que possible. Pouvez-vous me confirmer la résiliation et sa date par écrit ? Merci."
    }

    // MARK: Prévenir

    private static let lead: Int = 2

    /// Deux jours avant qu'un essai devienne payant ou qu'une année reparte. Le mensuel reste silencieux.
    static func reminders(_ data: SubscriptionsData, now: Date, calendar: Calendar) -> [ModuleReminder] {
        return open(data).compactMap { (item: Subscription) -> ModuleReminder? in
            let isFree: Bool = self.isFree(item, now: now, calendar: calendar)
            guard isFree || item.rhythm == .year, let date = next(item, now: now, calendar: calendar) else { return nil }
            for ahead in [lead, 1] {
                guard let day = calendar.date(byAdding: .day, value: -ahead, to: date), let ring = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day), ring > now else { continue }
                let when: String = ahead == 1 ? "demain" : "après-demain"
                return ModuleReminder(key: item.id, date: ring, title: isFree ? "\(item.name) devient payant \(when)" : "\(item.name) repart pour un an \(when)", body: "Tu le gardes ?")
            }
            return nil
        }
    }

    /// Sans montant : l'Accueil peut se lire par-dessus l'épaule.
    static func nudge(_ data: SubscriptionsData, now: Date, calendar: Calendar) -> ModuleNudge? {
        let near: [(item: Subscription, left: Int)] = open(data).compactMap { (item: Subscription) in
            guard let left = daysLeft(item, now: now, calendar: calendar) else { return nil }
            let isFree: Bool = self.isFree(item, now: now, calendar: calendar)
            return isFree && left <= 3 || item.rhythm == .year && left <= 10 ? (item, left) : nil
        }
        guard let one = near.min(by: { $0.left < $1.left }), let date = next(one.item, now: now, calendar: calendar) else { return nil }
        let isFree: Bool = self.isFree(one.item, now: now, calendar: calendar)
        let when: String = one.left == 0 ? "aujourd'hui" : (one.left == 1 ? "demain" : "dans \(one.left) jours")
        return ModuleNudge(id: "subscriptions-\(one.item.id)-\(Int(date.timeIntervalSince1970))", moduleID: moduleID, priority: 62, symbol: "repeat.circle.fill",
                           title: isFree ? "\(one.item.name) devient payant \(when)" : "\(one.item.name) repart pour un an \(when)", message: "Tu le gardes ?")
    }

    /// « Je paie combien d'abonnements ? », « combien me coûte Netflix ? », « quand finit mon essai Disney ? »
    static func answer(_ words: [String], data: SubscriptionsData, now: Date, calendar: Calendar, money: (Int) -> String) -> String? {
        let all: Set<String> = Set(words)
        let list: [Subscription] = open(data)
        let named: Subscription? = list.first { (item: Subscription) -> Bool in
            let own: [String] = DonneesText.words(item.name)
            return !own.isEmpty && Set(own).isSubset(of: all)
        }
        // « Je peux résilier ma salle ? » : la règle, même sans rien avoir noté.
        if !all.isDisjoint(with: ["resilier", "desabonner"]), !all.contains("bail"), !all.contains("contrat") {
            return "Pris en ligne, ça s'arrête en ligne : cherche « résilier votre contrat » sur leur site. Regarde s'il y a un engagement. À vérifier"
        }
        // « Prochain prélèvement ? » : le plus proche.
        if !all.isDisjoint(with: ["prelevement", "prelevements"]), !all.isDisjoint(with: ["prochain", "prochains", "quand", "quel"]), all.isDisjoint(with: ["source", "impot"]) {
            let coming: [(item: Subscription, date: Date)] = list.compactMap { (item: Subscription) -> (item: Subscription, date: Date)? in Subscriptions.next(item, now: now, calendar: calendar).map { (item: item, date: $0) } }
            guard let first = coming.min(by: { $0.date < $1.date })?.item else { return "Aucun noté. Dis-moi « Spotify 5,99 par mois »." }
            return "\(first.name)\(first.cents > 0 ? ", \(money(first.cents))" : ""). \(when(first, now: now, calendar: calendar) ?? "")."
        }
        let isAbout: Bool = !all.isDisjoint(with: ["abonnement", "abonnements", "abo", "abos"])
        guard isAbout || named != nil && !all.isDisjoint(with: ["combien", "quand", "coute", "essai", "paie", "paye"]) else { return nil }
        if all.contains("transport") || all.contains("navigo") || all.contains("train") { return nil }
        if let item = named {
            let price: String = item.cents > 0 ? "\(money(item.cents)) \(item.rhythm.each)" : "Essai gratuit"
            return "\(price). " + (when(item, now: now, calendar: calendar).map { "\($0)." } ?? "")
        }
        if list.isEmpty { return "Aucun noté. Dis-moi « Spotify 5,99 par mois »." }
        let sum: Int = total(data, now: now, calendar: calendar)
        let names: String = list.prefix(4).map { $0.name }.joined(separator: ", ")
        return "\(money(sum)) par mois, \(money(sum * 12)) par an.\n\(names)\(list.count > 4 ? "…" : "")"
    }
}
