import SwiftUI
import SwiftData

/// Ce qu'on peut faire depuis la carte d'un jour.
struct PlanningDayActions {
    let edit: (PlannedShift) -> Void
    let duplicate: (PlannedShift) -> Void
    /// Le créneau a été fait aux heures prévues.
    let log: (PlannedShift) -> Void
    /// Fait aux heures mesurées par la position.
    let logAt: (PlannedShift, DateInterval) -> Void
    /// Fait à d'autres heures : la saisie s'ouvre.
    let logOther: (PlannedShift) -> Void
    /// Pas fait : la raison est demandée.
    let absent: (PlannedShift) -> Void
    let delete: (PlannedShift) -> Void
    let leave: () -> Void
    /// Nil si le carnet d'échanges est coupé.
    let swap: (() -> Void)?
    let editLeave: (LeaveFact) -> Void
    let deleteLeave: (LeaveFact) -> Void
}

/// Le jour choisi : ses créneaux dans l'ordre, faits, en cours et prévus, avec leurs actions.
struct PlanningDayCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules

    let day: Date
    let data: PlanningWeekData
    let shifts: [PlannedShift]
    let sessions: [WorkSession]
    /// Vrai au Planning : le titre ouvre le détail du jour.
    var linksToDay: Bool = false
    let actions: PlanningDayActions
    @State private var team: [EchMember] = []

    private var calendar: Calendar { return PlanningSupport.calendar }

    private struct Item: Identifiable {
        enum Source {
            case session(WorkSession, PlannedMatch?)
            /// Créneau prévu. Vrai : passé, et rien n'a été noté.
            case shift(PlannedShift, Bool)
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
                 title: s.place?.name ?? s.activity.title, tone: s.activity.tone,
                 source: .session(s, data.match(s.uid, minutes: workedMinutes(s))))
        }
        for b in data.busy where b.start < bounds.end && b.end > bounds.start {
            // Un créneau passé et déjà fait n'est pas répété.
            if b.end <= data.now && done.contains(where: { $0.activity == b.activity && $0.startDate < b.end && ($0.endDate ?? data.now) > b.start }) { continue }
            if let model = shifts.first(where: { $0.uid == b.shiftID }) {
                result.append(Item(id: "p\(model.uid.uuidString)", start: b.start, end: b.end, title: shiftTitle(model, fallback: b.title),
                                   tone: b.activity.tone,
                                   source: .shift(model, b.activity == .work && !data.isSkipped(model.uid) && PlanningEditRules.isMissed(b, sessions: data.sessions, now: data.now))))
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

    /// Les collègues qui bossent en même temps.
    private func company(_ shift: PlannedShift) -> String? {
        return shift.activity == .work ? EchTeamRules.company(team, start: shift.start, end: shift.end) : nil
    }

    /// Une période bloquée touche ce jour (section 114).
    private var isBlocked: Bool {
        let blocks: [HorBlock] = HorStores.activeBlocks(modules.isActive("blocked_periods"))
        let start: Date = calendar.startOfDay(for: day)
        return !HorBlockedRules.blocks(blocks, touching: start, end: PlanningSupport.nextDay(start), hardOnly: false, calendar: calendar).isEmpty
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
            if let total = totalText(list) {
                Text(total)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, Theme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
        .onAppear { team = modules.isActive("team_swaps") ? EchStores.team.load(defaultValue: []) : [] }
    }

    /// Une session sur plusieurs créneaux, ou l'inverse : l'écart se lit sur la journée.
    private func totalText(_ list: [Item]) -> String? {
        guard linksToDay, !data.sessions.contains(where: { $0.isRunning }) else { return nil }
        let hasUnmatched: Bool = list.contains(where: { (item: Item) -> Bool in
            if case .session(_, let match) = item.source { return match == nil }
            return false
        })
        let planned: Int = data.plannedMinutes(on: day)
        if !hasUnmatched || planned == 0 || data.plannedMinutes(on: day, from: data.now) > 0 { return nil }
        let gap: String = PlanningSupport.differenceText(minutes: data.doneMinutes(on: day) - planned).lowercased()
        return "\(DonneesText.glued(Formatting.duration(minutes: planned))) prévu ce jour-là, \(gap)"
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
            .buttonStyle(.pltTap)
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
            if isBlocked {
                PLTChip("Bloqué", kind: .neutral)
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
        case .session(let session, let match):
            let planned: PlannedShift? = match.flatMap { (m: PlannedMatch) -> PlannedShift? in shifts.first(where: { $0.uid == m.shiftID }) }
            HStack(spacing: 0) {
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    HStack(spacing: Theme.Spacing.s) {
                        line(item, tag: sessionTag(session), isDone: session.isConfirmed, detail: match.map { plannedText($0) })
                        if planned == nil { chevron }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Corriger la session")
                if let shift = planned {
                    Menu {
                        Button("Modifier le créneau prévu") { actions.edit(shift) }
                        Button("Dupliquer") { actions.duplicate(shift) }
                        Button("Supprimer le créneau prévu", role: .destructive) { actions.delete(shift) }
                    } label: {
                        menuLabel
                    }
                    .buttonStyle(.pltTap)
                    .accessibilityLabel("Actions pour \(item.title)")
                }
            }
        case .shift(let shift, let isMissed):
            // La réponse la plus probable reste visible, pas cachée dans le menu.
            VStack(alignment: .leading, spacing: 0) {
                shiftRow(item, shift, isMissed: isMissed)
                if isMissed {
                    DOFlowLayout {
                        PlanningTick(label: PlanningSupport.range(start: shift.start, end: shift.end)) { actions.log(shift) }
                        if let seen = data.seen(shift.uid) {
                            DOPill(title: PlanningSupport.range(start: seen.start, end: seen.end)) { actions.logAt(shift, seen) }
                        }
                        DOPill(title: "J'y étais pas") { actions.absent(shift) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, Theme.Spacing.s)
                }
            }
        case .lesson:
            line(item, tag: "prévu", isDone: false)
                .padding(.trailing, 20)
        }
    }

    private func shiftRow(_ item: Item, _ shift: PlannedShift, isMissed: Bool) -> some View {
        return HStack(spacing: Theme.Spacing.s) {
            Button(action: { actions.edit(shift) }) {
                line(item, tag: isMissed ? "rien de noté" : "prévu", isDone: false,
                     detail: isMissed ? data.seen(shift.uid).map { seenText($0) } : company(shift)).contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Modifier les heures")
            Menu {
                if !isMissed && shift.activity == .work && shift.end <= data.now {
                    Button("Fait") { actions.log(shift) }
                }
                if isMissed { Button("Fait à d'autres heures") { actions.logOther(shift) } }
                Button("Modifier") { actions.edit(shift) }
                Button("Dupliquer") { actions.duplicate(shift) }
                Button("Supprimer", role: .destructive) { actions.delete(shift) }
            } label: {
                menuLabel
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Actions pour \(item.title)")
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(palette.textTertiary)
            .frame(width: 44)
            .accessibilityHidden(true)
    }

    /// « Arrivée 13:52, départ 18:07 ».
    private func seenText(_ seen: DateInterval) -> String {
        return "Arrivée \(Formatting.clock(seen.start, calendar: calendar)), départ \(Formatting.clock(seen.end, calendar: calendar))"
    }

    /// « Prévu 14:00 à 18:00, 15 min de plus ».
    private func plannedText(_ match: PlannedMatch) -> String {
        return "Prévu \(PlanningSupport.range(start: match.start, end: match.end)), \(PlanningSupport.differenceText(minutes: match.differenceMinutes).lowercased())"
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

    private func workedMinutes(_ session: WorkSession) -> Int {
        return SessionDurations.shown(session.worked(base: settings.calculationBase, now: data.now).seconds, exact: session.exactSeconds(now: data.now), activity: session.activity) / 60
    }

    private func minutes(_ item: Item) -> Int {
        if case .session(let session, _) = item.source { return workedMinutes(session) }
        return max(0, Int((item.end ?? data.now).timeIntervalSince(item.start)) / 60)
    }

    /// Heures arrondies ou pause : la durée comptée n'est pas celle des heures écrites.
    private func isRecounted(_ item: Item) -> Bool {
        guard let end = item.end else { return false }
        return Int(end.timeIntervalSince(item.start)) / 60 != minutes(item)
    }

    private func line(_ item: Item, tag: String, isDone: Bool, detail: String? = nil) -> some View {
        let hours: String = item.end.map { PlanningSupport.range(start: item.start, end: $0) }
            ?? "Depuis \(Formatting.clock(item.start, calendar: calendar))"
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
                    if let detail = detail {
                        Text(detail)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                if !stacked { Spacer(minLength: 0) }
                Text(DonneesText.glued(Formatting.duration(minutes: minutes(item))) + (isRecounted(item) ? " comptées" : ""))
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
        HStack(spacing: 0) {
            Button(action: { actions.editLeave(leave) }) {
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
                .padding(.leading, 20)
                .padding(.vertical, Theme.Spacing.s)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Modifier le congé")
            Menu {
                Button("Modifier") { actions.editLeave(leave) }
                Button("Supprimer", role: .destructive) { actions.deleteLeave(leave) }
            } label: {
                menuLabel
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Actions pour \(PlanningSupport.leaveKindTitle(leave.kind).lowercased())")
        }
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
            if let first = moves.first, let travel = PlanningText.travel(first) {
                Text(travel)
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

    /// Trajet laissé avec le voisin, nil si l'app ne l'a jamais mesuré.
    static func travel(_ move: PlanningMove) -> String? {
        if !move.isTravelKnown || move.travelMinutes == 0 { return nil }
        return DonneesText.glued(Formatting.duration(minutes: move.travelMinutes)) + " de trajet"
    }
}
