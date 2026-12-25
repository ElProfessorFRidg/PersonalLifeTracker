import SwiftUI
import SwiftData
import UIKit

/// La réponse avec les réglages de l'app : cours du jour, net, jour de paie. Aussi utilisée par la recherche des Outils.
enum AskSource {
    @MainActor
    static func answer(_ text: String, facts: AppFacts, settings: AppSettings) -> AskAnswer {
        let isHidden: Bool = UserDefaults.standard.bool(forKey: PayPreferences.Key.hideAmounts)
        let amounts: ArgentMoney = ArgentMoney(settings: settings, hidden: isHidden)
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        let payday: Date? = ArgentPayDateData.load().rules[job.employerKey].map { ArgentPayDay.next(after: now, rule: $0, calendar: calendar).date }
        return AskRules.answer(text, facts: facts.withClassDays(from: now, days: 15, calendar: calendar), now: now, calendar: calendar,
                               netRatio: PayPreferences.netRatio(defaults: UserDefaults.standard) * 100, payday: payday,
                               classes: ClassDayReader.classes(facts: facts, from: now, days: 15, calendar: calendar),
                               team: ModuleStore.isActive("team_swaps", in: UserDefaults.standard) ? EchStores.team.load(defaultValue: []) : nil,
                               wake: WakeAlarmService.store.load(defaultValue: WakeAlarmSettings()), travel: { WakeAlarmService.minutes(to: $0, facts: facts) },
                               marginMinutes: TravelSettingsStore.shared.settings.marginMinutes,
                               grades: BacRules.filled(BacGrades.load(), from: ExamModeStore().period()), exam: ExamModeStore().period(),
                               leave: LeaveIdeasReader.ask(facts: facts, now: now, calendar: calendar),
                               bigDays: ModuleStore.isActive("big_day", in: UserDefaults.standard) ? BigDaysData.load().days : [],
                               homework: ModuleStore.isActive("homework", in: UserDefaults.standard) ? Homeworks.open(HomeworkData.load()) : nil,
                               pay: { (interval: DateInterval, withPlanning: Bool) -> ArgentEstimate? in
                                   if !job.hasRate { return nil }
                                   return ArgentMonthlyPay.estimate(job: withPlanning ? job.adding(job.plannedSessions(after: now)) : job,
                                                                    config: ArgentConfig.load(facts: facts, job: job), base: facts.base,
                                                                    interval: interval, now: now, calendar: calendar)
                               },
                               money: { amounts.text(Int(($0 * 100).rounded())) })
    }
}

