import SwiftUI
import SwiftData

struct WeeklyReviewView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @State private var week: Date

    init(week: Date = Date()) {
        _week = State(initialValue: PlanningRules.weekStart(for: week, calendar: PlanningSupport.calendar))
    }

    static func needsReview(_ session: WorkSession) -> Bool {
        !session.isConfirmed || session.hasUnresolvedDoubt || session.activity == .unknown
    }

    var body: some View {
        // Relue quand une session s'ajoute ou s'en va.
        FactsReader { (_: AppFacts) in page }
    }

    private var page: some View {
        let calendar = PlanningSupport.calendar
        let end = PlanningRules.shiftWeek(week, by: 1, calendar: calendar)
        let near: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>.near(DateInterval(start: week, end: end)))) ?? []
        let finished: [WorkSession] = near.reversed().filter { (session: WorkSession) -> Bool in
            guard let finish = session.endDate else { return false }
            return session.startDate < end && finish > week
        }
        let pending = finished.filter(Self.needsReview)

        return PLTHeroScreen(title: "Revue de la semaine") {
            HStack(spacing: Theme.Spacing.s) {
                Text(DonneesText.weekTitle(week, calendar: calendar))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(palette.heroOn)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                arrow("chevron.left", label: "Semaine précédente", by: -1)
                arrow("chevron.right", label: "Semaine suivante", by: 1)
                    .disabled(end > Date())
                    .opacity(end > Date() ? 0.4 : 1)
            }
            .pltPeriodSwipe(canGoForward: end <= Date()) { (delta: Int) in week = PlanningRules.shiftWeek(week, by: delta, calendar: calendar) }
            if !pending.isEmpty {
                PLTHeroFigure("\(pending.count)", suffix: pending.count == 1 ? "session à vérifier" : "sessions à vérifier")
            }
        } content: {
            PlannedWorkReviewSection(week: week)

            if pending.isEmpty {
                PLTEmptyState(symbol: finished.isEmpty ? "calendar" : "checkmark.circle",
                              title: finished.isEmpty ? "Aucune session terminée" : "Tout est vérifié",
                              message: finished.isEmpty ? "" : DonneesText.plural(finished.count, "session cette semaine-là", "sessions cette semaine-là"))
            } else {
                PLTListGroup {
                    ForEach(pending) { (session: WorkSession) in
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            PLTRow(symbol: session.activity.symbolName, tone: session.activity.tone,
                                   title: session.place?.name ?? session.activity.title,
                                   subtitle: subtitle(for: session), showsChevron: true,
                                   showsSeparator: session.uid != pending.last?.uid)
                        }
                        .buttonStyle(.pltRow)
                    }
                }
            }
        }
    }

    private func arrow(_ symbol: String, label: String, by delta: Int) -> some View {
        Button(action: { week = PlanningRules.shiftWeek(week, by: delta, calendar: PlanningSupport.calendar) }) {
            PLTHeroIcon(systemName: symbol)
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(label)
    }

    private func subtitle(for session: WorkSession) -> String {
        let calendar = session.calendar
        let date = DonneesText.capitalized(DonneesText.nearDay(session.startDate, calendar: calendar))
        let start = Formatting.clock(session.startDate, calendar: calendar)
        let times = session.endDate.map { end in
            let clock = Formatting.clock(end, calendar: calendar)
            if calendar.isDate(end, inSameDayAs: session.startDate) { return "\(start) à \(clock)" }
            return "\(start) à \(PlanningSupport.dayShort(end)) \(clock)"
        } ?? start
        // « À vérifier » est déjà dit en haut : seulement ce qui manque.
        let reason: String = session.activity == .unknown ? "\nActivité à choisir" : (session.hasUnresolvedDoubt ? "\nHoraires à vérifier" : "")
        return "\(date), \(times)\(reason)"
    }
}
