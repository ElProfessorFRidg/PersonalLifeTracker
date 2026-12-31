import SwiftUI

// Module simulator : la semaine réelle, plus des créneaux imaginés. Rien n'est écrit dans tes données.

struct ArgentSimulatorView: View {
    var body: some View {
        ArgentScreen(title: "Simulateur") { (ctx: ArgentContext) in
            ArgentSimulatorBody(ctx: ctx)
        }
    }
}

private struct ArgentSimulatorBody: View {
    private static let dayNames: [String] = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"]

    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let ctx: ArgentContext
    @State private var data: ArgentSimulatorData = ArgentSimulatorData.load()
    @State private var slots: [ArgentSimSlot] = []
    @State private var weekday: Int = 5
    @State private var startHour: Int = 14
    @State private var hours: Int = 4
    @State private var rateText: String = ""
    @State private var name: String = ""
    @State private var weekOffset: Int = 0
    /// « Autre » : l'horaire se règle à la main.
    @State private var isCustom: Bool = false

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var simulatedRate: Double? {
        return PayCalculator.parseAmount(rateText).map { PayMath.double($0) }
    }

    private var isChanged: Bool { return !slots.isEmpty || simulatedRate != nil }

    private var weekStart: Date {
        return FactPeriods.week(ctx.now, calendar: ctx.calendar, offset: weekOffset).start
    }

    var body: some View {
        let result = ArgentSimulator.week(job: ctx.job, config: ctx.config, slots: slots, rate: simulatedRate, base: ctx.base,
                                          weekStart: weekStart, now: ctx.now, calendar: ctx.calendar)
        let gap: Int = result.simulated.netCents - result.current.netCents
        let simulatedHours: String = ArgentFormat.hours(result.simulated.seconds)
        let currentHours: String = ArgentFormat.hours(result.current.seconds)
        let gapText: String = (gap >= 0 ? "+" : "") + money.text(gap)
        let label: String = "Semaine du " + ArgentPeriod.dayText(weekStart, calendar: ctx.calendar)
        let isEmpty: Bool = !isChanged && result.current.seconds == 0
        let note: String = isChanged ? "\(simulatedHours) au lieu de \(currentHours), \(gapText) net" : "\(currentHours), net estimé"
        FonctionPage(title: "Simulateur", hero: {
            ReponseHero(label: label, value: isEmpty ? "Aucune heure" : money.about(result.simulated.netCents), note: isEmpty ? nil : note)
            Picker("Semaine", selection: $weekOffset) {
                Text("Cette semaine").tag(0)
                Text("La suivante").tag(1)
            }
            .pickerStyle(.segmented)
        }, content: {
            slotList
            addCard(result.simulated)
            if result.simulated.seconds > 0 { breakdown(result.simulated) }
            if isChanged || !data.scenarios.isEmpty { scenarios }
            ArgentNote("Estimation avant impôt, sans les primes mensuelles.")
        })
        .onAppear { startToday() }
        .onChange(of: weekOffset) { (_: Int, _: Int) in startToday() }
    }

    @ViewBuilder
    private var slotList: some View {
        if !slots.isEmpty {
            PLTListGroup {
                ForEach(slots) { (slot: ArgentSimSlot) in
                    HStack(spacing: 0) {
                        PLTRow(title: ArgentSimulatorBody.dayNames[slot.weekday],
                               value: slot.label, showsSeparator: slot.id != slots.last?.id)
                        Button {
                            withAnimation(.snappy) { slots.removeAll { $0.id == slot.id } }
                        } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Retirer le créneau du \(ArgentSimulatorBody.dayNames[slot.weekday].lowercased())")
                    }
                }
            }
        }
    }

    private var busyDays: Set<Int> {
        return ArgentSimulator.busyDays(job: ctx.job, weekStart: weekStart, now: ctx.now, calendar: ctx.calendar).union(slots.map { $0.weekday })
    }

    /// Le premier jour à venir où tu ne bosses pas, sinon aujourd'hui.
    private func startToday() {
        let days: Int = ctx.calendar.dateComponents([.day], from: weekStart, to: ctx.calendar.startOfDay(for: ctx.now)).day ?? 0
        let first: Int = min(6, max(0, days))
        let taken: Set<Int> = busyDays
        weekday = (first...6).first(where: { !taken.contains($0) }) ?? first
        isCustom = false
    }

