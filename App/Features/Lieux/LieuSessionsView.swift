import SwiftUI
import SwiftData

/// Une session dans la fiche de son lieu : le jour, les heures, la durée.
struct PlaceSessionRow: View {
    @Environment(AppSettings.self) private var settings
    let session: WorkSession
    let isLast: Bool

    var body: some View {
        PLTRow(title: PlaceFormat.dayLabel(session.startDate, now: Date(), calendar: Calendar.current),
               subtitle: subtitle,
               value: SessionDisplay.durationText(session, base: settings.calculationBase, now: Date()),
               showsChevron: true,
               showsSeparator: !isLast)
    }

    private var subtitle: String {
        let counts: Bool = session.activity == .work || session.activity == .education
        let suffix: String = !session.isConfirmed ? ", à confirmer" : (counts ? "" : ", pas compté")
        return SessionDisplay.rangeText(session) + suffix
    }
}

extension WorkSession {
    @MainActor
    func historyItem(base: CalculationBase, now: Date) -> PlaceHistoryItem {
        return PlaceHistoryItem(id: uid, start: startDate, seconds: worked(base: base, now: now).seconds, isCounted: isConfirmed, isRunning: endDate == nil)
    }
}

/// Toutes les sessions d'un lieu, mois par mois avec leur total.
struct LieuSessionsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    let place: Place

    var body: some View {
        let sessions: [WorkSession] = place.sessions
        let known: [UUID: WorkSession] = Dictionary(sessions.map { ($0.uid, $0) }, uniquingKeysWith: { (first: WorkSession, _: WorkSession) in first })
        let months: [PlaceMonth] = PlaceHistory.months(sessions.map { $0.historyItem(base: settings.calculationBase, now: Date()) }, calendar: Calendar.current)
        PLTScreen(title: place.name) {
            // Un an de sessions : seules celles à l'écran sont dessinées.
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(months) { (month: PlaceMonth) in
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        header(month)
                        PLTListGroup {
                            ForEach(month.ids, id: \.self) { (id: UUID) in
                                if let session = known[id] {
                                    NavigationLink { SessionByID(id: id) } label: {
                                        PlaceSessionRow(session: session, isLast: id == month.ids.last)
                                    }
                                    .buttonStyle(.pltRow)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func header(_ month: PlaceMonth) -> some View {
        HStack(alignment: .firstTextBaseline) {
            PLTSectionHeader(title: DonneesText.capitalized(Formatting.formatter("MMMM yyyy", calendar: Calendar.current).string(from: month.start)))
            if month.seconds > 0 {
                Text(Formatting.duration(seconds: month.seconds))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}
