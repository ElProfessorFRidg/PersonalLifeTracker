import SwiftUI
import SwiftData

/// Titre d'une carte du planning, avec son total à droite.
struct PlanningCardHeader: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let detail: String
    /// Plus que le contrat.
    var isAlert: Bool = false

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        return layout {
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Spacing.s) }
            Text(detail)
                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(isAlert ? palette.warning : palette.textSecondary)
        }
        .padding(.leading, 20)
        .padding(.trailing, detail.isEmpty ? 0 : Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

/// Le prochain taf, en très grand. En service : jusqu'à quand. Sans taf à venir : le prochain cours.
struct PlanningNextCard: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52
    let data: PlanningHorizonData
    let open: (PlanningWeekLine) -> Void
    let add: () -> Void

    private var calendar: Calendar { return PlanningSupport.calendar }

    private var running: PlanningWeekLine? {
        return data.weeks.lazy.flatMap { $0.lines }.first(where: { $0.state == .running && $0.activity == .work })
    }

    private var nextClass: PlanningWeekLine? {
        return data.weeks.lazy.flatMap { $0.lines }.first(where: { $0.activity == .education && $0.state == .plain && $0.start > data.now })
    }

    var body: some View {
        if let line = running ?? PlanningHorizon.next(in: data.weeks, now: data.now) ?? nextClass {
            Button(action: { open(line) }) {
                VStack(alignment: .leading, spacing: 0) {
                    when(line)
                    hours(line)
                    Text(detail(line))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                PLTHeroFigure("Rien de prévu")
                Button("Ajouter un créneau", action: add).buttonStyle(.pltPrimary)
            }
        }
    }

    private func when(_ line: PlanningWeekLine) -> some View {
        let isSameMonth: Bool = calendar.isDate(line.start, equalTo: data.now, toGranularity: .month)
        let day: String = DonneesText.capitalized(Formatting.formatter(isSameMonth ? "EEEE d" : "EEEE d MMMM", calendar: calendar).string(from: line.start))
        let title: String = line.state == .running ? "En ce moment" : (calendar.isDate(line.start, inSameDayAs: data.now) ? "Aujourd'hui" : day)
        let note: String = line.state == .running ? "depuis \(Formatting.clock(line.start, calendar: calendar))"
            : PlanningRows.countdown(to: line.start, now: data.now, calendar: calendar)
        return (Text(title).fontWeight(.semibold).foregroundStyle(palette.textPrimary) + Text(" \(note)").foregroundStyle(palette.textSecondary))
            .font(.system(.body, design: .rounded))
    }

    private func hours(_ line: PlanningWeekLine) -> some View {
        let shown: DateInterval? = line.planned ?? line.end.map { DateInterval(start: line.start, end: max(line.start, $0)) }
        let points: CGFloat = min(size, 76)
        let big: Font = .system(size: points, weight: .heavy, design: .rounded).monospacedDigit()
        let small: Font = .system(size: points * 0.44, weight: .medium, design: .rounded)
        let start: Text = Text(Formatting.clock(shown?.start ?? line.start, calendar: calendar)).font(big)
        let end: Text = Text(" à ").font(small).foregroundStyle(palette.textSecondary)
            + Text(Formatting.clock(shown?.end ?? line.start, calendar: calendar)).font(big)
        return (shown == nil ? start : start + end)
            .foregroundStyle(line.activity.tone.color(palette))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    /// « Épicerie du Pont, 5 h ».
    private func detail(_ line: PlanningWeekLine) -> String {
        let name: String = line.titles.isEmpty ? (data.facts.place(line.placeID)?.name ?? line.activity.title) : PlanningWeekLines.subjects(line.titles)
        let minutes: Int = line.planned.map { Int($0.duration) / 60 } ?? line.minutes
        return minutes > 0 ? "\(name), \(PlanningText.hours(minutes))" : name
    }
}

/// Une ligne du planning : l'état, le jour, les heures, puis « Fait » ou la durée.
struct PlanningRowView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var dayWidth: CGFloat = 60

    let row: PlanningRow
    let data: PlanningHorizonData
    let shifts: [PlannedShift]
    let sessions: [WorkSession]
    let open: () -> Void
    let tick: (PlanningWeekLine) -> Void

    private var calendar: Calendar { return PlanningSupport.calendar }

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s))
        return layout {
            opening
            if case .line(let line) = row, line.isWaiting {
                PlanningTick(label: "\(DonneesText.dayTitle(line.start, calendar: calendar)), \(PlanningText.hours(line))") { tick(line) }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
    }

    /// Une session s'ouvre dans son détail, le reste en feuille.
    @ViewBuilder
    private var opening: some View {
        if case .line(let line) = row, let session = sessions.first(where: { $0.uid == line.sessionID }) {
            NavigationLink { SessionDetailView(session: session) } label: { label }
                .buttonStyle(.plain)
        } else {
            Button(action: open) { label }
                .buttonStyle(.plain)
        }
    }

    private var label: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s + Theme.Spacing.xxs))
        return layout {
            state
            Text(dayText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
                .frame(width: typeSize.isAccessibilitySize ? nil : dayWidth, alignment: .leading)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.8)
            texts
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let trailing = trailing {
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Theme.Spacing.xxs) {
                    Text(trailing)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                    if let gap = HoursGap.short(shiftGap) {
                        Text(gap)
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle((shiftGap ?? 0) > 0 ? palette.warning : palette.textPrimary)
                            .accessibilityLabel(HoursGap.spoken(shiftGap) ?? "")
                    }
                }
                .fixedSize()
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var dayText: String {
        if case .leave(_, let first, let last) = row, first != last {
            return "\(calendar.component(.day, from: first)) au \(calendar.component(.day, from: last))"
        }
        return DonneesText.capitalized(PlanningSupport.dayShort(row.day))
    }

    // MARK: État

    /// Une forme par état : la couleur seule ne dit rien.
    @ViewBuilder
    private var state: some View {
        switch row {
        case .line(let line):
            let tone: Color = line.activity.tone.chart(palette)
            switch line.state {
            case .done: symbol("checkmark.circle.fill", tone, "Fait")
            case .running: symbol("record.circle", tone, "En cours")
            case .missed, .toConfirm:
                symbol("circle.dashed", palette.warning, "À confirmer")
                    .overlay { Text("?").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(palette.warning).accessibilityHidden(true) }
            case .skipped: symbol("circle.slash", palette.textSecondary, "Pas fait")
            case .plain: symbol("circle", tone, "Prévu")
            }
        case .away: symbol("circle.slash", palette.textSecondary, "Absent")
        case .leave: symbol("sun.max", palette.textSecondary, "Congé")
        case .holiday: symbol("flag", palette.textSecondary, "Férié")
        }
    }

    private func symbol(_ name: String, _ color: Color, _ label: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 24, height: 24)
            .accessibilityLabel(label)
    }

    // MARK: Textes

    @ViewBuilder
    private var texts: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            switch row {
            case .line(let line): lineTexts(line)
            case .away(let away):
                headline(PlanningSupport.range(start: away.shift.start, end: away.shift.end), isStruck: true)
            case .leave(let leave, _, _):
                Text(PlanningSupport.leaveKindTitle(leave.kind)).foregroundStyle(palette.textPrimary)
            case .holiday(_, let name):
                Text("\(name), férié").font(.subheadline).foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func headline(_ text: String, isStruck: Bool = false) -> some View {
        Text(text)
            .strikethrough(isStruck)
            .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
            .foregroundStyle(isStruck ? palette.textSecondary : palette.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    @ViewBuilder
    private func lineTexts(_ line: PlanningWeekLine) -> some View {
        headline(PlanningText.hours(line), isStruck: line.state == .skipped)
        if let name = name(line) { note(name) }
        if line.isDetected && line.planned != nil {
            PlanningSeenText(start: line.start, end: line.end)
        } else if let seen = line.seen {
            PlanningSeenText(start: seen.start, end: seen.end)
        } else if let real = realText(line) {
            note(real)
        }
        if let clash = data.clash(line.shiftID) {
            Label("\(PlanningText.hours(clash.minutes)) en double, \(clash.others.first?.title ?? "autre créneau")", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.warning)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote.monospacedDigit()).foregroundStyle(palette.textSecondary)
    }

    /// Avec un seul lieu de taf, son nom sur chaque ligne n'apprend rien.
    private func name(_ line: PlanningWeekLine) -> String? {
        if !line.titles.isEmpty { return PlanningWeekLines.subjects(line.titles) }
        let hasOnePlace: Bool = data.facts.places.filter { $0.type == .taf }.count <= 1
        if line.activity == .work && hasOnePlace { return nil }
        return data.facts.place(line.placeID)?.name ?? line.activity.title
    }

    /// Les heures faites quand elles ne sont pas celles du planning.
    private func realText(_ line: PlanningWeekLine) -> String? {
        guard let planned = line.planned else { return nil }
        guard let end = line.end else { return "Depuis \(Formatting.clock(line.start, calendar: calendar))" }
        if planned.start == line.start && planned.end == end { return nil }
        return "Fait de \(PlanningSupport.range(start: line.start, end: end))"
    }

    /// Fait moins prévu, sur une session finie.
    private var shiftGap: Int? {
        guard case .line(let line) = row, line.state == .done, line.activity == .work else { return nil }
        return line.gapMinutes
    }

    private var trailing: String? {
        switch row {
        case .line(let line):
            if line.isWaiting { return nil }
            if line.state == .skipped { return "Pas fait" }
            return PlanningText.hours(line.minutes)
        case .away(let away): return PlanningSupport.leaveKindTitle(away.leave.kind)
        case .leave, .holiday: return nil
        }
    }
}

extension PlanningText {
    /// « 13 h », « 4 h 15 », « 40 min ».
    static func hours(_ minutes: Int) -> String {
        let isRound: Bool = minutes > 0 && minutes % 60 == 0
        return DonneesText.glued(isRound ? "\(minutes / 60) h" : Formatting.duration(minutes: minutes))
    }

    /// Le créneau prévu reste le repère : cocher ne change pas l'heure en gras.
    static func hours(_ line: PlanningWeekLine) -> String {
        if let planned = line.planned { return PlanningSupport.range(start: planned.start, end: planned.end) }
        if let end = line.end { return PlanningSupport.range(start: line.start, end: end) }
        return "Depuis \(Formatting.clock(line.start, calendar: PlanningSupport.calendar))"
    }

    /// « Décembre », ou « Novembre 2025 » une autre année.
    static func month(_ date: Date, now: Date) -> String {
        let calendar: Calendar = PlanningSupport.calendar
        let isSameYear: Bool = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return DonneesText.capitalized(Formatting.formatter(isSameYear ? "MMMM" : "MMMM yyyy", calendar: calendar).string(from: date))
    }
}
