import SwiftUI

/// Module resolutions : prises d'un toucher ou d'une phrase, comptées toutes seules.
struct ResolutionsView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var data: ResolutionsData = ResolutionsData.load()
    @State private var text: String = ""
    @State private var editing: Resolution? = nil
    @FocusState private var isTyping: Bool

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts, now: Date())
        }
        .onChange(of: data) { (_: ResolutionsData, value: ResolutionsData) in value.save() }
        .sheet(item: $editing) { (one: Resolution) in
            ToolSheet("Changer") { editor(one) }
        }
    }

    private func content(_ facts: AppFacts, now: Date) -> some View {
        let past: Resolutions.Past = Resolutions.Past(facts: facts, now: now, calendar: calendar)
        let year: Int = Resolutions.year(data.items, now: now, calendar: calendar)
        return PLTHeroScreen(title: "Mes résolutions") {
            hero(past, now: now)
        } content: {
            ForEach(data.items) { (one: Resolution) in
                ResolutionCard(resolution: one, period: Resolutions.current(one, past: past, now: now, calendar: calendar),
                               bulbs: Resolutions.bulbs(one, year: year, past: past, now: now, calendar: calendar), now: now,
                               onDone: { mark(one) }, onEdit: { editing = one }, onDelete: { remove(one) })
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            entry(now: now)
            offers(facts, past: past, now: now)
        }
    }

    @ViewBuilder
    private func hero(_ past: Resolutions.Past, now: Date) -> some View {
        let first: Date = data.items.map { $0.start }.min() ?? now
        if data.items.isEmpty {
            ToolHeadline("Qu'est-ce que tu changes ?")
        } else if first > now {
            let days: Int = max(1, SchoolCalendarRules.daysBetween(now, first, calendar: calendar))
            PLTHeroFigure("\(days)", suffix: days > 1 ? "jours avant de commencer" : "jour avant de commencer")
        } else {
            let held: Int = Resolutions.standing(data, past: past, now: now, calendar: calendar)
            // « Tenue » attend la fin de la semaine : à 0 séance sur 2, rien n'est encore tenu.
            PLTHeroFigure("\(held) sur \(data.items.count)", suffix: "en course")
        }
    }

    // MARK: En prendre une

    private func entry(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Sport 2 fois par semaine", text: $text)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { say(text, now: now) }
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button { say(text, now: now) } label: {
                        Image(systemName: "plus").font(.headline).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.pltTap)
                    .accessibilityLabel("Ajouter")
                }
            }
            if data.items.filter({ $0.kind == .own }).isEmpty {
                DOSuggestions(items: ["Sport 2 fois", "Lire 3 fois", "Appeler la famille"]) { (one: String) in say(one, now: now) }
            }
        }
    }

    @ViewBuilder
    private func offers(_ facts: AppFacts, past: Resolutions.Past, now: Date) -> some View {
        let taken: Set<Resolution.Kind> = Set(data.items.map { $0.kind })
        let left: [Resolutions.Offer] = Resolutions.offers(facts: facts, past: past, now: now, calendar: calendar).filter { !taken.contains($0.kind) }
        if !left.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Comptées toutes seules")
                PLTListGroup {
                    ForEach(left) { (offer: Resolutions.Offer) in
                        let one: Resolution = Resolution(kind: offer.kind, target: offer.target, start: Resolutions.startDay(now: now, calendar: calendar))
                        PLTRow(symbol: Resolutions.symbol(offer.kind), title: Resolutions.title(one), subtitle: offer.basis,
                               value: Resolutions.rhythm(offer.kind), showsSeparator: offer.id != left.last?.id, action: { add(one) })
                    }
                }
            }
        }
    }

    private func say(_ line: String, now: Date) {
        let clean: String = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let one = Resolutions.read("résolution " + clean, now: now, calendar: calendar) else { return }
        add(one)
        text = ""
        isTyping = false
    }

    private func add(_ one: Resolution) {
        let known: Set<String> = Set(data.items.map { $0.id })
        withAnimation(.snappy) { data = Resolutions.added(one, to: data) }
        guard !known.contains(one.id), data.items.contains(where: { $0.id == one.id }) else { return }
        undoCenter?.register(message: "Résolution prise") {
            $data.undo { (all: inout ResolutionsData) in all.items.removeAll { $0.id == one.id } }
        }
    }

    private func mark(_ one: Resolution) {
        let now: Date = Date()
        withAnimation(.snappy) { data = Resolutions.marked(one.id, now: now, in: data) }
        undoCenter?.register(message: "\(one.name), noté") {
            $data.undo { (all: inout ResolutionsData) in
                guard let index = all.items.firstIndex(where: { $0.id == one.id }) else { return }
                all.items[index].marks.removeAll { $0 == now }
            }
        }
    }

    private func remove(_ one: Resolution) {
        let place: Int = data.items.firstIndex { $0.id == one.id } ?? 0
        withAnimation(.snappy) { data.items.removeAll { $0.id == one.id } }
        undoCenter?.register(message: "Résolution enlevée") {
            $data.undo { (all: inout ResolutionsData) in
                if !all.items.contains(where: { $0.id == one.id }) { all.items.insert(one, at: min(place, all.items.count)) }
            }
        }
    }

    private func editor(_ one: Resolution) -> some View {
        let live: Resolution = data.items.first { $0.id == one.id } ?? one
        return PLTCard {
            PLTStepperRow(Resolutions.title(live), valueText: "\(live.target)", value: Binding<Int>(get: { live.target }, set: { (value: Int) in
                if let index = data.items.firstIndex(where: { $0.id == one.id }) { data.items[index].target = value }
            }), in: Resolutions.range(one.kind))
        }
    }
}

