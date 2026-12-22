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

    var body: some View {
        PLTHeroScreen(title: "Périodes bloquées") {
            if blocks.isEmpty {
                ToolHeadline("Rien de bloqué")
            } else {
                PLTHeroFigure("\(blocks.count)", suffix: blocks.count > 1 ? "périodes bloquées" : "période bloquée")
            }
        } content: {
            FactsReader { facts in
                conflictList(facts)
            }
            saved
        } bar: {
            DOAddButton(title: "Bloquer une période") { isAdding = true }
        }
        .onAppear { blocks = HorStores.blocks.load(defaultValue: []) }
        .sheet(isPresented: $isAdding) {
            ToolSheet("Bloquer une période", close: "Annuler") {
                form
                FactsReader { facts in
                    impact(facts)
                }
                Button("Bloquer") { add() }
                    .buttonStyle(.pltPrimary)
            }
        }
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
                        PLTRow(symbol: shift.activity.symbolName, tone: shift.activity.tone,
                               title: HorText.day(shift.start), subtitle: HorText.span(shift.start, shift.end),
                               showsSeparator: shift.id != conflicts.last?.id)
                    }
                }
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
                Text("≈ \(settings.formatMoney(amount)) brut en moins, sans majoration")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func gross(_ shifts: [ShiftFact], facts: AppFacts) -> Double? {
        var total: Double = 0
        for s in shifts {
            guard let contract = facts.contract(on: s.start, calendar: Calendar.current),
                  let rate = facts.hourlyGross(on: s.start, contract: contract) else { continue }
            total += Double(s.minutes) / 60 * rate
        }
        return total > 0 ? total : nil
    }

    @ViewBuilder
    private var saved: some View {
        if !blocks.isEmpty {
            PLTListGroup {
                ForEach(blocks.sorted { $0.startDay < $1.startDay }) { block in
                    DOMenuRow(title: title(block), subtitle: detail(block)) {
                        ShareLink(item: DonneesText.ordinal(HorBlockedRules.draft(for: block, calendar: Calendar.current))) {
                            Label("Prévenir", systemImage: "square.and.arrow.up")
                        }
                        Button("Supprimer", role: .destructive) { remove(block) }
                    }
                }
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

    private func add() {
        blocks.append(draftBlock)
        HorStores.blocks.save(blocks)
        reason = ""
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
