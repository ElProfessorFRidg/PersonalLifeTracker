import SwiftData
import SwiftUI

/// Coller, ouvrir ou photographier un planning, vérifier, ajouter.
struct EchShareImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var week: Date = Date()
    @State private var events: [EchImported] = []
    @State private var status: String? = nil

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
                EchPasteBar { text in
                    if let text = text {
                        load(text)
                    } else {
                        status = "Fichier illisible ou trop gros."
                    }
                }
                DatePicker("Semaine du planning", selection: $week, displayedComponents: .date)
                    .frame(minHeight: 44)
            }
            if !events.isEmpty { preview }
        } bar: {
            if events.isEmpty {
                NavigationLink {
                    PlanningImportView(week: week)
                } label: {
                    Label("Lire une photo", systemImage: "camera")
                }
                .buttonStyle(.pltPrimary)
            } else {
                Button("Ajouter \(DonneesText.plural(events.count, "créneau", "créneaux")) de taf") { apply() }
                    .buttonStyle(.pltPrimary)
            }
        }
    }

    private var preview: some View {
        PLTListGroup {
            ForEach(events) { event in
                DOMenuRow(title: "\(HorText.day(event.start)), \(HorText.span(event.start, event.end))",
                          subtitle: event.title.isEmpty ? nil : event.title) {
                    Button("Ne pas importer", role: .destructive) { events.removeAll { $0.id == event.id } }
                }
            }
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
        status = read.events.isEmpty ? "Aucun créneau daté trouvé"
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
