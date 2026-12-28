import SwiftUI
import SwiftData

struct WeeklyReviewView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    /// Nil tant que l'écran vient de s'ouvrir sans semaine demandée.
    @State private var chosen: Date?
    @State private var isAdding: Bool = false
    @State private var errorMessage: String? = nil

    init(week: Date? = nil) {
        _chosen = State(initialValue: week.map { PlanningRules.weekStart(for: $0, calendar: PlanningSupport.calendar) })
    }

    static func needsReview(_ session: WorkSession) -> Bool {
        !session.isConfirmed || session.hasUnresolvedDoubt || session.activity == .unknown
    }

    var body: some View {
        // Relue quand une session s'ajoute ou s'en va.
        FactsReader { (facts: AppFacts) in
            let week: Date = chosen ?? OpeningWeek.start(facts: facts, now: Date(), calendar: PlanningSupport.calendar)
            // La semaine reste la même quand sa dernière session vient d'être confirmée.
            page(week).onAppear { chosen = week }
        }
    }

    private func page(_ week: Date) -> some View {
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
                arrow("chevron.left", label: "Semaine précédente", from: week, by: -1)
                arrow("chevron.right", label: "Semaine suivante", from: week, by: 1)
                    .disabled(end > Date())
                    .opacity(end > Date() ? 0.4 : 1)
            }
            .pltPeriodSwipe(canGoForward: end <= Date()) { (delta: Int) in chosen = PlanningRules.shiftWeek(week, by: delta, calendar: calendar) }
            if !pending.isEmpty {
                PLTHeroFigure("\(pending.count)", suffix: pending.count == 1 ? "session à vérifier" : "sessions à vérifier")
            }
        } content: {
            if let message = errorMessage { PLTBanner(kind: .error, title: message) }
            PlannedWorkReviewSection(week: week)

            if finished.isEmpty {
                PLTEmptyState(symbol: "calendar", title: "Aucune session terminée", actionTitle: "Ajouter une session", action: { isAdding = true })
            } else if pending.isEmpty {
                PLTEmptyState(symbol: "checkmark.circle", title: "Tout est vérifié",
                              message: DonneesText.plural(finished.count, "session cette semaine-là", "sessions cette semaine-là"))
            } else {
                // Un toucher confirme, sans ouvrir chaque session.
                LazyVStack(spacing: Theme.Spacing.m) {
                    ForEach(pending, id: \.uid) { (session: WorkSession) in
                        SessionConfirmCard(session: session, base: settings.calculationBase, now: Date(), report: { errorMessage = $0 })
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) { SessionAjoutView(suggestedInterval: firstDay(week)) }
    }

    /// Une semaine passée : la session s'ajoute là, pas aujourd'hui.
    private func firstDay(_ week: Date) -> DateInterval? {
        let calendar = PlanningSupport.calendar
        guard PlanningRules.shiftWeek(week, by: 1, calendar: calendar) <= Date(), let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: week) else { return nil }
        return DateInterval(start: start, duration: 3 * 3600)
    }

    private func arrow(_ symbol: String, label: String, from week: Date, by delta: Int) -> some View {
        Button(action: { chosen = PlanningRules.shiftWeek(week, by: delta, calendar: PlanningSupport.calendar) }) {
            PLTHeroIcon(systemName: symbol)
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(label)
    }
}
