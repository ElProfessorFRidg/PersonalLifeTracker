import SwiftUI

struct CTInternshipView: View {
    @State private var days: [CTInternDay] = []
    @State private var draft: CTInternDay = CTInternDay(date: Date())
    @State private var weekOffset: Int = 0

    private static let store: JSONFileStore<[CTInternDay]> = JSONFileStore<[CTInternDay]>(fileName: "module_internship_log.json")

    var body: some View {
        PLTScreen(title: "Stage ou alternance") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    weekCard(facts)
                    form
                }
            }
        }
        .onAppear {
            days = CTInternshipView.store.load(defaultValue: [])
            loadDraft(Date())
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

    private func weekCard(_ facts: AppFacts) -> some View {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: weekOffset)
        let minutes: [Date: Int] = minutesByDay(facts, week: week)
        let total: Int = minutes.values.reduce(0, +)
        let inWeek: [CTInternDay] = days.filter { $0.date >= week.start && $0.date < week.end }
        let toValidate: Int = inWeek.filter { !$0.validated }.count
        return PLTCard {
            Picker("Semaine", selection: $weekOffset) {
                Text("Cette semaine").tag(0)
                Text("La dernière").tag(-1)
            }
            .pickerStyle(.segmented)
            Text(Formatting.duration(minutes: total)).font(.title2.weight(.semibold))
            CTNote(text: inWeek.isEmpty ? "Aucune note cette semaine." : "\(inWeek.count) jour(s) notés, \(toValidate) à faire valider.")
            ForEach(inWeek) { day in
                Toggle("\(Formatting.dayTitle(day.date, calendar: Calendar.current)) validé par le tuteur", isOn: validated(day.id))
            }
            ShareLink("Partager la fiche à signer",
                      item: ContratDocs.internSheet(days, minutesByDay: minutes, week: week, calendar: Calendar.current))
                .frame(minHeight: 44)
        }
    }

    private var form: some View {
        PLTCard {
            DatePicker("Jour", selection: Binding<Date>(get: { draft.date }, set: { loadDraft($0) }), displayedComponents: .date)
            TextField("Tâches faites", text: $draft.tasks, axis: .vertical).textFieldStyle(.roundedBorder)
            TextField("Compétences et outils", text: $draft.skills, axis: .vertical).textFieldStyle(.roundedBorder)
            TextField("Difficultés", text: $draft.difficulties, axis: .vertical).textFieldStyle(.roundedBorder)
            TextField("Ce que j'ai appris", text: $draft.learned, axis: .vertical).textFieldStyle(.roundedBorder)
            Button("Enregistrer la journée") { save() }.buttonStyle(.pltPrimary)
            CTNote(text: "La durée vient de tes sessions de taf. L'app ne vérifie et n'envoie rien au tuteur.")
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
