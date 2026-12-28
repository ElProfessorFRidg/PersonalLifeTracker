import SwiftUI

struct CTAgeView: View {
    @Environment(\.palette) private var palette
    /// Saisie par toi, jamais déduite. 0 : pas saisie.
    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0
    @State private var isTyping: Bool = false
    @State private var draft: Date = Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()

    var body: some View {
        page
            .onChange(of: birthStamp) { _, _ in schedule() }
            .onAppear { schedule() }
    }

    @ViewBuilder
    private var page: some View {
        if birthStamp == 0 {
            PLTScreen(title: "Règles selon l'âge") {
                entry
            }
        } else {
            let change = ContratAge.nextChange(birth: birth, after: Date(), calendar: Calendar.current)
            FonctionPage(title: "Règles selon l'âge", hero: {
                ReponseHero(label: "Tes repères de travail",
                            value: "\(ContratAge.age(birth: birth, on: Date(), calendar: Calendar.current)) ans",
                            note: change.map { "Ça change le \(Formatting.dayTitle($0.date, calendar: Calendar.current)) (\($0.age) ans)" })
            }, content: {
                FactsReader { (facts: AppFacts) in
                    alerts(facts)
                }
                rules
                if change != nil { NotificationAccessBanner(isOptional: true, onGranted: { schedule() }) }
            }, settings: {
                editor
            })
        }
    }

    @ViewBuilder
    private var entry: some View {
        if isTyping {
            PLTCard {
                DatePicker("Date de naissance", selection: $draft, in: ...Date(), displayedComponents: .date)
                    .frame(minHeight: 44)
                Button("Voir mes repères") {
                    birthStamp = draft.timeIntervalSince1970
                    isTyping = false
                }
                .buttonStyle(.pltPrimary)
            }
        } else {
            CTEmpty(symbol: "birthday.cake", title: "Il me faut ta date de naissance",
                    actionTitle: "Saisir ma date") { isTyping = true }
        }
    }

    private var birth: Date { return Date(timeIntervalSince1970: birthStamp) }

    private var band: ContratAgeBand {
        return ContratAgeBand.band(age: ContratAge.age(birth: birth, on: Date(), calendar: Calendar.current))
    }

    private var rules: some View {
        PLTCard {
            Text(band.title).font(.headline)
            ForEach(band.rules, id: \.self) { Text($0).font(.subheadline) }
            CTNote(text: "À vérifier avec ton contrat. Relevé le \(ContratLaw.checkedOn).")
            CTSourceLink(source: band.source)
            CTSourceLink(source: ContratLaw.pauseSource)
        }
    }

    @ViewBuilder
    private func alerts(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let from: Date = FactPeriods.week(now, calendar: Calendar.current, offset: -1).start
        let spans: [CTWorkSpan] = ContratWork.spans(facts: facts, now: now, calendar: Calendar.current).filter { $0.start >= from }
        let list: [String] = ContratWork.ageAlerts(spans, band: band, calendar: Calendar.current)
        PLTCard {
            Text("Depuis la semaine dernière").font(.headline)
            if !spans.isEmpty { loads(ContratWork.ageLoad(spans, calendar: Calendar.current)) }
            if list.isEmpty {
                CTNote(text: spans.isEmpty ? "Aucune heure à comparer." : "Rien ne dépasse ces repères.")
            }
            ForEach(Array(list.prefix(8).enumerated()), id: \.offset) { item in
                Text(item.element).font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private func loads(_ load: ContratWork.AgeLoad) -> some View {
        limit("Plus longue journée", minutes: load.day, maximum: band.dailyMaxMinutes)
        limit("Plus grosse semaine", minutes: load.week, maximum: band.weeklyMaxMinutes)
        if let rest = load.rest, rest < 24 * 60 {
            HStack(alignment: .firstTextBaseline) {
                Text("Plus petit repos")
                Spacer(minLength: Theme.Spacing.s)
                Text("\(Formatting.duration(minutes: rest)) sur \(band.dailyRestMinutes / 60) h").monospacedDigit().foregroundStyle(palette.textSecondary)
            }
            .font(.subheadline)
        }
    }

    private func limit(_ title: String, minutes: Int, maximum: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(Formatting.duration(minutes: minutes)) sur \(maximum / 60) h").monospacedDigit().foregroundStyle(palette.textSecondary)
            }
            .font(.subheadline)
            .accessibilityHidden(true)
            PLTGauge(done: Double(minutes), target: Double(maximum), tone: minutes > maximum ? .danger : .work,
                     summary: "\(title), \(Formatting.duration(minutes: minutes)) sur \(maximum / 60) h")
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
