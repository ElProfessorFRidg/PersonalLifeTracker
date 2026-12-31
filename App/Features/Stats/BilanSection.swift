import SwiftUI

/// Ce qui ressort d'un mois ou d'une année, à garder ou à envoyer. Rien avant trois sessions confirmées.
struct BilanSection: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    let interval: DateInterval
    let previous: DateInterval
    let title: String
    /// Une période en cours ne se compare pas à une période entière.
    let isFinished: Bool
    /// Sessions confirmées seulement.
    let facts: AppFacts

    private struct Line: Identifiable {
        let title: String
        let value: String
        var day: Date? = nil
        var isPrivate: Bool = false
        var id: String { return title }
    }

    var body: some View {
        let r: BLRecap = BilansStats.recap(facts: facts, in: interval, now: Date(), calendar: Calendar.current)
        if r.sessionCount >= 3 {
            let list: [Line] = lines(r)
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Bilan")
                if !list.isEmpty {
                    PLTListGroup {
                        ForEach(list) { (line: Line) in
                            if let day = line.day {
                                PlanningJourLien(day: day, title: line.title, subtitle: line.value, showsSeparator: line.id != list.last?.id)
                            } else {
                                PLTRow(title: line.title, subtitle: line.value, showsSeparator: line.id != list.last?.id)
                            }
                        }
                    }
                }
                Menu {
                    ShareLink("Tout", item: text(r, list))
                    ShareLink("Sans les montants ni les lieux", item: text(r, list.filter { !$0.isPrivate }))
                } label: {
                    Label("Partager le bilan", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pltSecondary)
            }
            .id("recaps")
        }
    }

    private func lines(_ r: BLRecap) -> [Line] {
        let calendar: Calendar = Calendar.current
        let before: BLRecap = BilansStats.recap(facts: facts, in: previous, now: Date(), calendar: calendar)
        var list: [Line] = []
        if before.sessionCount >= 3 && isFinished {
            let diff: Int = r.workMinutes - before.workMinutes
            list.append(Line(title: "Par rapport à la période d'avant", value: "\(diff >= 0 ? "+" : "-")\(Formatting.duration(minutes: abs(diff))) de taf"))
        }
        if let day = r.longestDay {
            list.append(Line(title: "Journée la plus longue", value: "\(Formatting.dayTitle(day, calendar: calendar)), \(Formatting.duration(minutes: r.longestDayMinutes))", day: day))
        }
        if let early = r.earliestArrival { list.append(Line(title: "Arrivée la plus tôt", value: Formatting.clock(minutesFromMidnight: early))) }
        if r.streak > 1 { list.append(Line(title: "Plus longue série", value: "\(r.streak) jours d'affilée")) }
        if let place = r.topPlace { list.append(Line(title: "Lieu principal", value: place, isPrivate: true)) }
        if modules.isActive("pay"), let gross = facts.grossEstimate(in: interval, now: Date(), calendar: calendar) {
            list.append(Line(title: "Brut estimé, sans les primes", value: "≈\u{00A0}" + settings.privateMoney(gross), isPrivate: true))
        }
        if modules.isActive("tips") {
            let tips: Int = Tips.total(TipsData.load().tips, in: interval)
            if tips > 0 { list.append(Line(title: "Pourboires", value: settings.privateMoney(PayMath.units(fromCents: tips)), isPrivate: true)) }
        }
        return list
    }

    private func text(_ r: BLRecap, _ lines: [Line]) -> String {
        var body: [String] = ["Mon bilan, \(title)", "Taf : \(Formatting.duration(minutes: r.workMinutes))"]
        if r.studyMinutes > 0 { body.append("Cours : \(Formatting.duration(minutes: r.studyMinutes))") }
        body.append("Jours travaillés : \(r.workedDays)")
        return (body + lines.map { "\($0.title) : \($0.value)" }).joined(separator: "\n")
    }
}
