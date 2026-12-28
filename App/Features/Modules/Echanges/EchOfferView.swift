import SwiftData
import SwiftUI

/// Un message de l'employeur, ce qu'il change, et la réponse.
struct EchOfferView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var message: String = ""
    @State private var day: Date = Date().addingTimeInterval(86_400)
    @State private var start: Date = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var end: Date = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var understood: Bool = false
    @State private var note: String? = nil
    @State private var isReplacement: Bool = false
    @State private var confirming: Bool = false

    var body: some View {
        FactsReader { facts in
            if understood {
                answer(facts)
            } else {
                ask(facts)
            }
        }
        .onAppear { if modules.isActive("calendar_constraints") { EchCalendarReader.refresh() } }
        .scrollDismissesKeyboard(.interactively)
    }

    private func restart() {
        message = ""
        note = nil
        isReplacement = false
        understood = false
    }

    /// Avant lecture : le message est la seule chose à donner.
    private func ask(_ facts: AppFacts) -> some View {
        PLTHeroScreen(title: "Demande de dernière minute") {
            messageField
        } content: {
            EchPasteBar { text in paste(text, facts: facts) }
            if let note = note { ToolNote(note) }
        } bar: {
            Button(message.isEmpty ? "Saisir à la main" : "Lire le message") { read(facts) }.buttonStyle(.pltPrimary)
        }
    }

    private var messageField: some View {
        PLTTextField("Colle le message reçu", text: $message, axis: .vertical)
            .lineLimit(4...8)
            .textFieldStyle(.plt)
    }

    private func paste(_ text: String?, facts: AppFacts) {
        guard let text = text else {
            note = "Fichier illisible ou trop gros."
            return
        }
        message = String(text.prefix(2_000))
        read(facts)
    }

    private var check: some View {
        PLTCard {
            DatePicker("Jour", selection: $day, displayedComponents: .date)
            DatePicker("Début", selection: $start, displayedComponents: .hourAndMinute)
            DatePicker("Fin", selection: $end, displayedComponents: .hourAndMinute)
            Toggle("C'est un remplacement", isOn: $isReplacement)
        }
    }

    /// Ce que le message ne dit pas vient de tes habitudes de ce jour-là.
    private func read(_ facts: AppFacts) {
        let calendar: Calendar = Calendar.current
        let offer: EchOffer = EchOfferParser.read(message, now: Date(), calendar: calendar)
        var missing: [String] = []
        if let d = offer.day { day = d } else { missing.append("le jour") }
        if let a = offer.startMinutes, let b = offer.endMinutes {
            start = ScheduleTextParser.date(day: Date(), minutes: a, calendar: calendar)
            end = ScheduleTextParser.date(day: Date(), minutes: b % 1440, calendar: calendar)
        } else {
            let usual: PlanningDraft = PlanningDrafts.make(on: day, drafts: [], shifts: LivedShifts.habits(facts, now: Date(), calendar: calendar), defaultPlace: nil, now: Date(), calendar: calendar)
            start = usual.start
            end = usual.end
            missing.append("les heures")
        }
        note = missing.isEmpty || message.isEmpty ? nil : "Je n'ai pas compris \(missing.joined(separator: " ni "))."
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

    /// Après lecture : ce que ce créneau change, puis la réponse.
    private func answer(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let offered: EchBusy = slot
        let week: DateInterval = FactPeriods.week(offered.start, calendar: calendar)
        let range: DateInterval = DateInterval(start: week.start.addingTimeInterval(-86_400), end: week.end.addingTimeInterval(86_400))
        var c: EchConstraints = EchConstraints.make(facts: facts, active: modules.enabledIDs, range: range, calendar: calendar)
        // Une fois ajouté, le créneau ne doit pas se compter en conflit avec lui-même.
        let isPlanned: Bool = c.work.contains(offered)
        c.work.removeAll { $0 == offered }
        let conflict: Bool = c.all.contains { $0.start < offered.end && offered.start < $0.end }
        let others: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts(in: week, activity: .work).filter { $0.start != offered.start || $0.end != offered.end }
        let before: Int = others.reduce(0) { $0 + $1.minutes }
        let minutes: Int = Int(offered.end.timeIntervalSince(offered.start)) / 60
        return PLTHeroScreen(title: "Demande de dernière minute") {
            PLTHeroFigure(Formatting.duration(minutes: minutes), suffix: "de plus")
            PLTHeroCaption(isPlanned ? "Dans ton planning." : (conflict ? "Tu as déjà quelque chose à ce moment." : "Aucun conflit connu."))
        } content: {
            if let note = note { ToolNote(note) }
            warnings(offered, constraints: c)
            OfferChat(received: message.trimmingCharacters(in: .whitespacesAndNewlines), replies: replies(offered, constraints: c))
            check
            impact(facts, date: offered.start, minutes: minutes, before: before)
            messageField
            Button("Lire le message") { read(facts) }.buttonStyle(.pltText)
        } bar: {
            if isPlanned {
                Button("Nouveau message") { restart() }.buttonStyle(.pltPrimary)
            } else {
                Button("J'ai accepté : ajouter au planning") { confirming = true }
                    .buttonStyle(.pltPrimary)
                    .confirmationDialog(conflict ? "Ce créneau chevauche autre chose. Ajouter quand même ?" : "Ajouter ce créneau prévu ?",
                                        isPresented: $confirming, titleVisibility: .visible) {
                        Button("Ajouter") { apply(offered) }
                    }
                Button("Nouveau message") { restart() }.buttonStyle(.pltText)
            }
        }
    }

    @ViewBuilder
    private func warnings(_ offered: EchBusy, constraints c: EchConstraints) -> some View {
        let soft: Bool = c.soft.contains { $0.start < offered.end && offered.start < $0.end }
        let shortRest: Bool = EchRest.isShort(start: offered.start, end: offered.end,
                                              others: c.work.filter { !Calendar.current.isDate($0.start, inSameDayAs: offered.start) })
        if soft { PLTBanner(kind: .warning, title: "Tombe sur un moment que tu préférais éviter") }
        if shortRest { PLTBanner(kind: .warning, title: "Moins de \(EchRest.minimumHours) h de repos avec un autre créneau", message: "À vérifier") }
    }

    /// La semaine avec ce créneau, comparée au contrat, et ce qu'il rapporte.
    private func impact(_ facts: AppFacts, date: Date, minutes: Int, before: Int) -> some View {
        let contract: ContractFact? = facts.contract(on: date, calendar: Calendar.current)
        let quota: Int = Int((facts.weekContract(on: date, calendar: Calendar.current)?.weeklyHours ?? 0) * 60)
        let after: Int = before + minutes
        let gross: Double? = contract.flatMap { facts.hourlyGross(on: date, contract: $0) }.map { Double(minutes) / 60 * $0 }
        return PLTCard {
            Text("Ta semaine").font(.subheadline)
            ToolFigure(Formatting.duration(minutes: after), unit: quota > 0 ? "sur \(Formatting.duration(minutes: quota))" : nil)
            PLTGauge(done: Double(before), planned: Double(minutes), target: quota > 0 ? Double(quota) : nil,
                     summary: "\(Formatting.duration(minutes: before)) déjà prévues, \(Formatting.duration(minutes: minutes)) de plus")
            if quota > 0 && after > quota {
                Text("Dépasse ton contrat de \(Formatting.duration(minutes: after - quota))").font(.subheadline.weight(.semibold))
            }
            if let gross = gross {
                Text("≈ \(settings.privateMoney(gross)) brut, sans majoration").font(.subheadline)
            }
        }
    }

    /// Les réponses possibles, déjà écrites.
    private func replies(_ offered: EchBusy, constraints: EchConstraints) -> [OfferChat.Reply] {
        let calendar: Calendar = Calendar.current
        let when: String = DonneesText.dayTitle(offered.start, calendar: calendar)
        // Première heure libre : après le dernier empêchement qui chevauche le créneau.
        let freeFrom: Date? = constraints.all.filter { $0.start < offered.end && offered.start < $0.end }.map { $0.end }.max()
        var all: [OfferChat.Reply] = [OfferChat.Reply(title: "Oui", symbol: "hand.thumbsup.fill",
                                                      text: EchOfferParser.accept(day: when, hours: "de \(HorText.span(offered.start, offered.end))"))]
        if let from = freeFrom, from < offered.end {
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: from)
            all.append(OfferChat.Reply(title: "Plus tard", symbol: "arrow.uturn.right",
                                       text: EchOfferParser.counter(day: when, fromMinutes: (c.hour ?? 0) * 60 + (c.minute ?? 0))))
        }
        all.append(OfferChat.Reply(title: "Non", symbol: "hand.thumbsdown.fill", text: EchOfferParser.refuse(day: when)))
        return all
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
