import SwiftData
import SwiftUI

struct EchShareImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var week: Date = Date()
    @State private var events: [EchImported] = []
    @State private var status: String? = nil

    var body: some View {
        PLTScreen(title: "Importer un planning reçu") {
            sources
            if let status = status { Text(status).font(.footnote) }
            preview
        }
    }

    private var sources: some View {
        PLTCard {
            EchPasteBar { text in
                if let text = text {
                    load(text)
                } else {
                    status = "Fichier illisible ou trop gros."
                }
            }
            DatePicker("Semaine du planning", selection: $week, displayedComponents: .date)
            NavigationLink {
                PlanningImportView(week: week)
            } label: {
                Label("Lire une photo", systemImage: "camera")
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if !events.isEmpty {
            PLTSectionHeader(title: "À vérifier avant d'ajouter")
            PLTListGroup {
                ForEach(events) { event in
                    DOMenuRow(title: "\(HorText.day(event.start)), \(HorText.span(event.start, event.end))",
                              subtitle: event.title.isEmpty ? nil : event.title) {
                        Button("Ne pas importer", role: .destructive) { events.removeAll { $0.id == event.id } }
                    }
                }
            }
            Button("Ajouter \(DonneesText.plural(events.count, "créneau", "créneaux")) de taf") { apply() }.buttonStyle(.pltPrimary)
        }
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
            : "\(DonneesText.plural(read.events.count, "créneau lu", "créneaux lus")), \(DonneesText.plural(read.skipped, "élément ignoré", "éléments ignorés"))."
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
            status = "\(DonneesText.plural(added, "créneau ajouté", "créneaux ajoutés")), \(DonneesText.plural(items.count - added, "déjà présent", "déjà présents"))."
            events = []
        } else {
            status = "L'enregistrement a échoué."
        }
    }
}
