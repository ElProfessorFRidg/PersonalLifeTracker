import SwiftData
import SwiftUI

struct EchOfferView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var message: String = ""
    @State private var day: Date = Date().addingTimeInterval(86_400)
    @State private var start: Date = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var end: Date = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var understood: Bool = false
    @State private var note: String? = nil
    @State private var isReplacement: Bool = false
    @State private var confirming: Bool = false

    var body: some View {
        PLTScreen(title: "Demande de dernière minute") {
            input
            if understood {
                check
                FactsReader { facts in
                    impact(facts)
                }
            }
        }
        .onAppear { if modules.isActive("calendar_constraints") { EchCalendarReader.refresh() } }
    }

    private var input: some View {
        PLTCard {
            TextField("Colle le message reçu", text: $message, axis: .vertical)
                .lineLimit(2...6)
                .textFieldStyle(.roundedBorder)
            PasteButton(payloadType: String.self) { strings in
                message = strings.first ?? ""
                read()
            }
            Button("Lire le message") { read() }.buttonStyle(.pltPrimary)
            if let note = note { Text(note).font(.footnote) }
        }
    }

    private var check: some View {
        PLTCard {
            Text("Vérifie ce que j'ai compris").font(.headline)
            DatePicker("Jour", selection: $day, displayedComponents: .date)
            DatePicker("Début", selection: $start, displayedComponents: .hourAndMinute)
            DatePicker("Fin", selection: $end, displayedComponents: .hourAndMinute)
        }
    }

    private func read() {
        let calendar: Calendar = Calendar.current
        let offer: EchOffer = EchOfferParser.read(message, now: Date(), calendar: calendar)
        var missing: [String] = []
        if let d = offer.day { day = d } else { missing.append("le jour") }
        if let a = offer.startMinutes, let b = offer.endMinutes {
            start = ScheduleTextParser.date(day: Date(), minutes: a, calendar: calendar)
            end = ScheduleTextParser.date(day: Date(), minutes: b % 1440, calendar: calendar)
        } else {
            missing.append("les heures")
        }
        note = missing.isEmpty ? nil : "Je n'ai pas compris \(missing.joined(separator: " ni ")) : règle à la main."
        understood = true
    }

    private var slot: EchBusy {
        let calendar: Calendar = Calendar.current
        let a: DateComponents = calendar.dateComponents([.hour, .minute], from: start)
        let b: DateComponents = calendar.dateComponents([.hour, .minute], from: end)
        let from: Int = (a.hour ?? 0) * 60 + (a.minute ?? 0)
        var to: Int = (b.hour ?? 0) * 60 + (b.minute ?? 0)
        if to <= from { to += 1440 }
        return EchBusy(start: ScheduleTextParser.date(day: day, minutes: from, calendar: calendar),
                       end: ScheduleTextParser.date(day: day, minutes: to, calendar: calendar))
    }

    @ViewBuilder
    private func impact(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let offered: EchBusy = slot
        let week: DateInterval = FactPeriods.week(offered.start, calendar: calendar)
        let range: DateInterval = DateInterval(start: week.start.addingTimeInterval(-86_400), end: week.end.addingTimeInterval(86_400))
        let c: EchConstraints = EchConstraints.make(facts: facts, blocksActive: modules.isActive("blocked_periods"),
                                                    calendarActive: modules.isActive("calendar_constraints"), range: range, calendar: calendar)
        let conflict: Bool = c.all.contains { $0.start < offered.end && offered.start < $0.end }
        let soft: Bool = c.soft.contains { $0.start < offered.end && offered.start < $0.end }
        let shortRest: Bool = EchRest.isShort(start: offered.start, end: offered.end,
                                              others: c.work.filter { !calendar.isDate($0.start, inSameDayAs: offered.start) })
        let before: Int = facts.shifts(in: week, activity: .work).reduce(0) { $0 + $1.minutes }
        let minutes: Int = Int(offered.end.timeIntervalSince(offered.start)) / 60
        PLTCard {
            Text("\(Formatting.duration(minutes: minutes)) de plus : \(Formatting.duration(minutes: before + minutes)) sur la semaine.")
                .font(.headline)
            if let line = money(facts, date: offered.start, minutes: minutes) { Text(line).font(.subheadline) }
            if let contract = facts.contract(on: offered.start, calendar: calendar), contract.weeklyHours > 0,
               Double(before + minutes) > contract.weeklyHours * 60 {
                Text("Dépasse ton contrat de \(Formatting.duration(minutes: before + minutes - Int(contract.weeklyHours * 60))).").font(.subheadline)
            }
            Text(conflict ? "Conflit avec quelque chose de prévu (créneau, cours, congé, blocage ou agenda)." : "Aucun conflit connu.")
                .font(.subheadline)
            if soft { Text("Tombe sur un moment que tu préférais éviter.").font(.subheadline) }
            if shortRest { Text("Moins de \(EchRest.minimumHours) h de repos avec un autre créneau (à vérifier).").font(.subheadline) }
        }
        answers(offered, conflict: conflict, constraints: c)
    }

    private func money(_ facts: AppFacts, date: Date, minutes: Int) -> String? {
        guard let contract = facts.contract(on: date, calendar: Calendar.current),
              let rate = facts.hourlyGross(on: date, contract: contract) else { return nil }
        return "Environ \(settings.formatMoney(Double(minutes) / 60 * rate)) brut, sans majoration."
    }

    private func answers(_ offered: EchBusy, conflict: Bool, constraints: EchConstraints) -> some View {
        let calendar: Calendar = Calendar.current
        let when: String = Formatting.dayTitle(offered.start, calendar: calendar)
        // Première heure libre : après le dernier empêchement qui chevauche le créneau.
        let freeFrom: Date? = constraints.all.filter { $0.start < offered.end && offered.start < $0.end }.map { $0.end }.max()
        return PLTCard {
            ShareLink(item: EchOfferParser.accept(day: when, hours: "de \(HorText.span(offered.start, offered.end))")) {
                Label("Répondre oui", systemImage: "hand.thumbsup").frame(minHeight: 44)
            }
            ShareLink(item: EchOfferParser.refuse(day: when)) {
                Label("Refuser poliment", systemImage: "hand.thumbsdown").frame(minHeight: 44)
            }
            if let from = freeFrom, from < offered.end {
                let c: DateComponents = calendar.dateComponents([.hour, .minute], from: from)
                ShareLink(item: EchOfferParser.counter(day: when, fromMinutes: (c.hour ?? 0) * 60 + (c.minute ?? 0))) {
                    Label("Contre-proposer", systemImage: "arrow.uturn.right").frame(minHeight: 44)
                }
            }
            Toggle("C'est un remplacement", isOn: $isReplacement)
            Button("J'ai accepté : ajouter au planning") { confirming = true }
                .buttonStyle(.pltSecondary)
        }
        .confirmationDialog(conflict ? "Ce créneau chevauche autre chose. Ajouter quand même ?" : "Ajouter ce créneau prévu ?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Ajouter") { apply(offered) }
        }
    }

    private func apply(_ offered: EchBusy) {
        let item: HorPlanned = HorPlanned(start: offered.start, end: offered.end, activity: .work)
        let added: Int? = HorShiftWriter.add([item], source: "text", note: isReplacement ? "Remplacement" : "", context: context, undo: undoCenter)
        if added == 1 && isReplacement {
            var all: [EchReplacement] = EchStores.replacements.load(defaultValue: [])
            all.append(EchReplacement(date: offered.start, minutes: Int(offered.end.timeIntervalSince(offered.start)) / 60))
            EchStores.replacements.save(all)
        }
        note = added == 1 ? "Créneau ajouté au planning." : "Rien ajouté (déjà présent ou erreur)."
    }
}
