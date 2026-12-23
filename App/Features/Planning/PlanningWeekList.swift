import SwiftUI
import SwiftData

/// « Fait », à cocher d'un toucher. Coché, ce n'est plus un bouton : la ligne ouvre la session.
struct PlanningTick: View {
    @Environment(\.palette) private var palette
    var isDone: Bool = false
    /// Lu par VoiceOver : « Marquer fait, lundi, 14:00 à 18:00 ».
    var label: String = ""
    var action: () -> Void = {}

    var body: some View {
        if isDone {
            content.accessibilityElement(children: .ignore).accessibilityLabel("Fait")
        } else {
            Button(action: action) { content }
                .buttonStyle(.plain)
                .accessibilityLabel("Marquer fait\(label.isEmpty ? "" : ", \(label)")")
        }
    }

    private var content: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.body.weight(.semibold))
            Text("Fait").font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(isDone ? palette.textSecondary : palette.accent)
        .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xs)
        .frame(minHeight: 44)
        .background(isDone ? Color.clear : palette.accentSoft, in: Capsule())
        .contentShape(Capsule())
    }
}

/// La semaine en entier, jour par jour : heures, lieu, arrivée et départ, et « Fait » à cocher.
struct PlanningWeekList: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    let data: PlanningWeekData
    let shifts: [PlannedShift]
    let sessions: [WorkSession]
    let actions: PlanningDayActions
    let open: (Date) -> Void
    let confirm: (WorkSession) -> Void
    let tickAll: () -> Void

    private var calendar: Calendar { return PlanningSupport.calendar }

    /// Les jours où il y a quelque chose à dire.
    private var shown: [PlanningWeekDay] {
        return data.days.filter { !$0.lines.isEmpty || !data.leaves(on: $0.day).isEmpty }
    }

    var body: some View {
        let list: [PlanningWeekDay] = shown
        let all: [PlanningWeekLine] = data.days.flatMap { $0.lines }
        let waiting: Int = all.filter { $0.isWaiting }.count
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Jour par jour", actionTitle: waiting > 1 ? "Tout est fait (\(waiting))" : nil, action: tickAll)
            PLTListGroup {
                if list.isEmpty {
                    Text("Rien de prévu")
                        .foregroundStyle(palette.textSecondary)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(list) { (item: PlanningWeekDay) in
                    dayHeader(item.day)
                    ForEach(data.leaves(on: item.day)) { (leave: LeaveFact) in
                        leaveRow(leave)
                    }
                    ForEach(item.lines) { (line: PlanningWeekLine) in
                        row(line)
                    }
                    if item.id != list.last?.id { DODivider() }
                }
            }
        }
        .sensoryFeedback(.success, trigger: all.filter { $0.state == .done }.count) { (old: Int, new: Int) in new > old }
    }

    // MARK: Jour

    private func dayHeader(_ day: Date) -> some View {
        Button(action: { open(day) }) {
            HStack(spacing: Theme.Spacing.s) {
                Text(DonneesText.capitalized(DonneesText.dayTitle(day, calendar: calendar)))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(calendar.isDate(day, inSameDayAs: data.now) ? palette.accent : palette.textPrimary)
                if let holiday = SchoolCalendar.holidayName(day, calendar: calendar) { PLTChip(holiday, kind: .neutral) }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre ce jour")
    }

    private func leaveRow(_ leave: LeaveFact) -> some View {
        Button(action: { actions.editLeave(leave) }) {
            Label(PlanningSupport.leaveKindTitle(leave.kind), systemImage: "sun.max")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Modifier le congé")
    }

    // MARK: Ligne

    @ViewBuilder
    private func row(_ line: PlanningWeekLine) -> some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s))
        layout {
            opening(line)
            tick(line)
        }
        .padding(.trailing, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.xs)
    }

    /// Toucher la ligne : la session, le créneau, ou les autres réponses quand rien n'est noté.
    @ViewBuilder
    private func opening(_ line: PlanningWeekLine) -> some View {
        let shift: PlannedShift? = line.shiftID.flatMap { (id: UUID) -> PlannedShift? in shifts.first(where: { $0.uid == id }) }
        if let id = line.sessionID, let session = sessions.first(where: { $0.uid == id }) {
            NavigationLink { SessionDetailView(session: session) } label: { label(line) }
                .buttonStyle(.plain)
                .accessibilityHint("Corriger la session")
        } else if let shift = shift, line.state == .missed || line.state == .skipped {
            Menu {
                Button("Fait, \(PlanningSupport.range(start: shift.start, end: shift.end))") { actions.log(shift) }
                if let seen = line.seen {
                    Button("Fait, \(PlanningSupport.range(start: seen.start, end: seen.end))") { actions.logAt(shift, seen) }
                }
                Button("Fait à d'autres heures") { actions.logOther(shift) }
                if line.state == .missed { Button("J'y étais pas") { actions.absent(shift) } }
                Button("Modifier le créneau") { actions.edit(shift) }
            } label: { label(line) }
            .buttonStyle(.plain)
        } else if let shift = shift {
            Button(action: { actions.edit(shift) }) { label(line) }
                .buttonStyle(.plain)
                .accessibilityHint("Modifier le créneau")
        } else {
            Button(action: { open(line.start) }) { label(line) }
                .buttonStyle(.plain)
                .accessibilityHint("Ouvre ce jour")
        }
    }

    @ViewBuilder
    private func tick(_ line: PlanningWeekLine) -> some View {
        let name: String = "\(PlanningText.weekday(line.start).lowercased()), \(hours(line))"
        switch line.state {
        case .done:
            PlanningTick(isDone: true)
        case .missed:
            if let shift = shifts.first(where: { $0.uid == line.shiftID }) {
                PlanningTick(label: name) { actions.log(shift) }
            }
        case .toConfirm:
            if let session = sessions.first(where: { $0.uid == line.sessionID }) {
                PlanningTick(label: name) { confirm(session) }
            }
        case .plain, .running, .skipped:
            EmptyView()
        }
    }

    private func hours(_ line: PlanningWeekLine) -> String {
        if let end = line.end { return PlanningSupport.range(start: line.start, end: end) }
        return "Depuis \(Formatting.clock(line.start, calendar: calendar))"
    }

    private func title(_ line: PlanningWeekLine) -> String {
        var name: String = line.titles.isEmpty ? line.activity.title : PlanningWeekLines.subjects(line.titles)
        if let place = data.facts.place(line.placeID) { name = line.titles.isEmpty ? place.name : "\(name), \(place.name)" }
        switch line.state {
        case .skipped: return "\(name), pas fait"
        case .running: return "\(name), en cours"
        case .plain, .toConfirm, .missed, .done: return name
        }
    }

    /// « 4 h 00 comptées » quand ce n'est pas la durée des heures écrites au-dessus.
    private func length(_ line: PlanningWeekLine) -> String {
        let text: String = DonneesText.glued(Formatting.duration(minutes: line.minutes))
        if !line.isRecounted { return text }
        return line.sessionID == nil ? "\(text) de cours" : "\(text) comptées"
    }

    /// Le créneau prévu reste le repère : cocher ne change pas l'heure en gras.
    private func headline(_ line: PlanningWeekLine) -> String {
        if let planned = line.planned { return PlanningSupport.range(start: planned.start, end: planned.end) }
        return hours(line)
    }

    /// Les heures faites quand elles ne sont pas celles du planning.
    private func realText(_ line: PlanningWeekLine) -> String? {
        guard let planned = line.planned, !line.isDetected else { return nil }
        guard let end = line.end else { return "Depuis \(Formatting.clock(line.start, calendar: calendar))" }
        if planned.start == line.start && planned.end == end { return nil }
        return "Fait de \(PlanningSupport.range(start: line.start, end: end))"
    }

    private func label(_ line: PlanningWeekLine) -> some View {
        let isFaded: Bool = line.state != .done
        return HStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Capsule()
                .fill(line.activity.tone.chart(palette).opacity(isFaded ? 0.38 : 1))
                .frame(width: 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(headline(line))
                        .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(line.state == .skipped ? palette.textSecondary : palette.textPrimary)
                    if line.isConflict {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(palette.warning)
                            .accessibilityLabel("En double")
                    }
                    if line.isDetected && line.planned == nil {
                        Image(systemName: "location.fill")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityLabel("Heures d'arrivée et de départ")
                    }
                }
                Text("\(title(line)), \(length(line))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                if line.isDetected && line.planned != nil {
                    PlanningSeenText(start: line.start, end: line.end)
                } else if let seen = line.seen {
                    PlanningSeenText(start: seen.start, end: seen.end)
                }
                if let real = realText(line) { note(real) }
                if let gap = line.gapMinutes, gap != 0 { note("\(PlanningSupport.differenceText(minutes: gap)) que prévu") }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 20)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote.monospacedDigit())
            .foregroundStyle(palette.textSecondary)
    }
}

/// « Arrivée 13:52, départ 18:07 », mesuré par la position.
struct PlanningSeenText: View {
    @Environment(\.palette) private var palette
    let start: Date
    /// Nil : toujours sur place.
    let end: Date?

    private var text: String {
        let arrival: String = "Arrivée \(Formatting.clock(start, calendar: PlanningSupport.calendar))"
        return end.map { "\(arrival), départ \(Formatting.clock($0, calendar: PlanningSupport.calendar))" } ?? arrival
    }

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "location.fill").imageScale(.small).accessibilityHidden(true)
        }
        .labelStyle(PlanningTightLabelStyle())
        .font(.footnote.weight(.medium).monospacedDigit())
        .foregroundStyle(palette.textPrimary)
    }
}

private struct PlanningTightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            configuration.icon
            configuration.title
        }
    }
}
