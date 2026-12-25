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
            addCard
            if result.simulated.seconds > 0 { breakdown(result.simulated) }
            if isChanged || !data.scenarios.isEmpty { scenarios }
            ArgentNote("Estimation avant impôt, sans les primes mensuelles.")
        })
        .onAppear { useHabit() }
        .onChange(of: weekday) { (_: Int, _: Int) in useHabit() }
    }

    /// Ton horaire le plus fréquent ce jour-là, à l'heure ronde.
    private func useHabit() {
        guard slots.isEmpty, let day = ctx.calendar.date(byAdding: .day, value: weekday, to: weekStart),
              let habit = PlanningHabits.hours(for: day, shifts: ctx.facts.shifts, now: ctx.now, limit: 1, calendar: ctx.calendar).first else { return }
        startHour = min(23, habit.startMinutes / 60)
        hours = min(12, max(1, Int((Double(habit.lengthMinutes) / 60).rounded())))
    }

    @ViewBuilder
    private var slotList: some View {
        if !slots.isEmpty {
            PLTListGroup {
                ForEach(slots) { (slot: ArgentSimSlot) in
                    HStack(spacing: 0) {
                        PLTRow(title: ArgentSimulatorBody.dayNames[slot.weekday],
                               value: "\(slot.startHour) h à \((slot.startHour + slot.hours) % 24) h", showsSeparator: slot.id != slots.last?.id)
                        Button {
                            slots.removeAll { $0.id == slot.id }
                        } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Retirer le créneau du \(ArgentSimulatorBody.dayNames[slot.weekday].lowercased())")
                    }
                }
            }
        }
    }

    private var addCard: some View {
        PLTCard {
            PLTPickerRow("Jour", selection: $weekday) {
                ForEach(0..<7, id: \.self) { (i: Int) in
                    Text(ArgentSimulatorBody.dayNames[i]).tag(i)
                }
            }
            PLTStepperRow("Début", valueText: "\(startHour) h", value: $startHour, in: 0...23, wraps: true)
            PLTStepperRow("Durée", valueText: "\(hours) h", value: $hours, in: 1...12)
            Button("Ajouter ce créneau") {
                slots.append(ArgentSimSlot(weekday: weekday, startHour: startHour, hours: hours))
            }
            .buttonStyle(.pltPrimary)
            .disabled(slots.contains { $0.weekday == weekday && $0.startHour == startHour && $0.hours == hours })
            ArgentField(label: "Taux horaire brut", text: $rateText,
                        placeholder: ArgentFormat.rate(ctx.job.rate(on: weekStart, calendar: ctx.calendar)))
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
            ArgentField(label: "Nom du scénario", text: $name, keyboard: .default)
            Button("Enregistrer") {
                data.scenarios.append(ArgentScenario(name: name, slots: slots, rate: simulatedRate))
                name = ""
                save()
            }
            .buttonStyle(.pltSecondary)
            .disabled(name.isEmpty || (slots.isEmpty && simulatedRate == nil))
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
