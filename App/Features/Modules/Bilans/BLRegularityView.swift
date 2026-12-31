import SwiftUI

struct BLRegularityView<Top: View>: View {
    @State private var weeks: Int = 4
    @State private var picked: ActivityType? = nil
    private let top: Top

    /// `top` : le choix de la page, au-dessus du chiffre.
    init(@ViewBuilder top: () -> Top) { self.top = top() }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        // Que des cours de notés : c'est eux qu'on regarde.
        let hasWork: Bool = facts.sessions.contains { $0.activity == .work }
        let hasClass: Bool = facts.sessions.contains { $0.activity == .education }
        let activity: ActivityType = picked ?? (!hasWork && hasClass ? .education : .work)
        let r: BLRegularity = BilansStats.regularity(facts: facts, activity: activity, weeks: weeks, now: Date(), calendar: Calendar.current)
        let isReady: Bool = r.sample >= BilansStats.minimumSample
        FonctionPage(title: "Régularité", hero: {
            top
            ReponseHero(label: isReady ? "Arrivée, par rapport au prévu" : "Sessions confirmées",
                        value: isReady ? arrivalText(r) : "\(r.sample) sur \(BilansStats.minimumSample)",
                        note: isReady ? "D'habitude, sur \(DonneesText.plural(r.plannedSample, "créneau", "créneaux"))" : nil)
            if !isReady { PLTSegmentBar(done: r.sample, total: BilansStats.minimumSample) }
            if hasWork && hasClass { activityPicker(activity) }
        }, content: {
            if isReady {
                trend
                if r.medianArrivalDelta != nil { PLTCard { BLArrivalDots(deltas: r.arrivalDeltas, tone: activity.tone) } }
                chart(r, tone: activity.tone)
                weekdays(r)
            } else {
                BLAddSessionButton(activity: activity)
            }
        })
    }

    private func activityPicker(_ activity: ActivityType) -> some View {
        Picker("Activité", selection: Binding(get: { activity }, set: { picked = $0 })) {
            Text("Taf").tag(ActivityType.work)
            Text("Cours").tag(ActivityType.education)
        }
        .pickerStyle(.segmented)
        .padding(.top, Theme.Spacing.s)
    }

    private var trend: some View {
        Picker("Tendance", selection: $weeks) {
            Text("4 semaines").tag(4)
            Text("12 semaines").tag(12)
        }
        .pickerStyle(.segmented)
    }

    private func weekdays(_ r: BLRegularity) -> some View {
        PLTListGroup {
            ForEach(r.weekdays) { row in
                PLTRow(title: BilansStats.weekdayNames[row.id - 1].capitalized,
                       subtitle: "\(DonneesText.plural(row.count, "session", "sessions")), \(Formatting.duration(minutes: row.meanDuration))",
                       value: "\(Formatting.clock(minutesFromMidnight: row.meanArrival)) à \(Formatting.clock(minutesFromMidnight: row.meanDeparture))",
                       showsSeparator: row.id != r.weekdays.last?.id)
            }
        }
    }

    private func arrivalText(_ r: BLRegularity) -> String {
        guard let delta = r.medianArrivalDelta else { return "Pas assez de créneaux" }
        if delta == 0 { return "Pile à l'heure" }
        return delta < 0 ? "\(-delta) min avant" : "\(delta) min après"
    }

    private func chart(_ r: BLRegularity, tone: PLTTone) -> some View {
        let perWeek: String = String(format: "%.1f", r.daysPerWeek).replacingOccurrences(of: ".", with: ",")
        let items: [PLTBarItem] = (1...7).map { (index: Int) -> PLTBarItem in
            let mean: Int = r.weekdays.first(where: { $0.id == index })?.meanDuration ?? 0
            let name: String = BilansStats.weekdayNames[index - 1]
            return PLTBarItem(id: index, label: String(name.prefix(3)).capitalized, done: Double(mean),
                              summary: "\(name), \(Formatting.duration(minutes: mean)) en moyenne")
        }
        return PLTCard {
            PLTTwinFigures(left: (label: "Session moyenne", value: Formatting.duration(minutes: r.meanDurationMinutes)),
                           right: (label: "Jours par semaine", value: perWeek))
            PLTBarChart(items: items, tone: tone)
        }
    }
}
