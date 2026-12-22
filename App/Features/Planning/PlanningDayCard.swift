import SwiftUI
import SwiftData

/// Ce qu'on peut faire depuis la carte d'un jour.
struct PlanningDayActions {
    let edit: (PlannedShift) -> Void
    let delete: (PlannedShift) -> Void
    let leave: () -> Void
    /// Nil si le carnet d'échanges est coupé.
    let swap: (() -> Void)?
    let deleteLeave: (LeaveFact) -> Void
}

/// Le jour choisi : ses créneaux dans l'ordre, faits, en cours et prévus, avec leurs actions.
struct PlanningDayCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppSettings.self) private var settings

    let day: Date
    let data: PlanningWeekData
    let shifts: [PlannedShift]
    let sessions: [WorkSession]
    /// Vrai au Planning : le titre ouvre le détail du jour.
    var linksToDay: Bool = false
    let actions: PlanningDayActions

    private var calendar: Calendar { return PlanningSupport.calendar }

    private struct Item: Identifiable {
        enum Source {
            case session(WorkSession)
            case shift(PlannedShift)
            /// Cours de l'emploi du temps.
            case lesson
        }

        let id: String
        let start: Date
        let end: Date?
        let title: String
        let tone: PLTTone
        let source: Source
    }

    private var items: [Item] {
        let bounds: DateInterval = FactPeriods.day(day, calendar: calendar)
        let done: [WorkSession] = sessions.filter { (s: WorkSession) -> Bool in
            s.startDate < bounds.end && (s.endDate ?? data.now) > bounds.start
        }
        var result: [Item] = done.map { (s: WorkSession) -> Item in
            Item(id: "s\(s.uid.uuidString)", start: s.startDate, end: s.endDate,
                 title: s.place?.name ?? s.activity.title, tone: s.activity.tone, source: .session(s))
        }
        for b in data.busy where b.start < bounds.end && b.end > bounds.start {
            // Un créneau passé et déjà fait n'est pas répété.
            if b.end <= data.now && done.contains(where: { $0.activity == b.activity && $0.startDate < b.end && ($0.endDate ?? data.now) > b.start }) { continue }
            if let model = shifts.first(where: { $0.uid == b.shiftID }) {
                result.append(Item(id: "p\(model.uid.uuidString)", start: b.start, end: b.end, title: shiftTitle(model, fallback: b.title),
                                   tone: b.activity.tone, source: .shift(model)))
            } else {
                result.append(Item(id: "c\(b.start.timeIntervalSince1970)\(b.title)", start: b.start, end: b.end, title: b.title,
                                   tone: b.activity.tone, source: .lesson))
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    private func shiftTitle(_ shift: PlannedShift, fallback: String) -> String {
        if let place = data.facts.place(shift.placeUID) { return "\(shift.activity.title), \(place.name)" }
        return shift.note.isEmpty || shift.activity == .education ? fallback : "\(fallback), \(shift.note)"
    }

    /// Congé et échange : seulement tant que rien n'est commencé.
    private var canPlan: Bool {
        let today: Date = calendar.startOfDay(for: data.now)
        if day > today { return true }
        if day < today { return false }
        return !sessions.contains(where: { $0.activity == .work && calendar.isDate($0.startDate, inSameDayAs: day) })
    }

    var body: some View {
        let list: [Item] = items
        let leaves: [LeaveFact] = data.leaves(on: day)
        return PLTListGroup {
            header
            ForEach(leaves) { (leave: LeaveFact) in
                leaveRow(leave)
            }
            if list.isEmpty && leaves.isEmpty {
                Text("Rien de prévu")
                    .font(.body)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, Theme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(list) { (item: Item) in
                row(item)
            }
            if canPlan {
                DOFlowLayout {
                    if leaves.isEmpty { Button("Congé", action: actions.leave) }
                    if let swap = actions.swap { Button("Échanger", action: swap) }
                }
                .buttonStyle(.pltText)
                .padding(.horizontal, 20)
                .padding(.vertical, Theme.Spacing.s)
            }
        }
    }

    // MARK: Titre

    @ViewBuilder
    private var header: some View {
        let title: String = DonneesText.capitalized(DonneesText.dayTitle(day, calendar: calendar))
        if linksToDay {
            NavigationLink {
                PlanningJourView(day: day)
            } label: {
                headerLabel(title, showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Ouvre le détail du jour")
        } else {
            headerLabel("Créneaux", showsChevron: false)
        }
    }

    private func headerLabel(_ title: String, showsChevron: Bool) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let holiday = SchoolCalendar.holidayName(day, calendar: calendar) {
                PLTChip(holiday, kind: .neutral)
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: Lignes

    @ViewBuilder
    private func row(_ item: Item) -> some View {
        switch item.source {
        case .session(let session):
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                HStack(spacing: Theme.Spacing.s) {
                    line(item, tag: sessionTag(session), isDone: session.isConfirmed)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 44)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Corriger la session")
        case .shift(let shift):
            HStack(spacing: Theme.Spacing.s) {
                Button(action: { actions.edit(shift) }) {
                    line(item, tag: "prévu", isDone: false).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Modifier les heures")
                Menu {
                    Button("Modifier") { actions.edit(shift) }
                    Button("Supprimer", role: .destructive) { actions.delete(shift) }
                } label: {
                    menuLabel
                }
                .accessibilityLabel("Actions pour \(item.title)")
            }
        case .lesson:
            line(item, tag: "prévu", isDone: false)
                .padding(.trailing, 20)
        }
    }

    private var menuLabel: some View {
        Image(systemName: "ellipsis")
            .font(.body.weight(.semibold))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func sessionTag(_ session: WorkSession) -> String {
        if session.endDate == nil { return "en cours" }
        return session.isConfirmed ? "fait" : "à confirmer"
    }

    private func minutes(_ item: Item) -> Int {
        if case .session(let session) = item.source {
            return session.worked(base: settings.calculationBase, now: data.now).seconds / 60
        }
        return max(0, Int((item.end ?? data.now).timeIntervalSince(item.start)) / 60)
    }

    private func line(_ item: Item, tag: String, isDone: Bool) -> some View {
        let hours: String = item.end.map { PlanningSupport.range(start: item.start, end: $0) }
            ?? "depuis \(Formatting.clock(item.start, calendar: calendar))"
        let stacked: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s))
        return HStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Capsule()
                .fill(item.tone.chart(palette).opacity(isDone ? 1 : 0.38))
                .frame(width: 5)
                .accessibilityHidden(true)
            layout {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(hours)
                        .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                    Text("\(item.title), \(tag)")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                if !stacked { Spacer(minLength: 0) }
                Text(DonneesText.glued(Formatting.duration(minutes: minutes(item))))
                    .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 20)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func leaveRow(_ leave: LeaveFact) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(PlanningSupport.leaveKindTitle(leave.kind))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                if !leave.note.isEmpty {
                    Text(leave.note)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            Button("Supprimer ce congé", role: .destructive) { actions.deleteLeave(leave) }
                .buttonStyle(.pltText)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

/// Un jour en double : combien, contre quoi, et le premier horaire qui passe.
struct PlanningClashCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    let clash: PlanningClash
    let moves: [PlanningMove]
    let apply: (PlanningMove) -> Void
    let openAll: () -> Void

    private var calendar: Calendar { return PlanningSupport.calendar }

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        return PLTCard(raised: true) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.warning)
                    .accessibilityHidden(true)
                Text("\(PlanningText.weekday(clash.shift.start)), \(DonneesText.glued(Formatting.duration(minutes: clash.minutes))) en double")
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(PlanningText.against(clash))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            layout {
                if let first = moves.first {
                    Button(PlanningText.moveTitle(first)) { apply(first) }
                        .buttonStyle(.pltPrimary)
                    Button("Autre", action: openAll)
                        .buttonStyle(.pltSecondary)
                } else {
                    Button("Régler le conflit", action: openAll)
                        .buttonStyle(.pltPrimary)
                }
            }
            .padding(.top, Theme.Spacing.xs)
            if let first = moves.first {
                Text(PlanningText.travel(first))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}

/// Feuille « Régler le conflit » : tout ce qui peut le résoudre. L'écran d'en dessous la ferme ou la remplace.
struct PlanningClashSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let clash: PlanningClash
    let moves: [PlanningMove]
    let apply: (PlanningMove) -> Void
    let edit: () -> Void
    let swap: (() -> Void)?
    let leave: () -> Void
    /// Nil pour deux tafs : seul un conflit de cours peut être marqué réglé.
    let settle: (() -> Void)?

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Régler le conflit") {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("\(DonneesText.glued(Formatting.duration(minutes: clash.minutes))) en double")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                    Text(PlanningText.against(clash))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                .accessibilityElement(children: .combine)
                if !moves.isEmpty {
                    PLTListGroup {
                        ForEach(moves) { (move: PlanningMove) in
                            PLTRow(symbol: move.direction == .later ? "arrow.right" : "arrow.left",
                                   title: "\(move.direction == .later ? "Décaler" : "Avancer") \(PlanningSupport.range(start: move.start, end: move.end))",
                                   subtitle: PlanningText.travel(move), showsSeparator: move.id != moves.last?.id) {
                                apply(move)
                            }
                        }
                    }
                }
                PLTListGroup {
                    PLTRow(symbol: "clock", title: "Choisir d'autres heures", action: edit)
                    if let swap = swap {
                        PLTRow(symbol: "arrow.left.arrow.right", title: "Échanger le jour", action: swap)
                    }
                    PLTRow(symbol: "sun.max", title: "Poser un congé", showsSeparator: settle != nil, action: leave)
                    if let settle = settle {
                        PLTRow(symbol: "checkmark", title: "C'est réglé", showsSeparator: false, action: settle)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Phrases courtes du Planning.
enum PlanningText {
    static func weekday(_ date: Date) -> String {
        return DonneesText.capitalized(Formatting.formatter("EEEE", calendar: PlanningSupport.calendar).string(from: date))
    }

    /// « Taf 14:00 à 17:00, Maths 13:00 à 16:00 ».
    static func against(_ clash: PlanningClash) -> String {
        let own: String = "Taf \(PlanningSupport.range(start: clash.shift.start, end: clash.shift.end))"
        let others: [String] = clash.others.map { "\($0.title) \(PlanningSupport.range(start: $0.start, end: $0.end))" }
        return ([own] + others).joined(separator: ", ")
    }

    static func moveTitle(_ move: PlanningMove) -> String {
        let verb: String = move.direction == .later ? "Décaler" : "Avancer"
        return "\(verb) à \(Formatting.clock(move.start, calendar: PlanningSupport.calendar))"
    }

    static func travel(_ move: PlanningMove) -> String {
        return DonneesText.glued(Formatting.duration(minutes: move.travelMinutes)) + " de trajet"
    }
}
