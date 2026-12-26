import SwiftData
import SwiftUI

/// Coller, ouvrir ou photographier un planning, vérifier, ajouter.
struct EchShareImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PlannedShift.start) private var known: [PlannedShift]
    /// Anciens créneaux gardés malgré le nouveau planning.
    @State private var keptOld: Set<UUID> = []
    @AppStorage("plt.planning.profileNames") private var profileNames: String = ""
    @State private var people: [String] = []
    @State private var week: Date = Date()
    /// La semaine a été choisie : elle n'est plus déduite du message.
    @State private var hasPickedWeek: Bool = false
    @State private var events: [EchImported] = []
    @State private var status: String? = nil
    /// Dernier texte lu, relu si la semaine change.
    @State private var source: String? = nil
    @State private var activity: ActivityType = .work
    @State private var sheets: [SpreadsheetSheet] = []
    @State private var showsSheets: Bool = false
    /// Fichier reçu d'une autre app, lu à l'ouverture.
    private let received: String?

    init(received: String? = nil) {
        self.received = received
    }

    var body: some View {
        PLTHeroScreen(title: "Importer un planning reçu") {
            if events.isEmpty {
                ToolHeadline(status ?? "Rien à importer pour l'instant")
            } else {
                PLTHeroFigure("\(events.count)", suffix: events.count > 1 ? "créneaux à vérifier" : "créneau à vérifier")
                if let status = status { PLTHeroCaption(status) }
            }
        } content: {
            PLTCard {
                EchPasteBar(onSheets: { (found: [SpreadsheetSheet]) in
                    sheets = found
                    showsSheets = true
                }) { text in
                    if let text = text {
                        load(text)
                    } else {
                        status = "Fichier illisible ou trop gros."
                    }
                }
                PLTDateRow("Semaine", date: $week)
                    .frame(minHeight: 44)
            }
            .onChange(of: week) { (_: Date, _: Date) in
                hasPickedWeek = true
                if let source = source { load(source) }
            }
            MessagePeoplePicker(people: people) { (name: String) in
                profileNames = (PlanningImportModel.parseNames(profileNames) + [name]).joined(separator: ", ")
                if let source = source { load(source) }
            }
            if !events.isEmpty {
                Picker("Ces créneaux sont", selection: $activity) {
                    Text("Taf").tag(ActivityType.work)
                    Text("Cours").tag(ActivityType.education)
                }
                .pickerStyle(.segmented)
                preview
                PlanningReplacementsList(changes: changes, keptOld: $keptOld)
            }
        } bar: {
            if events.isEmpty {
                NavigationLink {
                    PlanningImportView(week: week)
                } label: {
                    Label("Lire une photo", systemImage: "camera")
                }
                .buttonStyle(.pltPrimary)
            } else {
                Button("Ajouter \(DonneesText.plural(events.count, "créneau", "créneaux"))\(activity == .work ? " de taf" : " de cours")") { apply() }
                    .buttonStyle(.pltPrimary)
            }
        }
        .onAppear {
            if let text = received, source == nil { load(text) }
        }
        .navigationDestination(isPresented: $showsSheets) { PlanningImportView(week: week, sheets: sheets) }
    }

    /// Taf seulement : les cours ont leur propre emploi du temps.
    private var changes: [PlanningReplacement] {
        if activity != .work { return [] }
        let new: [DateInterval] = events.filter { $0.end > $0.start }.map { DateInterval(start: $0.start, end: $0.end) }
        return PlanningReimportRules.changes(existing: known.workSlots, new: new, now: Date(), calendar: PlanningSupport.calendar)
    }

    private var preview: some View {
        PLTListGroup {
            ForEach(events) { event in
                DOMenuRow(title: "\(DonneesText.capitalized(DonneesText.nearDay(event.start, calendar: Calendar.current))), \(HorText.span(event.start, event.end))",
                          subtitle: event.title.isEmpty ? nil : event.title) {
                    Button("Ne pas importer", role: .destructive) { skip(event) }
                }
            }
        }
    }

    private func skip(_ event: EchImported) {
        events.removeAll { $0.id == event.id }
        if events.isEmpty {
            status = nil
            source = nil
        }
    }

    private func load(_ text: String) {
        source = text
        people = []
        let calendar: Calendar = Calendar.current
        var read: EchICSReader.Result
        if text.contains("BEGIN:VCALENDAR") {
            read = EchICSReader.read(text, calendar: calendar)
        } else if PlanningChatLog.isChat(text, calendar: calendar) {
            read = message(text)
        } else {
            read = EchCSVReader.read(text, calendar: calendar, names: PlanningImportModel.parseNames(profileNames))
            // « samedi 26/12, 9h-13h » a aussi des virgules : la lecture qui trouve le plus gagne.
            let sentence: EchICSReader.Result = message(text)
            if read.people.isEmpty && sentence.events.count >= read.events.count { read = sentence } else { people = read.people }
        }
        // Deux lignes identiques ne font qu'un créneau.
        var seen: Set<String> = []
        // Un fichier de calendrier garde toute l'année : cette semaine et la suite suffisent.
        let from: Date = text.contains("BEGIN:VCALENDAR") ? PlanningRules.weekStart(for: Date(), calendar: calendar) : Date.distantPast
        events = read.events.filter { seen.insert($0.id).inserted && $0.end > from }
        activity = EchImportGuess.activity(events)
        status = events.isEmpty ? (text.isEmpty ? "Rien à lire dans ce fichier." : read.events.isEmpty ? "Aucun créneau daté trouvé" : "Tous ces créneaux sont passés")
            : "\(DonneesText.plural(events.count, "créneau lu", "créneaux lus")), \(DonneesText.plural(read.skipped, "élément ignoré", "éléments ignorés"))."
    }

    private func message(_ text: String) -> EchICSReader.Result {
        let calendar: Calendar = Calendar.current
        let parsed: PlanningMessageParser.Result = PlanningMessageParser.read(
            text, week: week, calendar: calendar, guessesWeek: !hasPickedWeek,
            names: PlanningImportModel.parseNames(profileNames),
            known: known.workSlots.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) })
        people = parsed.people
        var result: EchICSReader.Result = EchICSReader.Result()
        result.skipped = parsed.skippedLines.count
        for entry in parsed.entries {
            for r in entry.ranges {
                result.events.append(EchImported(start: ScheduleTextParser.date(day: entry.day, minutes: r.startMinutes, calendar: calendar),
                                                 end: ScheduleTextParser.date(day: entry.day, minutes: r.endMinutes, calendar: calendar),
                                                 title: ""))
            }
        }
        return result
    }

    private func apply() {
        let items: [HorPlanned] = events.map { HorPlanned(start: $0.start, end: $0.end, activity: activity, note: activity == .education ? $0.title : "") }
        let removed: [PlanningReplacement] = changes.filter { $0.isRequired || !keptOld.contains($0.id) }
        if !removed.isEmpty {
            let isDone: Bool = HorShiftWriter.replace(removing: Set(removed.map { $0.id }), adding: items, source: "text", context: context, undo: undoCenter)
            status = isDone ? "Planning mis à jour" : "L'enregistrement a échoué."
            if isDone {
                events = []
                source = nil
            }
        } else if let added = HorShiftWriter.add(items, source: "text", context: context, undo: undoCenter) {
            status = "\(DonneesText.plural(added, "créneau ajouté", "créneaux ajoutés")), \(DonneesText.plural(items.count - added, "déjà présent", "déjà présents"))."
            events = []
            source = nil
        } else {
            status = "L'enregistrement a échoué."
        }
    }
}
