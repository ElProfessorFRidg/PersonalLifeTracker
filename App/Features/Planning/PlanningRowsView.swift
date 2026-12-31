import SwiftUI
import SwiftData

/// Titre d'une carte du planning, avec son total à droite.
struct PlanningCardHeader: View {
    @Environment(\.palette) private var palette
    let title: String
    let detail: String
    /// Plus que le contrat.
    var isAlert: Bool = false

    var body: some View {
        // Côte à côte si tout tient, sinon l'un sous l'autre : rien n'est coupé.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                name.lineLimit(1)
                Spacer(minLength: Theme.Spacing.s)
                figure.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                name
                if !detail.isEmpty { figure }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, detail.isEmpty ? 0 : Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var name: some View {
        Text(title)
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private var figure: some View {
        Text(detail)
            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
            .foregroundStyle(isAlert ? palette.warning : palette.textSecondary)
    }
}

extension PlanningHorizonData {
    /// Le taf en cours, sinon le prochain, sinon le prochain cours.
    var headline: PlanningWeekLine? {
        let lines: [PlanningWeekLine] = weeks.flatMap { $0.lines }
        return lines.first(where: { $0.state == .running && $0.activity == .work })
            ?? PlanningHorizon.next(in: weeks, now: now)
            ?? lines.first(where: { $0.activity == .education && $0.state == .plain && $0.start > now })
    }
}

/// Le prochain taf, en très grand. En service : jusqu'à quand. Sans taf à venir : le prochain cours.
struct PlanningNextCard: View {
    let data: PlanningHorizonData
    let open: (PlanningWeekLine) -> Void
    let add: () -> Void
    /// Ce que la semaine prochaine peut recevoir d'un toucher.
    var ready: [PlanningCycleItem] = []
    var fill: () -> Void = {}
    /// Lire le planning sur une photo. Nil : la fonction est coupée.
    var scan: (() -> Void)? = nil

    private var calendar: Calendar { return PlanningSupport.calendar }

    var body: some View {
        if let line = data.headline {
            Button(action: { open(line) }) { headline(line) }
            .buttonStyle(.pltTap)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                PLTHeroFigure("Rien de prévu")
                if ready.isEmpty {
                    // Tes horaires ne sont pas encore connus : une photo va plus vite que chaque créneau à la main.
                    if let scan = scan {
                        Button(action: scan) { Label("Lire une photo du planning", systemImage: "camera.fill") }.buttonStyle(.pltPrimary)
                        Button("Ajouter un créneau", action: add).buttonStyle(.pltSecondary)
                    } else {
                        Button("Ajouter un créneau", action: add).buttonStyle(.pltPrimary)
                    }
                } else {
                    let minutes: Int = ready.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) / 60 }
                    Button("Remplir la semaine prochaine, \(PlanningText.hours(minutes))", action: fill).buttonStyle(.pltPrimary)
                    Button("Ajouter un créneau", action: add).buttonStyle(.pltSecondary)
                }
            }
        }
    }

    private func headline(_ line: PlanningWeekLine) -> some View {
        let isRunning: Bool = line.state == .running
        let shown: DateInterval? = line.planned ?? line.end.map { DateInterval(start: line.start, end: max(line.start, $0)) }
        return NextSlotHeadline(title: isRunning ? "En ce moment" : PlanningRows.nextDay(line.start, now: data.now, calendar: calendar),
                                note: isRunning ? (shown?.end == nil ? "depuis" : "depuis \(Formatting.clock(line.start, calendar: calendar))")
                                    : PlanningRows.countdown(to: line.start, now: data.now, calendar: calendar),
                                start: shown?.start ?? line.start, end: shown?.end, activity: line.activity, detail: detail(line), calendar: calendar)
    }

    /// « Épicerie du Pont, 5 h ».
    private func detail(_ line: PlanningWeekLine) -> String {
        let name: String = line.titles.isEmpty ? (data.facts.place(line.placeID)?.name ?? line.activity.title) : PlanningWeekLines.subjects(line.titles)
        let minutes: Int = line.planned.map { Int($0.duration) / 60 } ?? line.minutes
        let text: String = minutes > 0 ? "\(name), \(PlanningText.hours(minutes))" : name
        return SchoolCalendar.isHoliday(line.start, calendar: calendar) ? "\(text), férié" : text
    }
}

