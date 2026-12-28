import SwiftData
import SwiftUI

/// Échanges notés : le solde en grand, la liste, l'ajout en bas.
struct EchSwapView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var swaps: [EchSwap] = []
    @State private var date: Date = Date()
    @State private var person: String = ""
    @State private var direction: EchSwapDirection = .took
    @State private var length: Int = 240
    @State private var isAdding: Bool = false
    @State private var hasDue: Bool = false
    @State private var due: Date = Date().addingTimeInterval(14 * 86_400)
    @State private var planning: EchSwap? = nil
    @State private var startTime: Date = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var result: String? = nil
    @State private var edited: EchSwap? = nil

    var body: some View {
        PLTHeroScreen(title: "Carnet d'échanges") {
            balance
        } content: {
            if swaps.contains(where: { $0.status.isOpen && $0.dueDate != nil }) {
                NotificationAccessBanner(title: "Le rappel de la veille ne sonnera pas", onGranted: { persist() })
            }
            if planning != nil { planningCard }
            if let result = result { ToolNote(result) }
            list
            if swaps.isEmpty {
                FactsReader { facts in
                    PLTStarterList(title: "Échanger un créneau", items: Starters.swaps(facts: facts, now: Date(), calendar: Calendar.current)) { start(with: $0) }
                }
            }
        } bar: {
            DOAddButton(title: "Noter un échange") { isAdding = true }
        }
        .onAppear { swaps = EchStores.swaps.load(defaultValue: []) }
        .sheet(isPresented: $isAdding) {
            ToolSheet("Échange", close: "Annuler") { form }
                .scrollDismissesKeyboard(.interactively)
                .onDisappear {
                    if edited != nil { person = "" }
                    edited = nil
                }
        }
    }

    @ViewBuilder
    private var balance: some View {
        let b: EchBalance = EchSwapRules.balance(swaps)
        if swaps.isEmpty {
            SwapSlots()
            ToolHeadline("Aucun échange")
        } else if b.iOwe > 0 || b.owedToMe > 0 {
            EchScaleView(balance: b)
        } else {
            ToolHeadline("Rien à rendre")
        }
    }

    private var form: some View {
        PLTCard {
            PLTTextField("Avec qui", text: $person).textFieldStyle(.plt)
            EchNamePills(name: $person)
            DOFlowLayout {
                ForEach(EchSwapDirection.allCases) { item in
                    DOPill(title: item.title, isOn: direction == item) { direction = item }
                }
            }
            // Tes prochains créneaux : le jour et la durée se posent ensemble.
            if direction != .took { FactsReader { facts in mine(Starters.swaps(facts: facts, now: Date(), calendar: Calendar.current)) } }
            DatePicker("Date du créneau", selection: $date, displayedComponents: .date)
            PLTStepperRow("Durée", valueText: Formatting.duration(minutes: length), value: $length, in: 30...960, step: 30)
            Toggle("Échéance pour rendre", isOn: $hasDue)
            if hasDue { DatePicker("Avant le", selection: $due, displayedComponents: .date) }
            Button(edited == nil ? "Noter l'échange" : "Enregistrer") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(person.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    @ViewBuilder
    private func mine(_ slots: [Starter]) -> some View {
        if !slots.isEmpty {
            DOFlowLayout {
                ForEach(slots) { (slot: Starter) in
                    DOPill(title: "\(slot.title), \(slot.detail ?? "")",
                           isOn: Calendar.current.isDate(slot.start, inSameDayAs: date) && length == minutes(slot)) { fill(slot) }
                }
            }
            .onChange(of: date) { _, day in
                // Une date choisie à la main : la durée du créneau que t'as ce jour-là.
                if edited == nil, let slot = slots.first(where: { Calendar.current.isDate($0.start, inSameDayAs: day) }) { length = minutes(slot) }
            }
        }
    }

    private func minutes(_ slot: Starter) -> Int {
        return min(960, max(30, Int(slot.end.timeIntervalSince(slot.start)) / 60))
    }

    private func fill(_ slot: Starter) {
        date = slot.start
        length = minutes(slot)
    }

    private var planningCard: some View {
        FactsReader { facts in
            planningChoice
                .onAppear {
                    // L'heure d'habitude de ce jour-là, plutôt qu'une heure au hasard.
                    guard let day = planning?.date else { return }
                    startTime = PlanningDrafts.make(on: day, drafts: [], shifts: LivedShifts.habits(facts, now: Date(), calendar: Calendar.current), defaultPlace: nil, now: Date(), calendar: Calendar.current).start
                }
        }
    }

    private var planningChoice: some View {
        PLTCard(raised: true) {
            Text("Mettre aussi ton planning à jour ?").font(.headline)
            if planning?.direction == .took {
                DatePicker("Début du créneau", selection: $startTime, displayedComponents: .hourAndMinute)
                Button("Ajouter le créneau") { applyPlanning() }.buttonStyle(.pltSecondary)
            } else {
                Button("Retirer ce créneau") { applyPlanning() }.buttonStyle(.pltSecondary)
            }
            Button("Non merci") { planning = nil }
        }
    }

    @ViewBuilder
    private var list: some View {
        if !swaps.isEmpty {
            PLTListGroup {
                ForEach(swaps.sorted { $0.date > $1.date }) { swap in
                    DOMenuRow(title: "\(swap.person), \(DonneesText.nearDay(swap.date, calendar: Calendar.current))",
                              subtitle: detail(swap), value: Formatting.duration(minutes: swap.minutes)) {
                        Picker("Statut", selection: statusBinding(swap)) {
                            ForEach(EchSwapStatus.allCases) { Text($0.title).tag($0) }
                        }
                        ShareLink(item: EchSwapRules.message(swap, calendar: Calendar.current)) {
                            Label("Envoyer un message", systemImage: "square.and.arrow.up")
                        }
                        Button("Modifier") { edit(swap) }
                        Button("Supprimer", role: .destructive) { remove(swap) }
                    }
                }
            }
        }
    }

    private func detail(_ swap: EchSwap) -> String {
        var lines: [String] = [swap.direction.title, swap.status.title]
        if let due = swap.dueDate, swap.status.isOpen {
            lines.append("À rendre avant le \(DonneesText.dayTitle(due, calendar: Calendar.current))")
        }
        return lines.joined(separator: "\n")
    }

    private func statusBinding(_ swap: EchSwap) -> Binding<EchSwapStatus> {
        return Binding(get: { swap.status }, set: { value in
            if let i = swaps.firstIndex(where: { $0.id == swap.id }) {
                swaps[i].status = value
                persist()
            }
        })
    }

    private func start(with item: Starter) {
        fill(item)
        direction = .gave
        isAdding = true
    }

    private func edit(_ swap: EchSwap) {
        edited = swap
        person = swap.person
        direction = swap.direction
        date = swap.date
        length = swap.minutes
        hasDue = swap.dueDate != nil
        due = swap.dueDate ?? due
        isAdding = true
    }

    private func add() {
        if let old = edited, let index = swaps.firstIndex(where: { $0.id == old.id }) {
            swaps[index].person = person.trimmingCharacters(in: .whitespaces)
            swaps[index].direction = direction
            swaps[index].date = date
            swaps[index].minutes = length
            swaps[index].dueDate = hasDue ? due : nil
            persist()
            isAdding = false
            return
        }
        let swap: EchSwap = EchSwap(date: date, person: person.trimmingCharacters(in: .whitespaces), direction: direction,
                                    minutes: length, dueDate: hasDue ? due : nil)
        swaps.append(swap)
        persist()
        person = ""
        hasDue = false
        isAdding = false
        result = nil
        planning = swap.direction == .crossed ? nil : swap
    }

    private func applyPlanning() {
        guard let swap = planning else { return }
        let calendar: Calendar = Calendar.current
        if swap.direction == .took {
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: startTime)
            let start: Date = ScheduleTextParser.date(day: swap.date, minutes: (c.hour ?? 0) * 60 + (c.minute ?? 0), calendar: calendar)
            let item: HorPlanned = HorPlanned(start: start, end: start.addingTimeInterval(Double(swap.minutes) * 60), activity: .work)
            let added: Int? = HorShiftWriter.add([item], source: "manual", note: "Échange", context: context, undo: undoCenter)
            result = added == 1 ? "Créneau ajouté." : "Rien ajouté (déjà présent ou erreur)."
        } else {
            let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
            let facts: [ShiftFact] = all.map { ShiftFact(id: $0.uid, start: $0.start, end: $0.end, activity: $0.activity) }
            let ids: Set<UUID> = Set([EchSwapRules.given(swap, among: facts, calendar: calendar)?.id].compactMap { $0 })
            HorShiftWriter.remove(ids, context: context, undo: undoCenter)
            result = ids.isEmpty ? "Aucun créneau prévu ce jour-là." : "Créneau retiré."
        }
        planning = nil
    }

    private func remove(_ swap: EchSwap) {
        swaps.removeAll { $0.id == swap.id }
        persist()
        undoCenter?.register(message: "Échange supprimé") {
            var all: [EchSwap] = EchStores.swaps.load(defaultValue: [])
            all.append(swap)
            swaps = all
            persist()
        }
    }

    private func persist() {
        EchStores.swaps.save(swaps)
        let calendar: Calendar = Calendar.current
        let reminders: [ModuleReminder] = swaps.compactMap { (s: EchSwap) -> ModuleReminder? in
            guard s.status.isOpen, s.direction == .gave || s.status == .toReturn, let due = s.dueDate,
                  let date = EchSwapRules.reminderDate(due: due, calendar: calendar) else { return nil }
            return ModuleReminder(key: s.id.uuidString, date: date, title: "Échange à rendre",
                                  body: "Demain : échéance avec \(s.person).")
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "shift_swaps", with: reminders) }
    }
}
