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

    static func make(facts: AppFacts, active: Set<String>, range: DateInterval, calendar: Calendar) -> EchConstraints {
        let blocksActive: Bool = active.contains("blocked_periods")
        let calendarActive: Bool = active.contains("calendar_constraints")
        var result: EchConstraints = EchConstraints()
        for s in facts.shifts(in: range) {
            let busy: EchBusy = EchBusy(start: s.start, end: s.end)
            if s.activity == .work { result.work.append(busy) } else { result.hard.append(busy) }
        }
        // Les cours de l'emploi du temps comptent même sans avoir été mis au planning.
        if active.contains("school_timetable") {
            let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active,
                                                          from: range.start, days: Int(range.duration / 86_400) + 1, calendar: calendar)
            result.hard += classes.map { EchBusy(start: $0.start, end: $0.end) }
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

/// Disponibilités calculées d'une semaine, sans les changements faits à la main. Aussi lues par l'onglet Outils.
enum EchAvailabilityReader {
    static func days(offset: Int, now: Date, calendar: Calendar) -> [Date] {
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: offset, calendar: calendar)
        return PlanningRules.days(ofWeekStarting: monday, calendar: calendar)
    }

    static func statuses(facts: AppFacts, offset: Int, active: Set<String>, now: Date, calendar: Calendar) -> [[EchAvailability]] {
        let days: [Date] = EchAvailabilityReader.days(offset: offset, now: now, calendar: calendar)
        guard let first = days.first else { return [] }
        let week: DateInterval = FactPeriods.week(first, calendar: calendar)
        let range: DateInterval = DateInterval(start: week.start.addingTimeInterval(-86_400), end: week.end.addingTimeInterval(86_400))
        let c: EchConstraints = EchConstraints.make(facts: facts, active: active, range: range, calendar: calendar)
        return days.map { (day: Date) -> [EchAvailability] in
            return EchAvailabilityRules.bands.map { (band: EchBand) -> EchAvailability in
                return EchAvailabilityRules.status(day: day, band: band, busy: c.all, soft: c.soft, work: c.work, calendar: calendar)
            }
        }
    }
}

/// Coller et ouvrir un fichier, côte à côte. Rend le texte lu, nil si le fichier est illisible ou trop gros.
struct EchPasteBar: View {
    @State private var showsFiles: Bool = false
    /// Classeur Excel ou tableau d'équipe : proposé seulement là où il se lit.
    var onSheets: (([SpreadsheetSheet]) -> Void)? = nil
    let onText: (String?) -> Void

    var body: some View {
        PLTPair {
            PasteButton(payloadType: String.self) { strings in
                onText(strings.first ?? "")
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            Button("Ouvrir un fichier") { showsFiles = true }
                .buttonStyle(.pltSecondary)
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.plainText, .commaSeparatedText, .calendarEvent]
                      + (onSheets == nil ? [] : [.excelSheet, .zip])) { result in
            open(result)
        }
    }

    private func open(_ result: Swift.Result<URL, Error>) {
        guard let url = try? result.get() else { return }
        let access: Bool = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let onSheets = onSheets, let data = try? Data(contentsOf: url), data.count <= 20_000_000,
           case .sheets(let sheets) = PlanningImportFile.read(data, fileExtension: url.pathExtension) {
            onSheets(sheets)
            return
        }
        // La discussion exportée de WhatsApp.
        if url.pathExtension.lowercased() == "zip" {
            onText((try? Data(contentsOf: url, options: .mappedIfSafe)).flatMap { PlanningChatLog.exported($0, calendar: PlanningSupport.calendar) })
            return
        }
        guard let data = try? Data(contentsOf: url), data.count <= 4_000_000,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            onText(nil)
            return
        }
        onText(text)
    }
}

/// Prénoms déjà connus ailleurs (contacts, équipe, carnet) : un toucher au lieu de retaper.
struct EchNamePills: View {
    @Binding var name: String
    @State private var known: [String] = []

    var body: some View {
        VStack(spacing: 0) { PLTHints(text: $name, known: known) }
            .onAppear { load() }
    }

    private func load() {
        let contacts: [String] = CTContactsView.store.load(defaultValue: []).map { $0.name }
        let team: [String] = EchStores.team.load(defaultValue: []).map { $0.name }
        let swaps: [String] = EchStores.swaps.load(defaultValue: []).reversed().map { $0.person }
        known = EchSwapRules.names([swaps, team, contacts])
    }
}
