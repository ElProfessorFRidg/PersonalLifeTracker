import SwiftUI
import SwiftData

/// Ouvre le détail d'une session à partir de son identifiant.
struct QuoSessionLink: View {
    @Query private var sessions: [WorkSession]
    let title: String

    init(sessionID: UUID, title: String) {
        self.title = title
        _sessions = Query(filter: #Predicate<WorkSession> { $0.uid == sessionID })
    }

    var body: some View {
        if let session = sessions.first {
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                Text(title)
                    .frame(minHeight: 44)
            }
        }
    }
}

/// Module morning_brief (section 87).
struct MorningBriefView: View {
    @State private var settings: QuoBriefSettings = QuoStores.brief.load(defaultValue: QuoBriefSettings())

    var body: some View {
        PLTScreen(title: "Brief du matin") {
            FactsReader { facts in
                MorningBriefContent(facts: facts, settings: $settings)
            }
        }
    }
}

private struct MorningBriefContent: View {
    @Environment(\.palette) private var palette
    let facts: AppFacts
    @Binding var settings: QuoBriefSettings

    private var next: ModuleReminder? {
        return QuoBriefRules.reminders(facts: facts, settings: settings, now: Date(), calendar: Calendar.current).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            previewCard
            timeCard
            PLTCard {
                Toggle("Sessions à confirmer", isOn: $settings.showsPending)
                    .frame(minHeight: 44)
                Toggle("Taf prévu dans la semaine", isOn: $settings.showsWeekTotal)
                    .frame(minHeight: 44)
            }
        }
        .onChange(of: settings) { (_: QuoBriefSettings, value: QuoBriefSettings) in
            QuoStores.brief.save(value)
            Task { await QuotidienReminders.sync("morning_brief", facts: facts) }
        }
    }

    @ViewBuilder
    private var previewCard: some View {
        if let reminder = next {
            let cal: Calendar = Calendar.current
            PLTCard {
                Text("Prochain brief : \(Formatting.dayTitle(reminder.date, calendar: cal)) à \(Formatting.clock(reminder.date, calendar: cal))")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(reminder.body)
                    .font(.title3.weight(.semibold))
                Text("Le texte est écrit à l'avance avec ton planning. Ouvre l'app après un changement pour qu'il suive.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        } else {
            PLTCard {
                PLTEmptyState(symbol: "sun.max", title: "Rien de prévu ces 7 jours.",
                              message: "Ajoute tes créneaux dans le planning, et je te résume chaque journée le matin.")
                NavigationLink {
                    PlanningImportView(week: Date())
                } label: {
                    Text("Importer un planning")
                }
                .buttonStyle(.pltPrimary)
            }
        }
    }

    private var timeCard: some View {
        PLTCard {
            Toggle("Heure automatique", isOn: $settings.isAutomatic)
                .font(.headline)
                .frame(minHeight: 44)
            if settings.isAutomatic {
                Stepper("\(settings.leadMinutes) min avant ton premier créneau", value: $settings.leadMinutes, in: 15...180, step: 15)
                Stepper("Jamais avant \(Formatting.clock(minutesFromMidnight: settings.earliestMinutes))",
                        value: $settings.earliestMinutes, in: 300...600, step: 30)
            } else {
                Stepper("Tous les jours à \(Formatting.clock(minutesFromMidnight: settings.fixedMinutes))",
                        value: $settings.fixedMinutes, in: 300...720, step: 15)
            }
        }
    }
}

/// Module day_assistant (section 153).
struct DayAssistantView: View {
    /// Écart minimal en minutes avant de signaler : 60 faible, 30 normal, 15 fort.
    @AppStorage(DayAssistantView.thresholdKey) private var threshold: Int = 30
    @AppStorage(DayAssistantView.normalKey) private var normalRaw: String = ""
    @State private var dayOffset: Int = 0

    static let thresholdKey: String = "plt.day_assistant.threshold"
    static let normalKey: String = "plt.day_assistant.normal"

    static func accepted(_ raw: String) -> Set<String> {
        return Set(raw.split(separator: "\n").map { String($0) })
    }

    var body: some View {
        PLTScreen(title: "Assistant de journée") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        let cal: Calendar = Calendar.current
        let now: Date = Date()
        let day: Date = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
        let odd: [QuoDayFact] = QuoDayStory.unusual(day: day, facts: facts, thresholdMinutes: threshold, now: now, calendar: cal)
            .filter { !DayAssistantView.accepted(normalRaw).contains($0.id) }
        let story: String? = QuoDayStory.story(day: day, facts: facts, calendar: cal)
        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            dayPicker(day: day, calendar: cal)
            PLTCard {
                Text(story ?? "Rien de noté ce jour-là.")
                    .font(.title3.weight(.semibold))
                if odd.isEmpty && story != nil {
                    Text("Rien d'inhabituel.")
                        .font(.subheadline)
                }
            }
            ForEach(odd) { fact in
                factCard(fact)
            }
            sensitivityCard
        }
    }

    private func dayPicker(day: Date, calendar: Calendar) -> some View {
        HStack {
            PLTIconButton(systemName: "chevron.left", label: "Jour précédent") { dayOffset -= 1 }
            Spacer(minLength: 0)
            Text(dayOffset == 0 ? "Aujourd'hui" : QuoText.sentenceCase(Formatting.dayTitle(day, calendar: calendar)))
                .font(.headline)
            Spacer(minLength: 0)
            PLTIconButton(systemName: "chevron.right", label: "Jour suivant") { dayOffset += 1 }
                .disabled(dayOffset >= 0)
                .opacity(dayOffset >= 0 ? 0.3 : 1)
        }
    }

    private func factCard(_ fact: QuoDayFact) -> some View {
        PLTCard {
            Text(fact.title)
                .font(.headline)
            Text(fact.reason)
                .font(.subheadline)
            HStack(spacing: Theme.Spacing.l) {
                Button("C'est normal") { accept(fact.id) }
                    .frame(minHeight: 44)
                if let id = fact.sessionID {
                    QuoSessionLink(sessionID: id, title: "Corriger")
                } else {
                    NavigationLink("Revoir la semaine") {
                        WeeklyReviewView(week: Date())
                    }
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private func accept(_ id: String) {
        var kept: [String] = normalRaw.split(separator: "\n").map { String($0) }
        kept.append(id)
        normalRaw = Array(kept.suffix(200)).joined(separator: "\n")
    }

    private var sensitivityCard: some View {
        PLTCard {
            Text("Je signale à partir de")
                .font(.headline)
            Picker("Sensibilité", selection: $threshold) {
                Text("15 min").tag(15)
                Text("30 min").tag(30)
                Text("1 h").tag(60)
            }
            .pickerStyle(.segmented)
            Text("Je compare à ton planning du jour. Sans planning, à tes sessions au même endroit, dès que j'en ai \(QuoDayStory.minimumSample).")
                .font(.footnote)
        }
    }
}

/// Module end_of_day_countdown (section 82).
struct EndOfDayCountdownView: View {
    @State private var enabled: Set<Int> = QuoStores.countdownThresholds()

    var body: some View {
        PLTScreen(title: "Fin de journée") {
            FactsReader { facts in
                EndOfDayCountdownContent(facts: facts, enabled: $enabled)
            }
        }
    }
}

private struct EndOfDayCountdownContent: View {
    @Environment(\.palette) private var palette
    let facts: AppFacts
    @Binding var enabled: Set<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            TimelineView(.periodic(from: Date(), by: 30)) { timeline in
                remaining(now: timeline.date)
            }
            PLTCard {
                Text("Me prévenir")
                    .font(.headline)
                ForEach(QuoCountdownRules.thresholds, id: \.self) { (minutes: Int) in
                    Toggle(minutes == 60 ? "1 h avant" : "\(minutes) min avant", isOn: binding(minutes))
                        .frame(minHeight: 44)
                }
                Text("Seulement si je connais ta fin : planning, ou au moins \(QuoCountdownRules.habitSample) sessions pareilles le même jour de la semaine.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .onChange(of: enabled) { (_: Set<Int>, value: Set<Int>) in
            QuoStores.setCountdownThresholds(value)
            Task { await QuotidienReminders.sync("end_of_day_countdown", facts: facts) }
        }
    }

    private func binding(_ minutes: Int) -> Binding<Bool> {
        return Binding<Bool>(get: { enabled.contains(minutes) },
                             set: { (isOn: Bool) in if isOn { enabled.insert(minutes) } else { enabled.remove(minutes) } })
    }

    @ViewBuilder
    private func remaining(now: Date) -> some View {
        let cal: Calendar = Calendar.current
        if let session = facts.running {
            if let end = QuoCountdownRules.expectedEnd(for: session, facts: facts, calendar: cal) {
                let left: Int = Int((end.date.timeIntervalSince(now) / 60).rounded(.up))
                PLTCard {
                    Text(left > 0 ? "Encore \(Formatting.duration(minutes: left))" : "C'est l'heure.")
                        .font(.largeTitle.weight(.bold).monospacedDigit())
                    Text("\(end.isPlanned ? "Fin prévue" : "D'habitude tu finis") vers \(Formatting.clock(end.date, calendar: cal)).")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                PLTEmptyState(symbol: "hourglass", title: "Je ne sais pas encore quand tu finis.",
                              message: "Ajoute ce créneau dans ton planning et le compte à rebours démarre.")
            }
        } else {
            PLTEmptyState(symbol: "hourglass", title: "Aucune session en cours.",
                          message: "Le compte à rebours démarre avec ta prochaine session.")
        }
    }
}

/// Module departure_checklist (section 76).
struct DepartureChecklistView: View {
    @State private var list: QuoChecklist = QuoStores.checklist.load(defaultValue: QuoChecklist())
    @State private var picked: ActivityType? = nil

    var body: some View {
        PLTScreen(title: "Avant de partir") {
            FactsReader { facts in
                DepartureChecklistContent(facts: facts, list: $list, picked: $picked)
            }
        }
    }
}

private struct DepartureChecklistContent: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts
    @Binding var list: QuoChecklist
    @Binding var picked: ActivityType?
    @State private var newItem: String = ""

    private var nextShift: ShiftFact? {
        return facts.shifts.first(where: { $0.start > Date() && ($0.activity == .work || $0.activity == .education) })
    }

    /// Choix de l'utilisateur, sinon l'activité du prochain créneau.
    private var activity: ActivityType { return picked ?? nextShift?.activity ?? .work }

    /// Les coches valent pour le jour du prochain créneau de cette activité, sinon pour aujourd'hui.
    private var day: String {
        let next: Date = facts.nextShift(after: Date(), activity: activity)?.start ?? Date()
        return QuoText.dayKey(next, calendar: Calendar.current)
    }

    private var selection: Binding<ActivityType> {
        return Binding<ActivityType>(get: { activity }, set: { (a: ActivityType) in picked = a })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            Picker("Pour", selection: selection) {
                Text("Taf").tag(ActivityType.work)
                Text("Cours").tag(ActivityType.education)
            }
            .pickerStyle(.segmented)
            itemsCard
            addCard
            reminderCard
        }
        .onChange(of: list) { (_: QuoChecklist, value: QuoChecklist) in
            QuoStores.checklist.save(value)
            Task { await QuotidienReminders.sync("departure_checklist", facts: facts) }
        }
    }

    @ViewBuilder
    private var itemsCard: some View {
        let items: [String] = list.items(for: activity)
        if items.isEmpty {
            PLTEmptyState(symbol: "checklist", title: "Ta liste est vide.", message: "Ajoute ce que t'oublies toujours, un tap suffit.")
        } else {
            PLTCard {
                ForEach(items, id: \.self) { (item: String) in
                    itemRow(item)
                }
                if list.isComplete(activity, day: day) {
                    Text("Tout est bon, tu peux y aller.")
                        .font(.headline)
                } else {
                    Button("Tout est bon") { list.checkAll(activity, day: day) }
                        .buttonStyle(.pltPrimary)
                }
            }
        }
    }

    private func itemRow(_ item: String) -> some View {
        let isOn: Bool = list.isChecked(item, day: day)
        return HStack {
            Button { list.toggle(item, day: day) } label: {
                QuoCheckLabel(title: item, isOn: isOn)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            Button { remove(item) } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Retirer \(item)")
        }
    }

    private var addCard: some View {
        let missing: [String] = QuoChecklistRules.examples.filter { !list.items(for: activity).contains($0) }
        return PLTCard {
            HStack {
                TextField("Ajouter un objet", text: $newItem)
                    .submitLabel(.done)
                    .onSubmit { add(newItem) }
                    .frame(minHeight: 44)
                Button("Ajouter") { add(newItem) }
                    .frame(minHeight: 44)
                    .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !missing.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(missing, id: \.self) { (item: String) in
                            Button { add(item) } label: {
                                PLTChip("+ \(item)")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ajouter \(item)")
                        }
                    }
                }
            }
        }
    }

    private var reminderCard: some View {
        PLTCard {
            Toggle("Me le rappeler avant mes créneaux", isOn: $list.remindersOn)
                .frame(minHeight: 44)
            if list.remindersOn {
                Stepper("\(list.leadMinutes) min avant le début", value: $list.leadMinutes, in: 15...180, step: 15)
            }
        }
    }

    private func add(_ text: String) {
        let clean: String = text.trimmingCharacters(in: .whitespaces)
        newItem = ""
        let items: [String] = list.items(for: activity)
        if clean.isEmpty || items.contains(clean) { return }
        list.setItems(items + [clean], for: activity)
    }

    private func remove(_ item: String) {
        let kind: ActivityType = activity
        let before: [String] = list.items(for: kind)
        list.setItems(before.filter { $0 != item }, for: kind)
        undoCenter?.register(message: "\(item) retiré de la liste.") {
            list.setItems(before, for: kind)
        }
    }
}
