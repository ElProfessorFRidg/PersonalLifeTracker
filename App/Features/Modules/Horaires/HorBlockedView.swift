import SwiftData
import SwiftUI

/// Moments où tu ne travailles pas, et les créneaux prévus qui tombent dedans.
struct HorBlockedView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var blocks: [HorBlock] = []
    @State private var startDay: Date = Date()
    @State private var endDay: Date = Date()
    @State private var allDay: Bool = true
    @State private var startTime: Date = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var endTime: Date = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var weekday: Int = -1
    @State private var isHard: Bool = true
    @State private var reason: String = ""
    @State private var isAdding: Bool = false
    /// Période en cours de modification, nil pour une nouvelle.
    @State private var editedID: UUID? = nil
    @Environment(\.modelContext) private var context

    /// Jour à bloquer quand on vient du Planning.
    private let opened: Date?
    @State private var hasOpened: Bool = false

    init(day: Date? = nil) { opened = day }

    var body: some View {
        PLTHeroScreen(title: "Périodes bloquées") {
            DoorHanger(side: side)
            if current.isEmpty {
                ToolHeadline("Rien de bloqué")
            } else {
                PLTHeroFigure("\(current.count)", suffix: current.count > 1 ? "périodes bloquées" : "période bloquée")
            }
        } content: {
            FactsReader { facts in
                conflictList(facts)
            }
            saved
            if current.isEmpty {
                PLTStarterList(title: "Bientôt", items: Starters.blocks(now: Date(), calendar: Calendar.current)) { (item: Starter) in
                    startNew()
                    startDay = item.start
                    endDay = item.end
                    reason = item.id == "weekend" ? "" : item.title
                }
            }
        } bar: {
            DOAddButton(title: "Bloquer une période") { startNew() }
        }
        .onAppear {
            blocks = HorStores.blocks.load(defaultValue: [])
            if opened != nil && !hasOpened { startNew() }
            hasOpened = true
        }
        .sheet(isPresented: $isAdding) {
            ToolSheet(editedID == nil ? "Bloquer une période" : "Modifier la période", close: "Annuler") {
                form
                FactsReader { facts in
                    impact(facts)
                }
                if !blocksSomething { ToolNote("Ce jour de semaine n'est pas entre ces deux dates.") }
                Button(editedID == nil ? "Bloquer" : "Enregistrer") { add() }
                    .buttonStyle(.pltPrimary)
                    .disabled(!blocksSomething)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var current: [HorBlock] {
        return blocks.filter { HorBlockedRules.isCurrent($0, now: Date(), calendar: Calendar.current) }
    }

    /// La pancarte de la porte : occupé pendant un blocage, bientôt s'il y en a un devant.
    private var side: DoorHanger.Side {
        if current.isEmpty { return .free }
        return HorBlockedRules.isBlocked(current, at: Date(), calendar: Calendar.current) ? .busy : .soon
    }

    private var blocksSomething: Bool {
        return HorBlockedRules.blocksSomething(draftBlock, calendar: Calendar.current)
    }

    private var draftBlock: HorBlock {
        var block: HorBlock = HorBlock(startDay: startDay, endDay: max(startDay, endDay))
        if !allDay {
            block.startMinute = minutes(startTime)
            block.endMinute = minutes(endTime)
        }
        block.weekdays = weekday < 0 ? [] : [weekday]
        block.isHard = isHard
        block.reason = reason
        if let id = editedID { block.id = id }
        return block
    }

    private func minutes(_ date: Date) -> Int {
        let c: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    @ViewBuilder
    private func conflictList(_ facts: AppFacts) -> some View {
        let conflicts: [ShiftFact] = HorBlockedRules.conflicts(blocks, shifts: facts.shifts, now: Date(), calendar: Calendar.current)
        if !conflicts.isEmpty {
            VStack(spacing: 12) {
                PLTBanner(kind: .warning, title: "\(DonneesText.plural(conflicts.count, "créneau prévu", "créneaux prévus")) pendant un blocage",
                          message: "Rien n'est annulé dans ton planning.")
                PLTListGroup {
                    ForEach(conflicts) { shift in
                        conflictRow(shift)
                    }
                }
            }
        }
    }

    /// Rien n'est retiré tout seul : prévenir ou retirer se choisit créneau par créneau.
    private func conflictRow(_ shift: ShiftFact) -> some View {
        return DOMenuRow(title: DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current)), subtitle: HorText.span(shift.start, shift.end)) {
            if shift.activity == .work {
                ShareLink(item: DonneesText.ordinal(HorBlockedRules.draft(shift: shift, calendar: Calendar.current))) {
                    Label("Prévenir", systemImage: "square.and.arrow.up")
                }
            }
            Button("Retirer du planning", role: .destructive) {
                HorShiftWriter.remove([shift.id], context: context, undo: undoCenter)
            }
        }
    }

    private var form: some View {
        PLTCard {
            DatePicker("Du", selection: $startDay, displayedComponents: .date)
            DatePicker("Au", selection: $endDay, in: startDay..., displayedComponents: .date)
            Toggle("Journée entière", isOn: $allDay)
            if !allDay {
                DatePicker("De", selection: $startTime, displayedComponents: .hourAndMinute)
                DatePicker("À", selection: $endTime, displayedComponents: .hourAndMinute)
            }
            PLTPickerRow("Jours concernés", selection: $weekday) {
                Text("Tous").tag(-1)
                Text("Les lundis").tag(0)
                Text("Les mardis").tag(1)
                Text("Les mercredis").tag(2)
                Text("Les jeudis").tag(3)
                Text("Les vendredis").tag(4)
                Text("Les samedis").tag(5)
                Text("Les dimanches").tag(6)
            }
            Toggle("Impossible pour moi", isOn: $isHard)
            PLTTextField("Motif (facultatif)", text: $reason)
                .textFieldStyle(.plt)
            PLTHints(text: $reason, known: blocks.reversed().map { $0.reason }, common: ["Cours", "Rendez-vous", "Sport", "Famille"])
        }
    }

    @ViewBuilder
    private func impact(_ facts: AppFacts) -> some View {
        let hit: [ShiftFact] = HorBlockedRules.conflicts([draftBlock], shifts: facts.shifts, now: Date(), calendar: Calendar.current)
            .filter { $0.activity == .work }
        let total: Int = hit.reduce(0) { $0 + $1.minutes }
        PLTCard {
            Text(hit.isEmpty ? "Aucun créneau de taf touché"
                 : "\(DonneesText.plural(hit.count, "créneau touché", "créneaux touchés")), \(Formatting.duration(minutes: total)) de taf")
                .font(.headline)
            if let amount = gross(hit, facts: facts) {
                Text("≈ \(settings.privateMoney(amount)) brut en moins, sans majoration")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func gross(_ shifts: [ShiftFact], facts: AppFacts) -> Double? {
        var total: Double = 0
        for s in shifts {
            guard let contract = facts.contract(on: s.start, placeID: s.placeID, employerID: s.employerID, calendar: Calendar.current),
                  let rate = facts.hourlyGross(on: s.start, contract: contract) else { continue }
            total += Double(s.minutes) / 60 * rate
        }
        return total > 0 ? total : nil
    }

    @ViewBuilder
    private var saved: some View {
        if !blocks.isEmpty {
            PLTListGroup {
                ForEach(ordered) { block in
                    savedRow(block)
                }
            }
        }
    }

    /// Les périodes à venir d'abord, les passées à la fin.
    private var ordered: [HorBlock] {
        let past: [HorBlock] = blocks.filter { !HorBlockedRules.isCurrent($0, now: Date(), calendar: Calendar.current) }
        return current.sorted { $0.startDay < $1.startDay } + past.sorted { $0.startDay > $1.startDay }
    }

    private func savedRow(_ block: HorBlock) -> some View {
        let isCurrent: Bool = HorBlockedRules.isCurrent(block, now: Date(), calendar: Calendar.current)
        return HStack(spacing: 0) {
            PLTRow(title: title(block), subtitle: isCurrent ? detail(block) : "Passée, \(detail(block))",
                   showsSeparator: block.id != ordered.last?.id, action: { edit(block) })
            CTRowMenu(title(block)) {
                ShareLink(item: DonneesText.ordinal(HorBlockedRules.draft(for: block, calendar: Calendar.current))) {
                    Label("Prévenir", systemImage: "square.and.arrow.up")
                }
                Button("Modifier") { edit(block) }
                Button("Supprimer", role: .destructive) { remove(block) }
            }
        }
    }

    private func detail(_ block: HorBlock) -> String {
        let names: [String] = ["lundis", "mardis", "mercredis", "jeudis", "vendredis", "samedis", "dimanches"]
        var parts: [String] = [block.isHard ? "Impossible" : "À éviter"]
        if let day = block.weekdays.first, names.indices.contains(day) { parts.append("les \(names[day])") }
        if !block.reason.isEmpty { parts.append(block.reason) }
        return parts.joined(separator: ", ")
    }

    private func title(_ block: HorBlock) -> String {
        var text: String = HorText.day(block.startDay)
        if !Calendar.current.isDate(block.startDay, inSameDayAs: block.endDay) { text += " au \(HorText.day(block.endDay))" }
        if let s = block.startMinute, let e = block.endMinute {
            text += ", \(Formatting.clock(minutesFromMidnight: s)) à \(Formatting.clock(minutesFromMidnight: e))"
        }
        return text
    }

    private func startNew() {
        editedID = nil
        reason = ""
        startDay = opened ?? Date()
        endDay = startDay
        allDay = true
        weekday = -1
        isHard = true
        isAdding = true
    }

    private func edit(_ block: HorBlock) {
        editedID = block.id
        startDay = block.startDay
        endDay = block.endDay
        allDay = block.startMinute == nil || block.endMinute == nil
        if let s = block.startMinute, let e = block.endMinute {
            startTime = ScheduleTextParser.date(day: Date(), minutes: s, calendar: Calendar.current)
            endTime = ScheduleTextParser.date(day: Date(), minutes: e % 1440, calendar: Calendar.current)
        }
        weekday = block.weekdays.first ?? -1
        isHard = block.isHard
        reason = block.reason
        isAdding = true
    }

    private func add() {
        let block: HorBlock = draftBlock
        if let index = blocks.firstIndex(where: { $0.id == block.id }) {
            blocks[index] = block
        } else {
            blocks.append(block)
        }
        HorStores.blocks.save(blocks)
        isAdding = false
    }

    private func remove(_ block: HorBlock) {
        blocks.removeAll { $0.id == block.id }
        HorStores.blocks.save(blocks)
        undoCenter?.register(message: "Blocage supprimé") {
            var all: [HorBlock] = HorStores.blocks.load(defaultValue: [])
            all.append(block)
            HorStores.blocks.save(all)
            blocks = all
        }
    }
}
