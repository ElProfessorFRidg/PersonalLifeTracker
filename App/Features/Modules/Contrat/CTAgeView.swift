import SwiftUI

struct CTAgeView: View {
    /// Saisie par toi, jamais déduite. 0 : pas saisie.
    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0
    @State private var isTyping: Bool = false
    @State private var draft: Date = Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()

    var body: some View {
        PLTScreen(title: "Règles selon l'âge") {
            if birthStamp == 0 && isTyping {
                PLTCard {
                    DatePicker("Date de naissance", selection: $draft, in: ...Date(), displayedComponents: .date)
                        .frame(minHeight: 44)
                    Button("Voir mes repères") {
                        birthStamp = draft.timeIntervalSince1970
                        isTyping = false
                    }
                    .buttonStyle(.pltPrimary)
                }
            } else if birthStamp == 0 {
                CTEmpty(symbol: "birthday.cake", title: "Il me faut ta date de naissance",
                        actionTitle: "Saisir ma date") { isTyping = true }
            } else {
                rules
                FactsReader { facts in
                    alerts(facts)
                }
                editor
            }
        }
        .onChange(of: birthStamp) { _, _ in schedule() }
        .onAppear { schedule() }
    }

    private var birth: Date { return Date(timeIntervalSince1970: birthStamp) }

    private var band: ContratAgeBand {
        return ContratAgeBand.band(age: ContratAge.age(birth: birth, on: Date(), calendar: Calendar.current))
    }

    private var rules: some View {
        PLTCard {
            Text("Tes repères, \(band.title.lowercased())").font(.headline)
            ForEach(band.rules, id: \.self) { Text($0).font(.subheadline) }
            CTNote(text: "À vérifier avec ton contrat. Relevé le \(ContratLaw.checkedOn).")
            CTSourceLink(source: band.source)
            CTSourceLink(source: ContratLaw.pauseSource)
            if let change = ContratAge.nextChange(birth: birth, after: Date(), calendar: Calendar.current) {
                CTNote(text: "Ça change le \(Formatting.dayTitle(change.date, calendar: Calendar.current)) (\(change.age) ans).")
            }
        }
    }

    @ViewBuilder
    private func alerts(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let from: Date = FactPeriods.week(now, calendar: Calendar.current, offset: -1).start
        let spans: [CTWorkSpan] = ContratWork.spans(facts: facts, now: now).filter { $0.start >= from }
        let list: [String] = ContratWork.ageAlerts(spans, band: band, calendar: Calendar.current)
        PLTCard {
            Text("Depuis la semaine dernière").font(.headline)
            if list.isEmpty {
                CTNote(text: spans.isEmpty ? "Aucune heure à comparer." : "Rien ne dépasse ces repères.")
            }
            ForEach(Array(list.prefix(8).enumerated()), id: \.offset) { item in
                Text(item.element).font(.subheadline)
            }
        }
    }

    private var editor: some View {
        PLTCard {
            DatePicker("Date de naissance", selection: Binding<Date>(get: { birth }, set: { birthStamp = $0.timeIntervalSince1970 }),
                       in: ...Date(), displayedComponents: .date)
            Button("Effacer ma date", role: .destructive) { birthStamp = 0 }.frame(minHeight: 44)
        }
    }

    private func schedule() {
        var reminders: [ModuleReminder] = []
        if birthStamp != 0, let change = ContratAge.nextChange(birth: birth, after: Date(), calendar: Calendar.current),
           let date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: change.date) {
            reminders.append(ModuleReminder(key: "birthday", date: date, title: "Tes repères de travail changent",
                                            body: "Tu as \(change.age) ans : ouvre l'app pour voir ce qui change."))
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "age_rules", with: reminders) }
    }
}
