import Foundation

/// Un morceau des heures au-dessus du contrat, et ce que ta convention ajoute au taux normal.
struct ExtraHoursPart: Equatable {
    var minutes: Int
    let percent: Double
}

/// Ce qui peut empêcher ces heures d'être de simples heures complémentaires.
enum ExtraHoursLimit: Equatable {
    /// 35 h ou plus avec un contrat à temps partiel.
    case fullTime
    /// Plus que la part du contrat prévue par la convention.
    case share(minutes: Int)
}

/// Section 106.5 : les heures au-dessus du contrat, classées avec les règles de la convention choisie.
enum ExtraHoursRules {
    static let fullTimeSource: ContratSource = ContratSource(title: "Article L3123-9 (Légifrance)",
                                                             url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000033020058")

    /// `worked` : les heures de la semaine, prévu compris. `quota` : celles du contrat. Vide sans règle connue.
    static func parts(worked: Int, quota: Int, rule: PackOvertimeRule?) -> [ExtraHoursPart] {
        guard let rule = rule, quota > 0, worked > quota else { return [] }
        var out: [ExtraHoursPart] = []
        // Seules les heures au-dessus du contrat comptent, même quand le seuil est plus bas (contrat de 39 h).
        func add(from: Int, to: Int, percent: Double) {
            let minutes: Int = min(to, worked) - max(from, quota)
            guard minutes > 0 else { return }
            if out.last?.percent == percent { out[out.count - 1].minutes += minutes } else { out.append(ExtraHoursPart(minutes: minutes, percent: percent)) }
        }
        add(from: 0, to: rule.weeklyThresholdMinutes, percent: 0)
        var start: Int = rule.weeklyThresholdMinutes
        for band in rule.bands {
            let end: Int = band.overMinutes.map { start + $0 } ?? Int.max
            add(from: start, to: end, percent: band.percent)
            if end == Int.max { break }
            start = end
        }
        return out
    }

    /// « +10 % puis +25 % » : la phrase courte sous le cadran.
    static func summary(_ parts: [ExtraHoursPart]) -> String? {
        if parts.isEmpty || parts.allSatisfy({ $0.percent == 0 }) { return nil }
        return parts.map { rate($0.percent) }.joined(separator: " puis ")
    }

    static func rate(_ percent: Double) -> String {
        if percent == 0 { return "taux normal" }
        let text: String = percent == percent.rounded() ? String(Int(percent)) : String(format: "%.1f", percent).replacingOccurrences(of: ".", with: ",")
        return "+\(text)\u{00A0}%"
    }

    /// Le brut de ces heures, majoration comprise. `hourly` en euros.
    static func gross(_ parts: [ExtraHoursPart], hourly: Double) -> Double {
        return parts.reduce(0) { $0 + Double($1.minutes) / 60 * hourly * (1 + $1.percent / 100) }
    }

    /// `maxShare` : la part du contrat que la convention permet (un tiers dans le commerce alimentaire), nil si elle n'est pas connue.
    static func limit(worked: Int, contract: Int, maxShare: Double?) -> ExtraHoursLimit? {
        let legal: Int = 2100
        guard contract > 0, contract < legal, worked > contract else { return nil }
        if worked >= legal { return .fullTime }
        guard let share = maxShare else { return nil }
        let most: Int = Int((Double(contract) * share).rounded())
        return worked - contract > most ? .share(minutes: most) : nil
    }
}
