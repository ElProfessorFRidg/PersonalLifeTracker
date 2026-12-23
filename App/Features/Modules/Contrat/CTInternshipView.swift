import SwiftUI

struct CTInternshipView: View {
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
            // Une saisie en cours n'est pas écrasée au retour sur l'écran.
            if !isWriting { loadDraft(Date()) }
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

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: weekOffset)
        let minutes: [Date: Int] = minutesByDay(facts, week: week)
        let inWeek: [CTInternDay] = days.filter { $0.date >= week.start && $0.date < week.end }
        FonctionPage(title: "Stage ou alternance", hero: {
            ReponseHero(label: weekOffset == 0 ? "Cette semaine" : "Semaine dernière",
                        value: Formatting.duration(minutes: minutes.values.reduce(0, +)), note: noted(inWeek))
            Picker("Semaine", selection: $weekOffset) {
                Text("Cette semaine").tag(0)
                Text("La dernière").tag(-1)
            }
            .pickerStyle(.segmented)
        }, content: {
            form
            dayList(inWeek)
            validation(inWeek)
            if !inWeek.isEmpty || !minutes.isEmpty {
                ShareLink("Partager la fiche à signer",
                          item: ContratDocs.internSheet(days, minutesByDay: minutes, week: week, calendar: Calendar.current))
                    .buttonStyle(.pltText)
            }
            if !days.isEmpty {
                ShareLink("Partager tout le carnet", item: ContratDocs.internJournal(days, calendar: Calendar.current))
                    .buttonStyle(.pltText)
            }
        })
        .scrollDismissesKeyboard(.interactively)
    }

    private func noted(_ inWeek: [CTInternDay]) -> String {
        if inWeek.isEmpty { return "Aucune journée notée" }
        let toValidate: Int = inWeek.filter { !$0.validated }.count
        return "\(DonneesText.plural(inWeek.count, "jour noté", "jours notés")), \(toValidate) à faire valider"
    }

    /// Les journées notées, à relire et à corriger.
    @ViewBuilder
    private func dayList(_ list: [CTInternDay]) -> some View {
        if !list.isEmpty {
            PLTListGroup {
                ForEach(list) { day in
                    HStack(spacing: 0) {
                        PLTRow(title: DonneesText.capitalized(DonneesText.dayTitle(day.date, calendar: Calendar.current)), subtitle: summary(day),
                               showsSeparator: day.id != list.last?.id, action: {
                            draft = day
                            isWriting = true
                        })
                        CTDeleteButton(what: "cette journée") { delete(day.id) }
                    }
                }
            }
        }
    }

    private func summary(_ day: CTInternDay) -> String? {
        let parts: [String] = [day.tasks, day.skills, day.difficulties, day.learned].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private func delete(_ id: UUID) {
        days.removeAll { $0.id == id }
        CTInternshipView.store.save(days)
        if draft.id == id { loadDraft(draft.date) }
    }

    @ViewBuilder
    private func validation(_ inWeek: [CTInternDay]) -> some View {
        if !inWeek.isEmpty {
            CarteTitre("Validé par le tuteur") {
                ForEach(inWeek) { day in
                    Toggle(Formatting.dayTitle(day.date, calendar: Calendar.current), isOn: validated(day.id))
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private var form: some View {
        CTAddForm("Noter une journée", isOpen: $isWriting) {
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

    private func validated(_ id: UUID) -> Binding<Bool> {
        return Binding<Bool>(get: { days.first(where: { $0.id == id })?.validated ?? false }, set: { value in
            guard let index = days.firstIndex(where: { $0.id == id }) else { return }
            days[index].validated = value
            if draft.id == id { draft.validated = value }
            CTInternshipView.store.save(days)
        })
    }
}
