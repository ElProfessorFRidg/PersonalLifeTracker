import SwiftUI

struct CTInternshipView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var days: [CTInternDay] = []
    @State private var draft: CTInternDay = CTInternDay(date: Date())
    @State private var isWriting: Bool = false
    @State private var weekOffset: Int = 0

    private static let store: JSONFileStore<[CTInternDay]> = JSONFileStore<[CTInternDay]>(fileName: "module_internship_log.json")

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
        .onAppear {
            days = CTInternshipView.store.load(defaultValue: [])
        }
    }

    private func minutesByDay(_ facts: AppFacts, week: DateInterval) -> [Date: Int] {
        var result: [Date: Int] = [:]
        for day in FactPeriods.days(in: week, calendar: Calendar.current) {
            let interval: DateInterval = FactPeriods.day(day, calendar: Calendar.current)
            let m: Int = facts.minutes(in: interval, activity: .work, now: Date(), calendar: Calendar.current)
            if m > 0 { result[day] = m }
        }
        return result
    }

    private func page(_ facts: AppFacts) -> some View {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: weekOffset)
        let minutes: [Date: Int] = minutesByDay(facts, week: week)
        let contract: ContractFact? = InternPay.current(facts, now: Date(), calendar: Calendar.current)
        let inWeek: [CTInternDay] = days.filter { $0.date >= week.start && $0.date < week.end }
        return PLTHeroScreen(title: "Stage ou alternance") {
            ReponseHero(label: weekOffset == 0 ? "Cette semaine" : "Semaine dernière",
                        value: Formatting.duration(minutes: minutes.values.reduce(0, +)), note: noted(inWeek))
            Picker("Semaine", selection: $weekOffset) {
                Text("Cette semaine").tag(0)
                Text("La dernière").tag(-1)
            }
            .pickerStyle(.segmented)
        } content: {
            InternNotebook(lines: lines(week: week, minutes: minutes), write: { open($0) }, stamp: { stamp($0) }, erase: { delete($0) })
            if let stage = contract {
                InternPayCard(pay: InternPay.of(stage, facts: facts, now: Date(), calendar: Calendar.current), contractID: stage.id)
            }
            if !inWeek.isEmpty || !minutes.isEmpty {
                ShareLink("Partager la fiche à signer",
                          item: ContratDocs.internSheet(days, minutesByDay: minutes, week: week, calendar: Calendar.current))
                    .buttonStyle(.pltSecondary)
            }
            if !days.isEmpty {
                ShareLink("Partager tout le carnet", item: ContratDocs.internJournal(days, calendar: Calendar.current))
                    .buttonStyle(.pltText)
            }
        } bar: {
            DOAddButton(title: "Noter une journée") { open(Date()) }
        }
        .sheet(isPresented: $isWriting) {
            ToolSheet("Journée de stage", close: "Annuler") { form }.scrollDismissesKeyboard(.interactively)
        }
    }

    /// Du lundi au vendredi jusqu'à aujourd'hui, et le week-end seulement s'il s'y est passé quelque chose.
    private func lines(week: DateInterval, minutes: [Date: Int]) -> [InternNotebook.Line] {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        return FactPeriods.days(in: week, calendar: calendar).compactMap { (day: Date) -> InternNotebook.Line? in
            let note: CTInternDay? = days.first { calendar.isDate($0.date, inSameDayAs: day) }
            let done: Int = minutes[day] ?? 0
            if note == nil && done == 0 && (calendar.isDateInWeekend(day) || day > now) { return nil }
            return InternNotebook.Line(day: day, minutes: done, note: note.flatMap { summary($0) } ?? "", isValidated: note?.validated)
        }
    }

    private func open(_ day: Date) {
        loadDraft(day)
        isWriting = true
    }

    private func stamp(_ day: Date) {
        guard let index = days.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: day) }) else { return }
        days[index].validated.toggle()
        CTInternshipView.store.save(days)
    }

    private func noted(_ inWeek: [CTInternDay]) -> String {
        if inWeek.isEmpty { return "Aucune journée notée" }
        let toValidate: Int = inWeek.filter { !$0.validated }.count
        return "\(DonneesText.plural(inWeek.count, "jour noté", "jours notés")), \(toValidate) à faire valider"
    }

    private func summary(_ day: CTInternDay) -> String? {
        let parts: [String] = [day.tasks, day.skills, day.difficulties, day.learned].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private func delete(_ day: Date) {
        guard let index = days.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: day) }) else { return }
        let removed: CTInternDay = days.remove(at: index)
        CTInternshipView.store.save(days)
        undoCenter?.register(message: "Journée effacée") {
            var all: [CTInternDay] = CTInternshipView.store.load(defaultValue: [])
            all.append(removed)
            CTInternshipView.store.save(all)
            days = all
        }
    }

    private var form: some View {
        PLTCard {
            DatePicker("Jour", selection: Binding<Date>(get: { draft.date }, set: { loadDraft($0) }), displayedComponents: .date)
                .frame(minHeight: 44)
            PLTTextField("Tâches faites", text: $draft.tasks, axis: .vertical).textFieldStyle(.plt)
            PLTTextField("Compétences et outils", text: $draft.skills, axis: .vertical).textFieldStyle(.plt)
            PLTTextField("Difficultés", text: $draft.difficulties, axis: .vertical).textFieldStyle(.plt)
            PLTTextField("Ce que j'ai appris", text: $draft.learned, axis: .vertical).textFieldStyle(.plt)
            Button("Enregistrer la journée") { save() }.buttonStyle(.pltPrimary)
        }
    }

    private func loadDraft(_ date: Date) {
        if let found = days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) {
            draft = found
        } else {
            draft = CTInternDay(date: date)
        }
    }

    private func save() {
        days.removeAll { $0.id == draft.id }
        days.append(draft)
        days.sort { $0.date < $1.date }
        CTInternshipView.store.save(days)
        isWriting = false
    }
}
