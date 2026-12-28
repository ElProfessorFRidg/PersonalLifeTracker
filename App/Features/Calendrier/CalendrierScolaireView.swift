import SwiftData
import SwiftUI

/// Formats de dates courts pour les écrans du calendrier (français, fuseau du calendrier).
enum CalendrierFormat {
    static func shortDay(_ date: Date, calendar: Calendar) -> String {
        let f: DateFormatter = Formatting.formatter("EEE d MMM", calendar: calendar)
        return DonneesText.ordinal(f.string(from: date))
    }
}

/// Écran du calendrier scolaire (section 30) : jours fériés calculés, vacances par zone, pauses perso.
struct CalendrierScolaireView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.modelContext) private var context

    @State private var zoneChoice: String = "none"
    @State private var userBreaks: [SchoolBreak] = []
    @State private var year: Int = Calendar.current.component(.year, from: Date())
    @State private var editing: SchoolBreak? = nil
    @State private var loaded: Bool = false

    private var store: SchoolCalendarStore { return SchoolCalendarStore() }
    private var calendar: Calendar { return Calendar.current }

    private var zone: SchoolZone? {
        return SchoolZone(rawValue: zoneChoice)
    }

    private var isThisYear: Bool { return year == calendar.component(.year, from: Date()) }

    private var allBreaks: [SchoolBreak] {
        var result: [SchoolBreak] = store.bundledData().breaks
        result.append(contentsOf: userBreaks)
        return result
    }

    var body: some View {
        let now: Date = Date()
        let data: SchoolCalendarData = store.bundledData()
        return PLTHeroScreen(title: "Vacances et fériés") {
            hero(now: now)
        } content: {
            zoneSection
            DOPeriodNav(title: String(year), previousLabel: "Année précédente", nextLabel: "Année suivante") { (delta: Int) in
                year += delta
            }
            YearRibbonView(ribbon: ribbon(now: now))
            breaksSection(data: data)
            if !holidays.isEmpty { holidaysSection }
        }
        .onAppear { loadIfNeeded() }
        .sheet(item: $editing) { (draft: SchoolBreak) in
            SchoolBreakEditSheet(draft: draft,
                                 isExisting: userBreaks.contains(where: { $0.id == draft.id }),
                                 onSave: { (saved: SchoolBreak) in saveBreak(saved) },
                                 onDelete: { deleteBreak(draft.id) })
        }
    }

    // MARK: Données

    private func loadIfNeeded() {
        if loaded { return }
        loaded = true
        userBreaks = store.userBreaks()
        SchoolZoneSync.run(context: context)
        zoneChoice = store.zone?.rawValue ?? "none"
    }

    private func saveBreak(_ item: SchoolBreak) {
        var list: [SchoolBreak] = userBreaks
        if let index = list.firstIndex(where: { $0.id == item.id }) {
            list[index] = item
        } else {
            list.append(item)
        }
        userBreaks = list
        store.saveUserBreaks(list)
    }

    private func deleteBreak(_ id: String) {
        let before: [SchoolBreak] = userBreaks
        let list: [SchoolBreak] = before.filter { $0.id != id }
        userBreaks = list
        store.saveUserBreaks(list)
        undoCenter?.register(message: "Pause supprimée") {
            userBreaks = before
            store.saveUserBreaks(before)
        }
    }

    private func ribbon(now: Date) -> YearRibbon {
        return YearRibbon.make(year: year, breaks: SchoolCalendarRules.breaks(allBreaks, zone: zone, calendar: calendar),
                               holidays: SchoolCalendarRules.publicHolidays(year: year, calendar: calendar).map { $0.day }, now: now, calendar: calendar)
    }

    // MARK: Sections

    /// La réponse en grand : les vacances en cours, sinon le nombre de jours avant les prochaines.
    @ViewBuilder
    private func hero(now: Date) -> some View {
        if let name = SchoolCalendarRules.holiday(on: now, calendar: calendar)?.name {
            Text("Férié aujourd'hui : \(name)")
                .font(.headline)
                .foregroundStyle(palette.heroOn)
        }
        if let current = SchoolCalendarRules.breakCovering(now, in: allBreaks, zone: zone, calendar: calendar),
           let end = SchoolCalendarRules.parseDay(current.endDay, calendar: calendar) {
            Text(current.name)
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .foregroundStyle(palette.heroOn)
            PLTHeroCaption("Jusqu'au \(CalendrierFormat.shortDay(end, calendar: calendar))")
        }
        nextBreak(now: now)
    }

    private var zoneSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ta zone")
            Picker("Zone scolaire", selection: $zoneChoice) {
                Text("Aucune").tag("none")
                ForEach(SchoolZone.allCases, id: \.rawValue) { (z: SchoolZone) in
                    Text(z.rawValue).tag(z.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .onChange(of: zoneChoice) { (_: String, newValue: String) in
                // La zone trouvée toute seule passe aussi par ici, à l'ouverture.
                let picked: SchoolZone? = SchoolZone(rawValue: newValue)
                if picked != store.zone { SchoolZoneSync.choose(picked) }
            }
            .accessibilityLabel("Zone scolaire")
            if zone == nil {
                DOMention(text: "Sans zone, les vacances d'hiver et de printemps manquent.")
            }
        }
    }

    /// Pendant des vacances, déjà affichées en haut, on cherche les suivantes à partir du lendemain de leur fin.
    private func searchStart(now: Date) -> Date {
        guard let current = SchoolCalendarRules.breakCovering(now, in: allBreaks, zone: zone, calendar: calendar),
              let end = SchoolCalendarRules.parseDay(current.endDay, calendar: calendar) else { return now }
        return calendar.date(byAdding: .day, value: 1, to: end) ?? now
    }

    @ViewBuilder
    private func nextBreak(now: Date) -> some View {
        if let next = SchoolCalendarRules.nextBreak(from: searchStart(now: now), in: allBreaks, zone: zone, calendar: calendar),
           let start = SchoolCalendarRules.parseDay(next.startDay, calendar: calendar),
           let end = SchoolCalendarRules.parseDay(next.endDay, calendar: calendar) {
            // Sans zone, l'hiver et le printemps manquent : le prochain affiché serait faux.
            let hidesZone: Bool = zone == nil && allBreaks.contains(where: { (item: SchoolBreak) -> Bool in
                guard item.zone != "all", let day = SchoolCalendarRules.parseDay(item.startDay, calendar: calendar) else { return false }
                return day > now && day < start
            })
            let days: Int = SchoolCalendarRules.daysBetween(now, start, calendar: calendar)
            let range: String = DonneesText.ordinal(SchoolCalendarRules.rangeText(start: start, end: end, calendar: calendar))
            // Le mot sous le choix de la zone le dit déjà.
            if !hidesZone {
                PLTHeroCaption("Prochaines vacances")
                PLTHeroFigure("\(days)", suffix: days > 1 ? "jours" : "jour")
                PLTHeroCaption("\(next.name), \(range)")
            }
        } else {
            PLTHeroCaption("Prochaines vacances inconnues")
        }
    }

    private func breaksSection(data: SchoolCalendarData) -> some View {
        let today: String = SchoolCalendarRules.dayText(Date(), calendar: calendar)
        // Ce qui est passé ne sert plus : les textes AAAA-MM-JJ se comparent directement.
        let list: [SchoolBreak] = SchoolCalendarRules.breaks(inYear: year, in: allBreaks, zone: zone, calendar: calendar)
            .filter { !isThisYear || $0.endDay >= today }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Vacances", actionTitle: "Ajouter", action: { editing = newDraft() })
            if list.isEmpty {
                DOMention(text: "Pas de vacances connues pour \(year).")
            } else {
                PLTListGroup {
                    ForEach(Array(list.enumerated()), id: \.element.id) { (index: Int, item: SchoolBreak) in
                        breakRow(item, showsSeparator: index < list.count - 1)
                    }
                }
            }
            sourceLinks(data)
        }
    }

    /// Liens des sources officielles, le détail derrière un « i ».
    private func sourceLinks(_ data: SchoolCalendarData) -> some View {
        let found: [[String]] = DonneesText.matches("https://[^\\s,)]+", in: data.source)
        let urls: [URL] = found.compactMap { (m: [String]) -> URL? in return URL(string: m[0]) }
        return HStack(spacing: Theme.Spacing.m) {
            PLTPair(spacing: typeSize.isAccessibilitySize ? 0 : Theme.Spacing.m) { ForEach(urls, id: \.absoluteString) { (url: URL) in
                Link((url.host ?? "").replacingOccurrences(of: "www.", with: ""), destination: url)
                    .font(.footnote)
                    .lineLimit(1)
                    .accessibilityLabel("Source : \(url.host ?? "")")
                    .frame(minHeight: 44)
            } }
            Spacer(minLength: 0)
            DOInfoButton(title: "Dates des vacances", message: data.verificationNote)
        }
    }

    @ViewBuilder
    private func breakRow(_ item: SchoolBreak, showsSeparator: Bool) -> some View {
        let start: Date = SchoolCalendarRules.parseDay(item.startDay, calendar: calendar) ?? Date()
        let end: Date = SchoolCalendarRules.parseDay(item.endDay, calendar: calendar) ?? Date()
        let range: String = DonneesText.ordinal(SchoolCalendarRules.rangeText(start: start, end: end, calendar: calendar))
        let zoneText: String = item.zone == "all" ? "toutes zones" : "zone \(item.zone)"
        let status: String = item.isCustom ? ", ajouté par toi" : (item.note.isEmpty ? "" : ", \(item.note)")
        if item.isCustom {
            PLTRow(symbol: "pencil", tone: .accent, title: item.name,
                   subtitle: "\(DonneesText.capitalized(range)), \(zoneText)\(status)",
                   showsChevron: true, showsSeparator: showsSeparator,
                   action: { editing = item })
        } else {
            PLTRow(symbol: "sun.max", tone: .accent, title: item.name,
                   subtitle: "\(DonneesText.capitalized(range)), \(zoneText)\(status)",
                   showsSeparator: showsSeparator)
        }
    }

    private var holidays: [PublicHoliday] {
        let today: Date = calendar.startOfDay(for: Date())
        return SchoolCalendarRules.publicHolidays(year: year, calendar: calendar).filter { !isThisYear || $0.day >= today }
    }

    private var holidaysSection: some View {
        let list: [PublicHoliday] = holidays
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Jours fériés")
            PLTListGroup {
                ForEach(Array(list.enumerated()), id: \.element.id) { (index: Int, h: PublicHoliday) in
                    PLTRow(symbol: "flag", tone: .neutral, title: h.name,
                           value: CalendrierFormat.shortDay(h.day, calendar: calendar),
                           showsSeparator: index < list.count - 1)
                }
            }
            if list.contains(where: { $0.name.contains("Pentecôte") }) {
                DOMention(text: "Le lundi de Pentecôte peut être travaillé selon ton contrat.")
            }
        }
    }

    private func newDraft() -> SchoolBreak {
        let today: Date = calendar.startOfDay(for: Date())
        let text: String = SchoolCalendarRules.dayText(today, calendar: calendar)
        return SchoolBreak(id: "custom-\(UUID().uuidString)", name: "", zone: "all",
                           startDay: text, endDay: text, note: "", isCustom: true)
    }
}

