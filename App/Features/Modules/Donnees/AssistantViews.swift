import SwiftUI
import SwiftData
import UIKit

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
        PLTScreen(title: "Demande-moi") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        PLTCard {
            TextField("Combien j'ai bossé en octobre ?", text: $question)
                .submitLabel(.send)
                .frame(minHeight: 44)
                .onSubmit { ask(question, facts: facts) }
            Button("Demander") { ask(question, facts: facts) }
                .buttonStyle(.pltPrimary)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        ForEach(exchanges) { (item: Exchange) in
            card(item)
        }
        suggestions(facts)
        Text("Tout se calcule sur ton téléphone, avec des règles simples. Je ne devine rien : si je ne sais pas, je le dis.")
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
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
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Essaie")
            ForEach(AskRules.suggestions, id: \.self) { (text: String) in
                Button {
                    ask(text, facts: facts)
                } label: {
                    PLTChip(text)
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }
        }
    }

    private func ask(_ text: String, facts: AppFacts) {
        let clean: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        let answer: AskAnswer = AskRules.answer(clean, facts: facts, now: Date(), calendar: Calendar.current,
                                                money: { settings.formatMoney($0) })
        exchanges.insert(Exchange(question: clean, answer: answer), at: 0)
        question = ""
        UIAccessibility.post(notification: .announcement, argument: answer.text)
    }
}

/// Écran `voice_corrections` : dicter une correction au clavier, la relire, l'accepter.
struct VoiceCorrectionsView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var phrase: String = ""
    @State private var result: VoiceResult? = nil
    @State private var message: String? = nil
    @State private var failed: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        PLTScreen(title: "Corriger à la voix") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onAppear { isFocused = true }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        PLTCard {
            TextField("J'ai fini à 21 h 30 hier", text: $phrase, axis: .vertical)
                .lineLimit(1...4)
                .focused($isFocused)
                .frame(minHeight: 44)
            Button("Comprendre") { read(facts) }
                .buttonStyle(.pltPrimary)
                .disabled(phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Text("Touche le micro du clavier et parle. Je te montre ce que j'ai compris avant de changer quoi que ce soit.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
        if let message = message { PLTBanner(kind: failed ? .error : .info, title: message) }
        proposal
        examples(facts)
    }

    @ViewBuilder
    private var proposal: some View {
        switch result {
        case .none:
            EmptyView()
        case .some(.failure(let text)):
            PLTBanner(kind: .warning, title: "Pas encore", message: text)
        case .some(.change(let change)):
            PLTCard {
                Text(change.summary)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Button("Oui, c'est ça") { apply(change) }
                    .buttonStyle(.pltPrimary)
                Button("Non") { result = nil }
                    .buttonStyle(.pltSecondary)
            }
        case .some(.choose(let title, let changes)):
            PLTCard {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                ForEach(changes) { (change: VoiceChange) in
                    Button(change.summary) { apply(change) }
                        .buttonStyle(.pltSecondary)
                }
                Button("Aucun des deux") { result = nil }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private func examples(_ facts: AppFacts) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ce que je comprends")
            ForEach(VoiceRules.examples, id: \.self) { (text: String) in
                Button {
                    phrase = text
                    read(facts)
                } label: {
                    PLTChip(text)
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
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
            finish("Session ajoutée") {
                ctx.delete(session)
                try? ctx.save()
            }
            return
        }
        let all: [WorkSession] = (try? ctx.fetch(FetchDescriptor<WorkSession>())) ?? []
        guard let session = all.first(where: { $0.uid == change.sessionID }) else {
            failed = true
            message = "Je ne retrouve plus cette session."
            return
        }
        let before: ExportedSession = UndoSnapshots.exportedSession(session)
        switch change.action {
        case .setStart(let date):
            session.startDate = date
            session.chosenStart = nil
        case .setEnd(let date):
            session.endDate = date
            session.chosenEnd = nil
        case .note(let text):
            session.note = session.note.isEmpty ? text : session.note + "\n" + text
        case .activity(let kind):
            session.activity = kind
        case .create:
            break
        }
        finish("Correction faite") {
            session.startDate = before.start
            session.endDate = before.end
            session.chosenStart = before.chosenStart
            session.chosenEnd = before.chosenEnd
            session.note = before.note
            session.activityRaw = before.activity
            try? ctx.save()
        }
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
