import Foundation

/// L'écart d'une semaine avec les heures du contrat : un seul calcul et les mêmes mots sur tous les écrans. Pur.
enum HoursGap: Equatable {
    case more(Int)
    case less(Int)
    case even
    /// Semaine en cours et plus rien au planning : pas encore des heures en moins.
    case left(Int)

    /// Tout le taf de la semaine, fait, à confirmer et prévu, face au contrat. Nil quand il n'y a rien à comparer : pas de contrat,
    /// congé, semaine finie vide ou qui attend encore une réponse.
    static func of(done: Int, waiting: Int = 0, planned: Int = 0, contract: Int?, isFinished: Bool, isLackExcused: Bool = false) -> HoursGap? {
        guard let contract = contract, contract > 0 else { return nil }
        if isFinished && (waiting > 0 || done == 0) { return nil }
        let delta: Int = done + waiting + (isFinished ? 0 : planned) - contract
        if delta > 0 { return .more(delta) }
        if delta == 0 { return .even }
        if isLackExcused { return nil }
        return isFinished || planned > 0 ? .less(-delta) : .left(-delta)
    }

    /// « 2 h en plus », « 4 h en moins », « Pile ton contrat », « Reste 4 h ».
    var text: String {
        switch self {
        case .more(let minutes): return "\(HoursGap.hours(minutes)) en plus"
        case .less(let minutes): return "\(HoursGap.hours(minutes)) en moins"
        case .even: return "Pile ton contrat"
        case .left(let minutes): return "Reste \(HoursGap.hours(minutes))"
        }
    }

    var isMore: Bool {
        if case .more = self { return true }
        return false
    }

    /// Minutes en plus, négatives en moins.
    var minutes: Int {
        switch self {
        case .more(let minutes): return minutes
        case .less(let minutes), .left(let minutes): return -minutes
        case .even: return 0
        }
    }

    /// Sur un créneau : « +15 min », « −15 min ». Rien sous 5 minutes.
    static func short(_ minutes: Int?) -> String? {
        guard let minutes = minutes, abs(minutes) >= 5 else { return nil }
        return "\(minutes > 0 ? "+" : "\u{2212}")\(hours(abs(minutes)))"
    }

    /// Le même écart, lu par VoiceOver.
    static func spoken(_ minutes: Int?) -> String? {
        guard let minutes = minutes, abs(minutes) >= 5 else { return nil }
        return "\(hours(abs(minutes))) en \(minutes > 0 ? "plus" : "moins")"
    }

    /// Les espaces ne se coupent pas en fin de ligne.
    private static func hours(_ minutes: Int) -> String {
        return ContractHoursText.hours(minutes).replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

/// Les heures en plus et en moins de plusieurs semaines finies, puis ce qu'il en reste.
struct HoursTally: Equatable {
    /// Les mêmes semaines que l'historique de Mon contrat.
    static let weeksShown: Int = 8

    let weeks: Int
    let more: Int
    let less: Int

    var net: HoursGap {
        if more == less { return .even }
        return more > less ? .more(more - less) : .less(less - more)
    }

    /// Une semaine de congé, vide ou à confirmer n'a pas d'écart : elle ne compte pas. Nil sous deux semaines.
    static func of(_ gaps: [HoursGap?]) -> HoursTally? {
        let known: [Int] = gaps.compactMap { $0?.minutes }
        if known.count < 2 { return nil }
        return HoursTally(weeks: known.count, more: known.filter { $0 > 0 }.reduce(0, +), less: -known.filter { $0 < 0 }.reduce(0, +))
    }
}