/// Une résolution : où elle en est, ce que le planning lui fait, et son année en ampoules.
struct ResolutionCard: View {
    let resolution: Resolution
    let period: ResolutionPeriod
    let bulbs: [ResolutionBulb]
    let now: Date
    let onDone: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    @Environment(\.palette) private var palette
    @State private var picked: Int? = nil

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        PLTCard {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                Image(systemName: Resolutions.symbol(resolution.kind)).font(.title3).foregroundStyle(palette.accent).frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Resolutions.title(resolution)).font(.headline)
                    Text(line).font(.subheadline).foregroundStyle(palette.textSecondary).contentTransition(.numericText())
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Menu {
                    Button("Changer le nombre", systemImage: "slider.horizontal.3", action: onEdit)
                    Button("Supprimer", systemImage: "trash", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis").font(.headline).foregroundStyle(palette.textSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Options, \(Resolutions.title(resolution))")
            }
            if let text = Resolutions.warning(resolution, period) {
                Label(text, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(palette.warning)
            }
            GarlandView(bulbs: bulbs, picked: $picked)
            if resolution.kind == .own, period.state != .ahead {
                Button("C'est fait", action: onDone).buttonStyle(.pltSecondary)
            }
        }
        .sensoryFeedback(.success, trigger: resolution.marks.count)
    }

    /// Le mois touché, sinon où ça en est.
    private var line: String {
        guard let month = picked, let one = bulbs.first(where: { $0.id == month }) else { return Resolutions.status(resolution, period, now: now, calendar: calendar) }
        let name: String = DonneesText.capitalized(DonneesText.months[month - 1])
        switch one.light {
        case .ahead: return "\(name), pas encore"
        case .off: return "\(name), avant de commencer"
        case .lit, .half, .dark, .running:
            if Resolutions.isWeekly(resolution.kind) { return one.closed == 0 ? "\(name), en cours" : "\(name), \(one.held) sur \(DonneesText.plural(one.closed, "semaine", "semaines"))" }
            return "\(name), \(one.light == .lit ? "tenu" : (one.light == .dark ? "raté" : "en cours"))"
        }
    }
}