/// Feuille d'ajout ou de modification d'une pause de l'utilisateur.
struct SchoolBreakEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let draft: SchoolBreak
    private let isExisting: Bool
    private let onSave: (SchoolBreak) -> Void
    private let onDelete: () -> Void

    @State private var name: String
    @State private var start: Date
    @State private var end: Date
    @State private var zoneValue: String
    @State private var confirmDelete: Bool = false

    init(draft: SchoolBreak, isExisting: Bool, onSave: @escaping (SchoolBreak) -> Void, onDelete: @escaping () -> Void) {
        self.draft = draft
        self.isExisting = isExisting
        self.onSave = onSave
        self.onDelete = onDelete
        let cal: Calendar = Calendar.current
        _name = State(initialValue: draft.name)
        _start = State(initialValue: SchoolCalendarRules.parseDay(draft.startDay, calendar: cal) ?? Date())
        _end = State(initialValue: SchoolCalendarRules.parseDay(draft.endDay, calendar: cal) ?? Date())
        _zoneValue = State(initialValue: draft.zone)
    }

    private var validation: SchoolCalendarRules.BreakValidation {
        return SchoolCalendarRules.validate(name: name, start: start, end: end, calendar: Calendar.current)
    }

    var body: some View {
        PlanningFormSheet(title: isExisting ? "Modifier la pause" : "Nouvelle pause", isEnabled: validation == .valid, action: { save() }) {
            PLTCard {
                PLTTextField("Nom", text: $name)
                    .textFieldStyle(.plt)
                PLTHints(text: $name, known: [], common: ["Stage", "Voyage", "Pont", "Révisions"])
                DatePicker("Premier jour", selection: $start, displayedComponents: [.date])
                    .frame(minHeight: 44)
                DatePicker("Dernier jour", selection: $end, in: start..., displayedComponents: [.date])
                    .frame(minHeight: 44)
                // Une pause à toi compte dans ta zone, quelle qu'elle soit.
                if draft.zone != "all" {
                    PLTPickerRow("Zone", selection: $zoneValue) {
                        Text("Toutes").tag("all")
                        ForEach(SchoolZone.allCases, id: \.rawValue) { (z: SchoolZone) in
                            Text(z.title).tag(z.rawValue)
                        }
                    }
                }
            }
            if validation == .emptyName {
                PLTBanner(kind: .warning, title: "Donne un nom à ta pause")
            } else if validation == .endBeforeStart {
                PLTBanner(kind: .error, title: "Le dernier jour doit être après le premier")
            }
            if isExisting {
                Button("Supprimer cette pause", role: .destructive) { confirmDelete = true }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: start) { if end < start { end = start } }
        .confirmationDialog("Supprimer cette pause ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                onDelete()
                dismiss()
            }
            Button("Annuler", role: .cancel) { }
        }
    }

    private func save() {
        let cal: Calendar = Calendar.current
        var item: SchoolBreak = draft
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.zone = zoneValue
        item.startDay = SchoolCalendarRules.dayText(start, calendar: cal)
        item.endDay = SchoolCalendarRules.dayText(end, calendar: cal)
        item.isCustom = true
        onSave(item)
        dismiss()
    }
}