/// Une ligne du planning : l'état, le jour, les heures, puis « Fait » ou la durée.
struct PlanningRowView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var dayWidth: CGFloat = 54

    let row: PlanningRow
    let data: PlanningHorizonData
    /// Même jour que la ligne du dessus : la date reste lue par VoiceOver, sans s'écrire deux fois.
    var isFollowing: Bool = false
    /// « Avec Karim, Zoé ».
    var company: String? = nil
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
        if case .line(let line) = row, let id = line.sessionID {
            NavigationLink { SessionByID(id: id) } label: { label }
                .buttonStyle(.pltRow)
        } else {
            Button(action: open) { label }
                .buttonStyle(.pltTap)
        }
    }

    private var label: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Grand texte : l'état, le jour et la durée sur une ligne, les heures dessous en pleine largeur.
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: Theme.Spacing.s) {
                            state
                            dayLabel.fixedSize()
                            Spacer(minLength: Theme.Spacing.s)
                            figures
                        }
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                                state
                                dayLabel
                            }
                            figures
                        }
                    }
                    texts
                }
            } else {
                HStack(alignment: .center, spacing: Theme.Spacing.s + Theme.Spacing.xxs) {
                    state
                    dayLabel
                        .frame(width: dayWidth, alignment: .leading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    texts
                        .frame(maxWidth: .infinity, alignment: .leading)
                    figures
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var dayLabel: some View {
        Text(dayText)
            .font(.subheadline.weight(isToday ? .bold : .regular).monospacedDigit())
            .foregroundStyle(dayColor)
    }

    /// La durée, puis l'écart avec le planning.
    @ViewBuilder
    private var figures: some View {
        if let trailing = trailing {
            VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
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

    private var isToday: Bool { return calendar.isDate(row.day, inSameDayAs: data.now) }

    private var dayColor: Color {
        if isFollowing && !typeSize.isAccessibilitySize { return .clear }
        return isToday ? palette.textPrimary : palette.textSecondary
    }

    private var dayText: String {
        if case .leave(_, let first, let last) = row, first != last {
            return DonneesText.ordinal("\(calendar.component(.day, from: first)) au \(calendar.component(.day, from: last))")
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
        case .personal(let mine): symbol(mine.isBlocked ? "exclamationmark.triangle.fill" : mine.symbol, mine.isBlocked ? palette.warning : palette.accent, "Perso", size: 16)
        }
    }

    private func symbol(_ name: String, _ color: Color, _ label: String, size: CGFloat = 21) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .semibold))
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
            case .personal(let mine):
                if let end = mine.end {
                    headline(PlanningSupport.range(start: mine.start, end: end))
                    note(mine.isBlocked ? "\(mine.title), en même temps que le reste" : mine.title)
                } else {
                    Text(mine.title).font(.system(.body, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
                }
            }
        }
    }

    private func headline(_ text: String, isStruck: Bool = false) -> some View {
        Text(text)
            .strikethrough(isStruck)
            .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
            .foregroundStyle(isStruck ? palette.textSecondary : palette.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
    }

    @ViewBuilder
    private func lineTexts(_ line: PlanningWeekLine) -> some View {
        headline(PlanningText.hours(line), isStruck: line.state == .skipped)
        if let name = name(line) { note(name) }
        if let company = company { note(company) }
        if line.activity == .work, let holiday = SchoolCalendar.holidayName(line.start, calendar: calendar) {
            Label("\(holiday), férié", systemImage: "flag.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.warning)
        }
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
        case .personal(let mine): return mine.end.map { PlanningText.hours(Int($0.timeIntervalSince(mine.start)) / 60) }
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
