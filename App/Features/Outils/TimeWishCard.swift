import SwiftUI
import SwiftData

/// « 2h de sport jeudi » : la journée, le trou trouvé, et le bloc qui se glisse ailleurs au doigt.
struct TimeWishCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let wish: TimeWish
    let facts: AppFacts

    /// Cherché une fois : le créneau ajouté ne se fait pas pousser par lui-même.
    @State private var found: Found? = nil
    @State private var block: DateInterval? = nil
    @State private var isAdded: Bool = false

    private struct Found {
        let facts: AppFacts
        let options: [Date]
    }

    var body: some View {
        let calendar: Calendar = Calendar.current
        PLTCard(raised: true) {
            if let found = found, let block = block {
                content(found, block: block, calendar: calendar)
            } else if found != nil {
                title("Pas de trou de \(Formatting.duration(minutes: wish.minutes)) \(wish.days.count == 1 ? DonneesText.day(wish.days[0], calendar: calendar) : "ces jours-là")")
            }
        }
        .onAppear { search(calendar) }
        .sensoryFeedback(.success, trigger: isAdded) { (_: Bool, new: Bool) in new }
    }

    @ViewBuilder
    private func content(_ found: Found, block: DateInterval, calendar: Calendar) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Image(systemName: isAdded ? "checkmark" : PersonalMoment.symbol(wish.name))
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title(wish.name)
                Text("\(DonneesText.capitalized(DonneesText.dayTitle(block.start, calendar: calendar))), \(Appointments.hours(block.start, block.end, calendar: calendar))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                    .contentTransition(.numericText())
            }
        }
        .accessibilityElement(children: .combine)
        PLTDayRuler(day: calendar.startOfDay(for: block.start), block: block, tone: .accent, others: others(found.facts, on: block.start, calendar: calendar), calendar: calendar) { (next: DateInterval) in
            if !isAdded { self.block = next }
        }
        if !isAdded {
            if found.options.count > 1 {
                DOFlowLayout {
                    // Dans l'ordre du temps, le meilleur déjà choisi.
                    ForEach(found.options.sorted(), id: \.self) { (start: Date) in
                        DOPill(title: pill(start, calendar: calendar), isOn: start == block.start) {
                            withAnimation(.snappy(duration: 0.3)) { self.block = interval(start) }
                        }
                    }
                }
            }
            Button("Ajouter au planning") { add(block) }
                .buttonStyle(.pltPrimary)
                .transition(.opacity)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(.title3, design: .rounded).weight(.bold))
            .foregroundStyle(palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Un seul jour : l'heure suffit.
    private func pill(_ start: Date, calendar: Calendar) -> String {
        let clock: String = Formatting.clock(start, calendar: calendar)
        return wish.days.count == 1 ? clock : "\(DonneesText.capitalized(OutilsValues.day(start, now: Date(), calendar: calendar))) à \(clock)"
    }

    private func interval(_ start: Date) -> DateInterval { return DateInterval(start: start, duration: Double(wish.minutes) * 60) }

    private func others(_ facts: AppFacts, on day: Date, calendar: Calendar) -> [PLTDayRuler.Other] {
        return facts.withoutLeaveShifts(calendar: calendar).shifts
            .filter { $0.end > $0.start && calendar.isDate($0.start, inSameDayAs: day) }
            .map { PLTDayRuler.Other(interval: DateInterval(start: $0.start, end: $0.end), tone: $0.activity.tone) }
    }

    private func search(_ calendar: Calendar) {
        if found != nil { return }
        let known: AppFacts = facts.withClassDays(from: wish.days.first ?? Date(), days: wish.days.count, calendar: calendar).withLessons()
        let options: [Date] = wish.options(facts: known, now: Date(), calendar: calendar)
        found = Found(facts: known, options: options)
        block = options.first.map { interval($0) }
    }

    private func add(_ block: DateInterval) {
        let moment: PersonalMoment = PersonalMoment(name: wish.name, start: block.start, end: block.end)
        withAnimation(.snappy) { isAdded = true }
        if !modules.isActive(Appointments.moduleID) {
            modules.setEnabled(Appointments.moduleID, true)
            ModulePermissions.ask(for: Appointments.moduleID)
        }
        PlanningActions.add([moment.shift], message: "\(wish.name) au planning", context: context, undo: undoCenter)
    }
}
