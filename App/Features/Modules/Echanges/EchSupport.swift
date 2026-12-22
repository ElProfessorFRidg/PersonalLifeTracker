import SwiftUI
import UniformTypeIdentifiers

enum EchStores {
    static var replacements: JSONFileStore<[EchReplacement]> { return JSONFileStore<[EchReplacement]>(fileName: "module_replacements.json") }
    static var swaps: JSONFileStore<[EchSwap]> { return JSONFileStore<[EchSwap]>(fileName: "module_shift_swaps.json") }
    static var team: JSONFileStore<[EchMember]> { return JSONFileStore<[EchMember]>(fileName: "module_team_swaps.json") }
    static var calendar: JSONFileStore<EchCalendarState> { return JSONFileStore<EchCalendarState>(fileName: "module_calendar_constraints.json") }
}

/// Tout ce qui empêche de travailler, selon les modules actifs.
struct EchConstraints {
    var work: [EchBusy] = []
    /// Cours et autres créneaux, congés, blocages durs, agenda dur.
    var hard: [EchBusy] = []
    var soft: [EchBusy] = []

    var all: [EchBusy] { return work + hard }

    static func make(facts: AppFacts, blocksActive: Bool, calendarActive: Bool, range: DateInterval, calendar: Calendar) -> EchConstraints {
        var result: EchConstraints = EchConstraints()
        for s in facts.shifts(in: range) {
            let busy: EchBusy = EchBusy(start: s.start, end: s.end)
            if s.activity == .work { result.work.append(busy) } else { result.hard.append(busy) }
        }
        for day in FactPeriods.days(in: range, calendar: calendar) {
            let onLeave: Bool = facts.leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
            if onLeave {
                let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
                result.hard.append(EchBusy(start: interval.start, end: interval.end))
            }
        }
        for block in HorStores.activeBlocks(blocksActive) {
            let found: [EchBusy] = HorBlockedRules.intervals(block, in: range, calendar: calendar).map { EchBusy(start: $0.start, end: $0.end) }
            if block.isHard { result.hard += found } else { result.soft += found }
        }
        if calendarActive {
            let state: EchCalendarState = EchStores.calendar.load(defaultValue: EchCalendarState())
            result.hard += EchCalendarRules.intervals(state, hard: true)
            result.soft += EchCalendarRules.intervals(state, hard: false)
        }
        return result
    }
}

/// Coller et ouvrir un fichier, côte à côte. Rend le texte lu, nil si le fichier est illisible ou trop gros.
struct EchPasteBar: View {
    @State private var showsFiles: Bool = false
    let onText: (String?) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            PasteButton(payloadType: String.self) { strings in
                onText(strings.first ?? "")
            }
            .buttonBorderShape(.roundedRectangle(radius: Theme.Radius.medium))
            .controlSize(.large)
            Button("Ouvrir un fichier") { showsFiles = true }
                .buttonStyle(.pltSecondary)
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.plainText, .commaSeparatedText, .calendarEvent]) { result in
            open(result)
        }
    }

    private func open(_ result: Swift.Result<URL, Error>) {
        guard let url = try? result.get() else { return }
        let access: Bool = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count <= 1_000_000,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            onText(nil)
            return
        }
        onText(text)
    }
}