    /// Un jour, puis un horaire : chaque horaire dit ce qu'il rapporte.
    private func addCard(_ now: ArgentEstimate) -> some View {
        let usual: [ArgentSimSlot] = ArgentSimulator.usual(weekday: weekday, weekStart: weekStart, shifts: LivedShifts.habits(ctx.facts, now: ctx.now, calendar: ctx.calendar), now: ctx.now, calendar: ctx.calendar)
        let custom: ArgentSimSlot = ArgentSimSlot(weekday: weekday, startHour: startHour, hours: hours)
        return PLTCard {
            PLTWeekStrip(start: weekStart, calendar: ctx.calendar, busy: busyDays, day: $weekday)
            DOFlowLayout {
                ForEach(usual.filter { (one: ArgentSimSlot) in !slots.contains { $0.isSameTime(as: one) } }, id: \.label) { (one: ArgentSimSlot) in
                    DOPill(title: "\(one.label), \(gain(one, over: now))") { add(one) }
                }
                if !usual.isEmpty { DOPill(title: "Autre", isOn: isCustom) { withAnimation(.snappy) { isCustom.toggle() } } }
            }
            if isCustom || usual.isEmpty {
                PLTStepperRow("Début", valueText: "\(startHour) h", value: $startHour, in: 0...23, wraps: true)
                PLTStepperRow("Durée", valueText: "\(hours) h", value: $hours, in: 1...12)
                Button("Ajouter, \(gain(custom, over: now))") { add(custom) }
                    .buttonStyle(.pltSecondary)
                    .disabled(slots.contains { $0.isSameTime(as: custom) })
            }
            ArgentField(label: "Taux horaire brut", text: $rateText,
                        placeholder: ArgentFormat.rate(ctx.job.rate(on: weekStart, calendar: ctx.calendar)))
        }
    }

    private func gain(_ slot: ArgentSimSlot, over now: ArgentEstimate) -> String {
        let with: ArgentEstimate = ArgentSimulator.week(job: ctx.job, config: ctx.config, slots: slots + [slot], rate: simulatedRate, base: ctx.base,
                                                        weekStart: weekStart, now: ctx.now, calendar: ctx.calendar).simulated
        return "+" + money.text(with.netCents - now.netCents)
    }

    private func add(_ slot: ArgentSimSlot) {
        withAnimation(.snappy) {
            slots.append(slot)
            slots.sort { ($0.weekday, $0.startMinutes) < ($1.weekday, $1.startMinutes) }
            isCustom = false
        }
    }

    private func breakdown(_ e: ArgentEstimate) -> some View {
        PLTTicket(resultLabel: "Net estimé", result: money.about(e.netCents)) {
            PLTTicketLine(label: "Brut de base", value: money.about(e.baseGrossCents))
            if e.majorationCents != 0 {
                PLTTicketLine(label: "Majorations", value: money.about(e.majorationCents))
            }
            if e.premiumGrossCents + e.premiumNetCents != 0 {
                PLTTicketLine(label: "Primes par heure ou jour", value: money.about(e.premiumGrossCents + e.premiumNetCents))
            }
        }
    }

    private var plainName: String { return "Scénario \(data.scenarios.count + 1)" }

    private var scenarios: some View {
        PLTCard {
            PLTSectionHeader(title: "Scénarios")
            ForEach(data.scenarios) { (s: ArgentScenario) in
                HStack {
                    Button {
                        slots = s.slots
                        rateText = s.rate.map { String($0).replacingOccurrences(of: ".", with: ",") } ?? ""
                    } label: {
                        Text(s.name)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    Button {
                        remove(s)
                    } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Supprimer le scénario \(s.name)")
                }
            }
            ArgentField(label: "Nom du scénario", text: $name, keyboard: .default, placeholder: plainName)
            Button("Enregistrer") {
                let typed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
                data.scenarios.append(ArgentScenario(name: typed.isEmpty ? plainName : typed, slots: slots, rate: simulatedRate))
                name = ""
                save()
            }
            .buttonStyle(.pltSecondary)
            .disabled(slots.isEmpty && simulatedRate == nil)
        }
    }

    private func remove(_ scenario: ArgentScenario) {
        data.scenarios.removeAll { $0.id == scenario.id }
        save()
        undoCenter?.register(message: "Scénario supprimé") {
            data.scenarios.append(scenario)
            save()
        }
    }

    private func save() {
        let store: JSONFileStore<ArgentSimulatorData> = ArgentStore.file("simulator")
        store.save(data)
    }
}
