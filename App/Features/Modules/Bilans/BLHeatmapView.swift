import SwiftUI
import SwiftData

struct BLHeatmapView: View {
    @Environment(\.palette) private var palette
    @State private var range: Int = 0
    @State private var mode: Int = 0
    /// Le jour lu sous la ville : aujourd'hui en arrivant.
    @State private var selected: Date? = Calendar.current.startOfDay(for: Date())
    /// Le mois de la ville, compté depuis celui-ci.
    @State private var month: Int = 0
    @State private var shot: CityShot? = nil
    @State private var replay: Date? = nil
    /// Vrai : les douze quartiers de l'année.
    @State private var isYear: Bool = false
    @State private var year: Int = 0
    @State private var hasOpened: Bool = false
    @State private var keptYear: Memo<YearKey, [CityDistrict]> = Memo()
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations

    private let cell: CGFloat = 14
    private let gap: CGFloat = 3
    private let monthHeight: CGFloat = 14

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts).onAppear {
                if hasOpened { return }
                hasOpened = true
                // Début janvier : les douze derniers mois, et la ville de l'année finie.
                guard BilansStats.opening(isYear: true, facts: facts, now: Date(), calendar: Calendar.current) < 0 else { return }
                range = 2
                year = -1
            }
        }
    }

    private var interval: DateInterval {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        if range == 0 { return FactPeriods.year(now, calendar: calendar) }
        let end: Date = FactPeriods.day(now, calendar: calendar).end
        if range == 2 {
            return DateInterval(start: calendar.date(byAdding: .year, value: -1, to: end) ?? now, end: end)
        }
        let year: Int = calendar.component(.year, from: now)
        let startYear: Int = calendar.component(.month, from: now) >= 9 ? year : year - 1
        let start: Date = calendar.date(from: DateComponents(year: startYear, month: 9, day: 1)) ?? now
        let stop: Date = calendar.date(byAdding: .year, value: 1, to: start) ?? end
        return DateInterval(start: start, end: stop)
    }

    private func minutes(_ c: BLCell) -> Int {
        if mode == 1 { return c.work }
        if mode == 2 { return c.study }
        return c.work + c.study
    }

    private func color(_ c: BLCell) -> Color {
        if mode == 1 { return palette.chartWork }
        if mode == 2 { return palette.chartStudy }
        return c.work >= c.study ? palette.chartWork : palette.chartStudy
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let cells: [Date: BLCell] = BilansStats.cells(facts: facts, in: interval, now: Date(), calendar: Calendar.current)
        let total: Int = cells.values.reduce(0) { $0 + minutes($1) }
        let count: Int = cells.values.filter { minutes($0) > 0 }.count
        FonctionPage(title: "Carte de l'année", hero: {
            ReponseHero(label: "Total", value: total == 0 ? "Aucune session" : Formatting.duration(minutes: total),
                        note: total == 0 ? nil : bestText(cells, count: count))
            activityPicker
        }, content: {
            if total == 0 { BLAddSessionButton() }
            PLTCard {
                Picker("Ta ville", selection: $isYear) {
                    Text("Mois").tag(false)
                    Text("Année").tag(true)
                }
                .pickerStyle(.segmented)
                if isYear { yearCity(facts) } else { monthCity(facts) }
            }
            mapCard(cells, leaves: facts.leaves)
        })
        .sheet(item: $shot) { (one: CityShot) in
            PLTShareSheet(url: one.url).presentationDetents([.medium, .large])
        }
    }

    // MARK: La ville de l'année

    private struct YearKey: Equatable {
        let facts: SlowKey
        let mode: Int
        let year: Int
    }

    @ViewBuilder
    private func yearCity(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let shown: DateInterval = FactPeriods.year(now, calendar: calendar, offset: year)
        let title: String = String(calendar.component(.year, from: shown.start))
        let districts: [CityDistrict] = keptYear(YearKey(facts: SlowKey(facts, now: now, every: 60, calendar: calendar), mode: mode, year: year)) {
            CityMonth.districts(facts: filtered(facts), year: shown, now: now, calendar: calendar)
        }
        DOPeriodNav(title: title, previousLabel: "Année d'avant", nextLabel: "Année d'après", canGoForward: year < 0) { (delta: Int) in year = min(0, year + delta) }
        CityYearView(districts: districts) { (month: Date) in
            show(month)
        }
        .id(year)
        .pltPeriodSwipe(canGoForward: year < 0) { (delta: Int) in year = min(0, year + delta) }
        if districts.contains(where: { $0.work + $0.study > 0 }) {
            Button { shot = CityPoster.file(CityYearPoster(title: title, districts: districts), title: title).map { CityShot(url: $0) } } label: {
                Label("Envoyer", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pltSecondary)
            .accessibilityLabel("Envoyer ma ville de l'année")
        }
    }

    // MARK: La ville du mois

    @ViewBuilder
    private func monthCity(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let shown: DateInterval = FactPeriods.month(Date(), calendar: calendar, offset: month)
        let blocks: [CityBlock] = CityMonth.blocks(facts: filtered(facts), month: shown, now: Date(), calendar: calendar)
        let title: String = DonneesText.capitalized(ArgentPeriod.monthTitle(shown.start, calendar: calendar))
        DOPeriodNav(title: title,
                    previousLabel: "Mois d'avant", nextLabel: "Mois d'après", canGoForward: month < 1) { (delta: Int) in go(to: month + delta) }
        CityView(blocks: blocks, selected: $selected, replay: $replay)
            .id(month)
            .pltPeriodSwipe(canGoForward: month < 1) { (delta: Int) in go(to: month + delta) }
        if let day = selected, day >= shown.start, day < shown.end { detail(day, facts: facts) }
        if blocks.contains(where: { $0.built > 0 }) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) { cityButtons(title, blocks: blocks) }
                VStack(spacing: Theme.Spacing.s) { cityButtons(title, blocks: blocks) }
            }
            .buttonStyle(.pltSecondary)
        }
    }

    @ViewBuilder
    private func cityButtons(_ title: String, blocks: [CityBlock]) -> some View {
        if !reducesMotion && !reducesAnimations {
            Button { replay = Date() } label: { Label("Rejouer", systemImage: "play.fill").lineLimit(1) }
                .disabled(replay != nil)
        }
        Button {
            shot = CityPoster.file(title: title, blocks: blocks).map { CityShot(url: $0) }
        } label: {
            Label("Envoyer", systemImage: "square.and.arrow.up").lineLimit(1)
        }
        .accessibilityLabel("Envoyer ma ville")
    }

    private func filtered(_ facts: AppFacts) -> AppFacts {
        if mode == 0 { return facts }
        let kept: ActivityType = mode == 1 ? .work : .education
        var result: AppFacts = facts
        result.sessions = facts.sessions.filter { $0.activity == kept }
        result.shifts = facts.shifts.filter { $0.activity == kept }
        return result
    }

    private func go(to wanted: Int) {
        month = min(1, wanted)
        replay = nil
        selected = month == 0 ? Calendar.current.startOfDay(for: Date()) : nil
    }

    /// Un jour touché sur la carte de l'année emmène la ville à son mois.
    private func show(_ day: Date) {
        let calendar: Calendar = Calendar.current
        let from: DateComponents = calendar.dateComponents([.year, .month], from: Date())
        let to: DateComponents = calendar.dateComponents([.year, .month], from: day)
        let delta: Int = ((to.year ?? 0) - (from.year ?? 0)) * 12 + (to.month ?? 0) - (from.month ?? 0)
        if delta <= 1 { month = delta }
        isYear = false
        replay = nil
        selected = day
    }

    private var periodPicker: some View {
        Picker("Période", selection: $range) {
            Text("Année").tag(0)
            Text("Scolaire").tag(1)
            Text("12 mois").tag(2)
        }
        .pickerStyle(.segmented)
    }

    private var activityPicker: some View {
        Picker("Activité", selection: $mode) {
            Text("Les deux").tag(0)
            Text("Taf").tag(1)
            Text("Cours").tag(2)
        }
        .pickerStyle(.segmented)
    }

    private func mapCard(_ cells: [Date: BLCell], leaves: [LeaveFact]) -> some View {
        let days: [Date] = FactPeriods.days(in: interval, calendar: Calendar.current)
        let leading: Int = BilansStats.weekdayIndex(interval.start, calendar: Calendar.current) - 1
        return PLTCard {
            periodPicker
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                weekdayLabels
                scroller(days: days, leading: leading, cells: cells, leaves: leaves)
            }
            legend
        }
    }

    private func bestText(_ cells: [Date: BLCell], count: Int) -> String {
        let days: String = DonneesText.plural(count, "jour", "jours")
        guard let best = cells.max(by: { minutes($0.value) < minutes($1.value) }) else { return days }
        let name: String = Formatting.dayTitle(best.key, calendar: Calendar.current)
        return "\(days). Meilleur : \(name), \(Formatting.duration(minutes: minutes(best.value)))"
    }

    private var weekdayLabels: some View {
        VStack(spacing: gap) {
            Color.clear.frame(width: cell, height: monthHeight)
            ForEach(0..<7, id: \.self) { index in
                Text(BilansStats.weekdayInitials[index])
                    .font(.system(size: 10))
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: cell, height: cell)
            }
        }
        .accessibilityHidden(true)
    }

    /// S'ouvre sur aujourd'hui : c'est la colonne visible à droite.
    private func scroller(days: [Date], leading: Int, cells: [Date: BLCell], leaves: [LeaveFact]) -> some View {
        let today: Date = Calendar.current.startOfDay(for: Date())
        let index: Int = days.firstIndex(of: today) ?? max(0, days.count - 1)
        let column: Int = (leading + index) / 7
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: gap) {
                    monthRow(days: days, leading: leading)
                    grid(days: days, leading: leading, cells: cells, leaves: leaves)
                }
            }
            .onAppear { proxy.scrollTo(column, anchor: .trailing) }
            .onChange(of: range) { _, _ in
                DispatchQueue.main.async { proxy.scrollTo(column, anchor: .trailing) }
            }
        }
    }

    private func monthRow(days: [Date], leading: Int) -> some View {
        let columns: Int = (leading + days.count + 6) / 7
        return HStack(spacing: gap) {
            ForEach(0..<columns, id: \.self) { column in
                Text(monthName(column: column, days: days, leading: leading))
                    .font(.system(size: 10))
                    .foregroundStyle(palette.textTertiary)
                    .fixedSize()
                    .frame(width: cell, height: monthHeight, alignment: .leading)
                    .id(column)
            }
        }
        .accessibilityHidden(true)
    }

    /// Nom du mois sur la colonne qui contient son premier jour.
    private func monthName(column: Int, days: [Date], leading: Int) -> String {
        for slot in (column * 7)..<(column * 7 + 7) {
            let index: Int = slot - leading
            if index < 0 || index >= days.count { continue }
            let c: DateComponents = Calendar.current.dateComponents([.day, .month], from: days[index])
            if c.day == 1 { return DonneesText.months[(c.month ?? 1) - 1] }
        }
        return ""
    }

    private func grid(days: [Date], leading: Int, cells: [Date: BLCell], leaves: [LeaveFact]) -> some View {
        let step: CGFloat = cell + gap
        let columns: Int = (leading + days.count + 6) / 7
        return Canvas { context, _ in
            for (i, day) in days.enumerated() {
                let slot: Int = leading + i
                let rect: CGRect = CGRect(x: CGFloat(slot / 7) * step, y: CGFloat(slot % 7) * step, width: cell, height: cell)
                let path: Path = Path(roundedRect: rect, cornerRadius: 3)
                let value: BLCell = cells[day] ?? BLCell()
                let level: Int = BilansStats.level(minutes: minutes(value))
                context.fill(path, with: .color(level == 0 ? palette.fill : color(value).opacity(0.25 * Double(level))))
                if value.doubt && level > 0 {
                    var hatch: Path = Path()
                    hatch.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                    hatch.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                    context.stroke(hatch, with: .color(palette.textPrimary), lineWidth: 1)
                }
                if leaves.contains(where: { $0.startDay <= day && $0.endDay >= day }) {
                    context.stroke(path, with: .color(palette.textSecondary), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
                if selected == day {
                    context.stroke(path, with: .color(palette.textPrimary), lineWidth: 2)
                }
            }
        }
        .frame(width: CGFloat(columns) * step, height: 7 * step)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { value in
            let index: Int = Int(value.location.x / step) * 7 + Int(value.location.y / step) - leading
            if index >= 0 && index < days.count { show(days[index]) }
        })
        .accessibilityLabel(summary(cells))
    }

    private func summary(_ cells: [Date: BLCell]) -> String {
        let total: Int = cells.values.reduce(0) { $0 + minutes($1) }
        let count: Int = cells.values.filter { minutes($0) > 0 }.count
        return "\(DonneesText.plural(count, "jour", "jours")) avec de l'activité, \(Formatting.duration(minutes: total)) au total."
    }

    private var legend: some View {
        let tone: Color = mode == 2 ? palette.chartStudy : palette.chartWork
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Text("0 h").font(.caption)
                ForEach(1...4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3).fill(tone.opacity(0.25 * Double(level))).frame(width: cell, height: cell)
                }
                Text("8 h et plus").font(.caption)
            }
            CTNote(text: "Trait : à confirmer. Pointillés : congé.")
        }
        .accessibilityElement(children: .combine)
    }

    /// « 11:44 à 15:41 », ou « 11:44, en cours ».
    private func hours(_ start: Date, _ end: Date?) -> String {
        let from: String = Formatting.clock(start, calendar: Calendar.current)
        guard let end = end else { return "\(from), en cours" }
        return "\(from) à \(Formatting.clock(end, calendar: Calendar.current))"
    }

    /// Chaque ligne du jour ouvre sa session.
    private func sessionLink(_ s: SessionFact, facts: AppFacts) -> some View {
        let minutes: Int = s.countedMinutes(base: facts.base, now: Date(), calendar: Calendar.current)
        return NavigationLink {
            SessionByID(id: s.id)
        } label: {
            PLTRow(symbol: s.activity.symbolName, tone: s.activity.tone, title: s.placeName ?? s.activity.title, subtitle: hours(s.start, s.end),
                   value: Formatting.duration(minutes: minutes), showsChevron: true, showsSeparator: false)
        }
        .buttonStyle(.pltRow)
    }

    private func detail(_ day: Date, facts: AppFacts) -> some View {
        let list: [SessionFact] = facts.sessions(in: FactPeriods.day(day, calendar: Calendar.current), now: Date())
        let planned: [ShiftFact] = facts.shifts.filter { $0.end > Date() && Calendar.current.isDate($0.start, inSameDayAs: day) }
        return VStack(alignment: .leading, spacing: 0) {
            Text(DonneesText.capitalized(Formatting.dayTitle(day, calendar: Calendar.current))).font(.headline)
            if list.isEmpty && planned.isEmpty { CTNote(text: "Rien ce jour-là.") }
            VStack(spacing: 0) {
                ForEach(list) { s in
                    sessionLink(s, facts: facts)
                }
                ForEach(planned) { (shift: ShiftFact) in
                    plannedLink(shift, day: day)
                }
            }
            // Les lignes ont déjà leur marge : elles s'alignent sur la carte.
            .padding(.horizontal, -Theme.Spacing.m)
        }
    }

    private func plannedLink(_ shift: ShiftFact, day: Date) -> some View {
        return NavigationLink {
            PlanningJourView(day: day)
        } label: {
            PLTRow(symbol: shift.activity.symbolName, tone: shift.activity.tone, title: "\(shift.activity.title) prévu", subtitle: hours(shift.start, shift.end),
                   value: (shift.start < Date() ? "encore " : "") + Formatting.duration(minutes: shift.minutesLeft(Date())), showsChevron: true, showsSeparator: false)
        }
        .buttonStyle(.pltRow)
    }
}
