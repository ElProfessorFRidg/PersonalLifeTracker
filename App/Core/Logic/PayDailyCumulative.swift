import Foundation

/// Net estimé cumulé depuis le 1er du mois, en centimes, un point par jour.
struct PayCumulativeCurve: Equatable {
    /// Du 1er à aujourd'hui (ou à la fin du mois s'il est passé). Vide s'il y a moins de 2 jours payés : pas de courbe.
    var netCents: [Int] = []
    /// La suite jusqu'à la fin du mois, seulement avec des créneaux prévus.
    var projectedCents: [Int] = []

    var isEmpty: Bool { return netCents.isEmpty }
}

/// Courbe du mois, tirée d'un `PayDetailResult` déjà calculé : aucun calcul de paie n'est relancé jour par jour.
/// Chaque jour pèse son brut (heures x taux, plus ses majorations). Les primes ne sont connues qu'au mois : elles sont
/// réparties comme le brut. Le dernier point est donc toujours le net affiché.
enum PayDailyCumulative {

    /// Brut de chaque jour (heures et majorations, sans les primes). Index 0 = le 1er du mois.
    static func grossByDay(_ detail: PayDetailResult, monthStart: Date, dayCount: Int, calendar: Calendar) -> [Decimal] {
        var result: [Decimal] = [Decimal](repeating: 0, count: max(0, dayCount))
        for line in detail.month.days {
            guard let rate = line.hourlyGross, let index = dayIndex(line.day, monthStart: monthStart, calendar: calendar),
                  result.indices.contains(index) else { continue }
            result[index] += Decimal(line.retainedSeconds) * rate / 3600
        }
        for piece in detail.rules.pieces {
            guard let rate = piece.hourlyGross, let index = dayIndex(piece.day, monthStart: monthStart, calendar: calendar),
                  result.indices.contains(index) else { continue }
            result[index] += Decimal(piece.seconds) * rate * piece.percent / 360_000
        }
        return result
    }

    /// `projection` : le même mois calculé une seconde fois avec les créneaux prévus, nil s'il n'y en a pas.
    /// `periodEnd` : la vraie fin de la paie. Du 31 janvier au 28 février, un mois après le début tombe un jour trop tôt.
    static func curve(detail: PayDetailResult, projection: PayDetailResult? = nil, monthStart: Date, periodEnd: Date? = nil, today: Date,
                      calendar: Calendar) -> PayCumulativeCurve {
        guard let nextMonth = periodEnd ?? calendar.date(byAdding: .month, value: 1, to: monthStart),
              let dayCount = calendar.dateComponents([.day], from: monthStart, to: nextMonth).day, dayCount > 0,
              let todayIndex = dayIndex(today, monthStart: monthStart, calendar: calendar) else { return PayCumulativeCurve() }
        let gross: [Decimal] = grossByDay(detail, monthStart: monthStart, dayCount: dayCount, calendar: calendar)
        guard gross.filter({ $0 > 0 }).count >= 2, let lastPaid = gross.lastIndex(where: { $0 > 0 }) else { return PayCumulativeCurve() }
        let last: Int = min(max(todayIndex, lastPaid), dayCount - 1)
        let done: [Decimal] = running(Array(gross[0...last]))
        var curve: PayCumulativeCurve = PayCumulativeCurve()
        curve.netCents = scaled(done, from: 0, to: detail.netCents)
        guard let next = projection, last + 1 < dayCount, next.netCents > detail.netCents else { return curve }
        let all: [Decimal] = grossByDay(next, monthStart: monthStart, dayCount: dayCount, calendar: calendar)
        var rest: [Decimal] = Array(all[(last + 1)...])
        // Un créneau encore à faire aujourd'hui compte dans la suite, pas dans le déjà gagné.
        rest[0] += max(0, all[last] - gross[last])
        curve.projectedCents = scaled(running(rest), from: detail.netCents, to: next.netCents)
        return curve
    }

    private static func dayIndex(_ date: Date, monthStart: Date, calendar: Calendar) -> Int? {
        let index: Int? = calendar.dateComponents([.day], from: monthStart, to: calendar.startOfDay(for: date)).day
        guard let value = index, value >= 0 else { return nil }
        return value
    }

    private static func running(_ values: [Decimal]) -> [Decimal] {
        var sum: Decimal = 0
        return values.map { (value: Decimal) -> Decimal in
            sum += value
            return sum
        }
    }

    /// Ramène un cumul entre deux montants : le dernier point vaut exactement `end`. Vide si le cumul est nul.
    private static func scaled(_ values: [Decimal], from start: Int, to end: Int) -> [Int] {
        guard let total = values.last, total > 0 else { return [] }
        let span: Decimal = Decimal(end - start)
        return values.map { (value: Decimal) -> Int in
            return start + PayMath.roundedCents(value * span / total / 100)
        }
    }
}
