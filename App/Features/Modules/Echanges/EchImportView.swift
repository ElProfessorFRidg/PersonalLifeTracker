import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct EchShareImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var week: Date = Date()
    @State private var events: [EchImported] = []
    @State private var status: String? = nil
    @State private var showsFiles: Bool = false

    var body: some View {
        PLTScreen(title: "Importer un planning reçu") {
            sources
            if let status = status { Text(status).font(.footnote) }
            preview
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.plainText, .commaSeparatedText, .calendarEvent]) { result in
            open(result)
        }
    }

    private var sources: some View {
        PLTCard {
            Text("Copie le message puis colle-le, ou ouvre un fichier texte, CSV ou agenda (.ics).").font(.subheadline)
            DatePicker("Semaine (pour un message sans dates)", selection: $week, displayedComponents: .date)
            PasteButton(payloadType: String.self) { strings in
                load(strings.first ?? "")
            }
            Button("Choisir un fichier") { showsFiles = true }.buttonStyle(.pltSecondary)
            NavigationLink {
                PlanningImportView(week: week)
            } label: {
                Text("C'est une photo du planning").frame(minHeight: 44)
            }
            Text("Le bouton Partager d'une autre app ne propose pas encore Life Tracker.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private var preview: some View {
        if !events.isEmpty {
            PLTSectionHeader(title: "À vérifier avant d'ajouter")
            ForEach(events) { event in
                PLTCard {
                    Text("\(Formatting.dayTitle(event.start, calendar: Calendar.current)), \(HorText.span(event.start, event.end))")
                        .font(.headline)
                    if !event.title.isEmpty { Text(event.title).font(.footnote) }
                    Button("Ne pas importer", role: .destructive) { events.removeAll { $0.id == event.id } }
                        .frame(minHeight: 44)
                }
            }
            Button("Ajouter \(events.count) créneau(x) de taf") { apply() }.buttonStyle(.pltPrimary)
        }
    }

    private func open(_ result: Swift.Result<URL, Error>) {
        guard let url = try? result.get() else { return }
        let access: Bool = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count <= 1_000_000,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            status = "Fichier illisible ou trop gros."
            return
        }
        load(text)
    }

    private func load(_ text: String) {
        let calendar: Calendar = Calendar.current
        var read: EchICSReader.Result
        if text.contains("BEGIN:VCALENDAR") {
            read = EchICSReader.read(text, calendar: calendar)
        } else {
            read = EchCSVReader.read(text, calendar: calendar)
            if read.events.isEmpty { read = message(text) }
        }
        events = read.events
        status = read.events.isEmpty ? "Je n'ai trouvé aucun créneau daté."
            : "\(read.events.count) créneau(x) lu(s), \(read.skipped) élément(s) ignoré(s)."
    }

    private func message(_ text: String) -> EchICSReader.Result {
        let calendar: Calendar = Calendar.current
        let parsed: PlanningMessageParser.Result = PlanningMessageParser.read(String(text.prefix(12_000)), week: week, calendar: calendar)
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
        let items: [HorPlanned] = events.map { HorPlanned(start: $0.start, end: $0.end, activity: .work) }
        if let added = HorShiftWriter.add(items, source: "text", context: context, undo: undoCenter) {
            status = "\(added) créneau(x) ajouté(s), \(items.count - added) déjà présent(s)."
            events = []
        } else {
            status = "L'enregistrement a échoué."
        }
    }
}