/// Écran `ask_assistant` : une question, une réponse calculée sur tes données.
struct AskView: View {
    private struct Exchange: Identifiable {
        let id: UUID = UUID()
        let question: String
        let answer: AskAnswer
    }

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @State private var question: String = ""
    @State private var exchanges: [Exchange] = []

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        PLTHeroScreen(title: "Demande-moi") {
            if let last = exchanges.first {
                answer(last)
            } else {
                ToolHeadline("Quelle question ?")
            }
        } content: {
            suggestions(facts)
            ForEach(Array(exchanges.dropFirst())) { (item: Exchange) in
                card(item)
            }
        } bar: {
            PLTTextField("Combien j'ai bossé en octobre ?", text: $question)
                .textFieldStyle(.plt)
                .submitLabel(.send)
                .onSubmit { ask(question, facts: facts) }
            Button("Demander") { ask(question, facts: facts) }
                .buttonStyle(.pltPrimary)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    /// La dernière réponse, en grand. Une question pas comprise reste en taille normale.
    @ViewBuilder
    private func answer(_ item: Exchange) -> some View {
        PLTHeroCaption(item.question)
        if item.answer.understood {
            ToolHeadline(item.answer.text)
        } else {
            Text(item.answer.text).font(.body)
        }
        if let basis = item.answer.basis { PLTHeroCaption(basis) }
    }

    private func card(_ item: Exchange) -> some View {
        PLTCard {
            Text(item.question)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(item.answer.text)
                .font(item.answer.understood ? .title3.weight(.semibold) : .body)
                .foregroundStyle(palette.textPrimary)
            if let basis = item.answer.basis {
                Text(basis)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func suggestions(_ facts: AppFacts) -> some View {
        let items: [String] = AskMoment.suggestions(isWorking: facts.running?.activity == .work, now: Date(), calendar: Calendar.current)
        let asked: Set<String> = Set(exchanges.map { $0.question })
        return DOSuggestions(items: items.filter { !asked.contains($0) }) { ask($0, facts: facts) }
    }

    private func ask(_ text: String, facts: AppFacts) {
        let clean: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        let answer: AskAnswer = AskSource.answer(clean, facts: facts, settings: settings)
        exchanges.insert(Exchange(question: clean, answer: answer), at: 0)
        question = ""
        UIAccessibility.post(notification: .announcement, argument: answer.text)
    }
}

/// Écran `voice_corrections` : dicter une correction au clavier, la relire, l'accepter.
struct VoiceCorrectionsView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var phrase: String = ""
    @State private var result: VoiceResult? = nil
    @State private var message: String? = nil
    @State private var failed: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .onAppear { isFocused = true }
    }

    private func content(_ facts: AppFacts) -> some View {
        PLTHeroScreen(title: "Corriger à la voix") {
            heroContent
        } content: {
            if let message = message {
                if failed { PLTBanner(kind: .error, title: message) } else { ToolNote(message) }
            }
            choices
            if !isWaitingForChoice { examples(facts) }
        } bar: {
            actions(facts)
        }
    }

    /// Une proposition attend un oui ou un non : elle remplace la saisie en haut et le bouton en bas.
    private var isWaitingForChoice: Bool {
        switch result {
        case .some(.change), .some(.choose): return true
        case .some(.failure), .none: return false
        }
    }

    @ViewBuilder
    private var heroContent: some View {
        switch result {
        case .some(.change(let change)):
            ToolHeadline(change.summary)
        case .some(.choose(let title, _)):
            ToolHeadline(title)
        case .some(.failure), .none:
            PLTTextField("J'ai fini à 21 h 30 hier", text: $phrase, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plt)
                .focused($isFocused)
        }
    }

    @ViewBuilder
    private var choices: some View {
        switch result {
        case .some(.failure(let text)):
            PLTBanner(kind: .warning, title: "Pas encore", message: text)
        case .some(.choose(_, let changes)):
            ForEach(changes) { (change: VoiceChange) in
                Button(change.summary) { apply(change) }
                    .buttonStyle(.pltSecondary)
            }
        case .some(.change), .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func actions(_ facts: AppFacts) -> some View {
        switch result {
        case .some(.change(let change)):
            Button("Oui, c'est ça") { apply(change) }
                .buttonStyle(.pltPrimary)
            Button("Non") { result = nil }
                .buttonStyle(.pltSecondary)
        case .some(.choose):
            Button("Aucun des deux") { result = nil }
                .buttonStyle(.pltSecondary)
        case .some(.failure), .none:
            Button("Vérifier") { read(facts) }
                .buttonStyle(.pltPrimary)
                .disabled(phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func examples(_ facts: AppFacts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Exemples")
            DOSuggestions(items: VoiceRules.examples) { (text: String) in
                phrase = text
                read(facts)
            }
        }
    }

    private func read(_ facts: AppFacts) {
        message = nil
        isFocused = false
        result = VoiceRules.parse(phrase, facts: facts, now: Date(), calendar: Calendar.current)
    }

    private func apply(_ change: VoiceChange) {
        let ctx: ModelContext = context
        result = nil
        if case .create(let start, let end, let activity) = change.action {
            let session: WorkSession = WorkSession(activity: activity, start: start, end: end, source: .manual)
            ctx.insert(session)
            // Un seul lieu de ce type : c'est forcément là.
            let places: [Place] = ((try? ctx.fetch(FetchDescriptor<Place>())) ?? []).filter { $0.type.defaultActivity == activity }
            if places.count == 1 { session.place = places.first }
            let pause: BreakRecord? = addPause(change.pauseMinutes, to: session)
            finish("Session ajoutée") {
                if let pause = pause { BreakStore.shared.delete(id: pause.id) }
                ctx.delete(session)
                ctx.saveOrReport()
            }
            return
        }
        let all: [WorkSession] = (try? ctx.fetch(FetchDescriptor<WorkSession>())) ?? []
        guard let session = all.first(where: { $0.uid == change.sessionID }) else {
            failed = true
            message = "Je ne retrouve plus cette session."
            return
        }
        if change.action == .delete {
            SessionControls.delete(session, context: ctx, undo: undoCenter)
            failed = false
            message = "Session supprimée"
            phrase = ""
            return
        }
        let before: ExportedSession = UndoSnapshots.exportedSession(session)
        var pause: BreakRecord? = nil
        switch change.action {
        case .setStart(let date):
            session.startDate = date
            session.chosenStart = nil
        case .setEnd(let date):
            session.endDate = date
            session.chosenEnd = nil
        case .setRange(let start, let end):
            session.startDate = start
            session.endDate = end
            session.chosenStart = nil
            session.chosenEnd = nil
            pause = addPause(change.pauseMinutes, to: session)
        case .pause(let start, let end):
            // Une pause déjà notée au même moment n'est pas comptée deux fois.
            if BreakStore.shared.breaks(for: session.uid).contains(where: { $0.start < end && ($0.end ?? Date()) > start }) {
                failed = true
                message = "Une pause est déjà notée à ce moment-là."
                return
            }
            pause = try? BreakStore.shared.addManual(sessionUID: session.uid, start: start, end: end)
        case .note(let text):
            session.note = session.note.isEmpty ? text : session.note + "\n" + text
        case .activity(let kind):
            session.activity = kind
        case .create, .delete:
            break
        }
        finish("Correction faite") {
            if let pause = pause { BreakStore.shared.delete(id: pause.id) }
            session.startDate = before.start
            session.endDate = before.end
            session.chosenStart = before.chosenStart
            session.chosenEnd = before.chosenEnd
            session.note = before.note
            session.activityRaw = before.activity
            ctx.saveOrReport()
        }
    }

    /// La durée est dite, pas l'heure : la pause se met au milieu, modifiable dans la session. Une pause déjà notée reste seule.
    private func addPause(_ minutes: Int?, to session: WorkSession) -> BreakRecord? {
        guard let minutes = minutes, minutes > 0, let end = session.endDate, BreakStore.shared.breaks(for: session.uid).isEmpty else { return nil }
        let middle: Date = session.startDate.addingTimeInterval(end.timeIntervalSince(session.startDate) / 2)
        let half: TimeInterval = TimeInterval(minutes * 30)
        return try? BreakStore.shared.addManual(sessionUID: session.uid, start: middle.addingTimeInterval(-half), end: middle.addingTimeInterval(half))
    }

    private func finish(_ text: String, undo: @escaping () -> Void) {
        do {
            try context.save()
            failed = false
            message = text
            phrase = ""
            undoCenter?.register(message: text, undo: undo)
        } catch {
            context.rollback()
            failed = true
            message = "L'enregistrement a échoué, rien n'a changé."
        }
    }
}
