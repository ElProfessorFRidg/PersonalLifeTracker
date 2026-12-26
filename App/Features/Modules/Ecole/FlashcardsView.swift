import SwiftUI

/// Module flashcards : une ligne fait une fiche, et chacune revient juste avant que tu l'oublies.
struct FlashcardsView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in FlashcardsBody(facts: facts) }
    }
}

private struct FlashcardsBody: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts

    @State private var data: FlashcardData = FlashcardData.load()
    @State private var classes: [ClassSlot] = []
    /// Nil : toutes les matières.
    @State private var filter: String? = nil
    /// Les fiches de la séance, dans l'ordre.
    @State private var queue: [String] = []
    @State private var isTurned: Bool = false
    /// Fiches sues pendant cette séance.
    @State private var learned: Int = 0
    @State private var text: String = ""
    @State private var subject: String? = nil
    @State private var goesBothWays: Bool = false
    @State private var edited: Flashcard? = nil
    @State private var showsAll: Bool = false
    @FocusState private var isTyping: Bool

    private static let shortList: Int = 12

    private var calendar: Calendar { return Calendar.current }
    private var current: Flashcard? { return queue.first.flatMap { (id: String) -> Flashcard? in data.cards.first { $0.id == id } } }
    private var exam: Date? { return modules.isActive("exam_mode") ? ExamModeStore().period()?.next(after: Date()) : nil }

    var body: some View {
        PLTHeroScreen(title: "Fiches", tone: .study) {
            hero
        } content: {
            if !data.cards.isEmpty { FlashPiles(piles: Flashcards.piles(shown)) }
            entry
            list
        } bar: {
            bar
        }
        .onAppear {
            classes = ClassDayReader.classes(facts: facts, from: Date(), days: Homeworks.horizonDays, calendar: calendar)
            if queue.isEmpty { deal() }
        }
        .onChange(of: data) { (_: FlashcardData, value: FlashcardData) in
            value.save()
            // La dernière fiche d'une matière est partie : tout se réaffiche.
            if let name = filter, !value.cards.contains(where: { $0.subject == name }) { filter = nil }
        }
        .onChange(of: filter) { _, _ in deal() }
        .sheet(item: $edited) { (card: Flashcard) in
            FlashcardEditSheet(card: card, subjects: subjects) { (next: Flashcard) in
                guard let index = data.cards.firstIndex(where: { $0.id == next.id }) else { return }
                data.cards[index] = next
            }
        }
    }

    // MARK: Réviser

    @ViewBuilder
    private var hero: some View {
        if let card = current {
            PLTHeroFigure("\(queue.count)", suffix: "à revoir, \(Flashcards.minutes(queue.count)) min")
            FlashStack(card: card, behind: queue.count - 1, isTurned: $isTurned) { (knew: Bool) in answer(card, knew: knew) }
        } else if data.cards.isEmpty {
            ToolHeadline("Ta première fiche ?")
        } else {
            ToolHeadline(learned > 0 ? "\(Flashcards.count(learned)) \(learned == 1 ? "sue" : "sues")" : "À jour")
            if let next = Flashcards.nextDay(shown) { PLTHeroCaption("Prochaines : \(Homeworks.dueText(next, now: Date(), calendar: calendar).lowercased())") }
        }
    }

    @ViewBuilder
    private var bar: some View {
        if let card = current {
            if isTurned {
                HStack(spacing: Theme.Spacing.s) {
                    Button("À revoir") { answer(card, knew: false) }
                        .buttonStyle(.pltSecondary)
                    Button("Je sais") { answer(card, knew: true) }
                        .buttonStyle(.pltPrimary)
                }
            } else {
                Button("Voir la réponse") { isTurned = true }
                    .buttonStyle(.pltPrimary)
            }
        } else if !shown.isEmpty {
            Button("Tout revoir") { deal(everything: true) }
                .buttonStyle(.pltSecondary)
        }
    }

    private var shown: [Flashcard] { return Flashcards.all(data.cards, subject: filter) }

    private func deal(everything: Bool = false) {
        let cards: [Flashcard] = everything ? Flashcards.all(data.cards, subject: filter) : Flashcards.waiting(data.cards, subject: filter, now: Date(), calendar: calendar)
        isTurned = false
        learned = 0
        withAnimation(.snappy) { queue = cards.map { $0.id } }
    }

    private func answer(_ card: Flashcard, knew: Bool) {
        guard let index = data.cards.firstIndex(where: { $0.id == card.id }) else { return }
        isTurned = false
        data.cards[index] = Flashcards.answered(card, knew: knew, exam: exam, now: Date(), calendar: calendar)
        queue = Flashcards.queue(queue, after: card.id, knew: knew)
        if knew { learned += 1 }
        if queue.isEmpty { NotificationCenter.default.post(name: .pltRain, object: nil) }
    }

    // MARK: Ajouter

    private var subjects: [String] {
        let mine: [String] = Flashcards.subjects(data.cards)
        return mine + Homeworks.subjects(classes: classes, items: []).filter { !mine.contains($0) }
    }

    /// Celle que tu as choisie, sinon celle affichée, sinon celle de la dernière fiche, sinon le cours en cours.
    private var guessed: String {
        return subject ?? filter ?? data.cards.last?.subject ?? Homeworks.currentSubject(classes: classes, now: Date()) ?? ""
    }

    private var entry: some View {
        let reading: Flashcards.Reading = Flashcards.read(text)
        return PLTCard {
            PLTTextField("mitose = division d'une cellule", text: $text, axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.plt)
                .focused($isTyping)
                .accessibilityLabel("Nouvelles fiches, une par ligne")
            DOFlowLayout {
                Menu {
                    ForEach(subjects.prefix(20), id: \.self) { (name: String) in Button(name) { subject = name } }
                    Button("Aucune matière") { subject = "" }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: "book.closed.fill").font(.caption.weight(.bold)).accessibilityHidden(true)
                        Text(guessed.isEmpty ? "Matière" : guessed).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .foregroundStyle(guessed.isEmpty ? palette.textSecondary : palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                    .frame(minHeight: 44)
                    .background(palette.fill, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.pltTap)
                DOPill(title: "Dans les deux sens", isOn: goesBothWays) { goesBothWays.toggle() }
            }
            if !text.isEmpty {
                Button(reading.pairs.isEmpty ? "Ajouter" : "Ajouter \(Flashcards.count(reading.pairs.count * (goesBothWays ? 2 : 1)))") { add(reading) }
                    .buttonStyle(.pltSecondary)
                    .disabled(reading.pairs.isEmpty)
            }
        }
        .pltAnimation(.snappy(duration: 0.25), value: text.isEmpty)
    }

    private func add(_ reading: Flashcards.Reading) {
        let name: String = guessed
        var pairs: [Flashcards.Pair] = reading.pairs
        if goesBothWays { pairs += reading.pairs.map { Flashcards.Pair(front: $0.back, back: $0.front) } }
        let fresh: [Flashcard] = Flashcards.added(pairs, subject: name, to: data.cards, now: Date(), calendar: calendar)
        withAnimation(.snappy) {
            data.cards += fresh
            if filter == nil || filter == name { queue += fresh.map { $0.id } }
        }
        // Ce qui n'a pas été lu reste, à compléter.
        text = reading.left.joined(separator: "\n")
        if text.isEmpty { isTyping = false }
        if fresh.isEmpty { return }
        let ids: Set<String> = Set(fresh.map { $0.id })
        undoCenter?.register(message: fresh.count == 1 ? "Fiche ajoutée" : "\(Flashcards.count(fresh.count)) ajoutées") {
            withAnimation(.snappy) { queue.removeAll { ids.contains($0) } }
            $data.undo { (all: inout FlashcardData) in all.cards.removeAll { ids.contains($0.id) } }
        }
    }

    // MARK: Toutes les fiches

    @ViewBuilder
    private var list: some View {
        let cards: [Flashcard] = shown
        let mine: [String] = Flashcards.subjects(data.cards)
        if !cards.isEmpty {
            let visible: [Flashcard] = showsAll ? cards : Array(cards.prefix(FlashcardsBody.shortList))
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Tes fiches")
                if mine.count > 1 {
                    DOFlowLayout {
                        DOPill(title: "Toutes", isOn: filter == nil) { filter = nil }
                        ForEach(mine, id: \.self) { (name: String) in DOPill(title: name, isOn: filter == name) { filter = filter == name ? nil : name } }
                    }
                }
                PLTListGroup {
                    ForEach(visible) { (card: Flashcard) in row(card, isLast: card.id == visible.last?.id) }
                }
                if cards.count > visible.count {
                    Button("Voir les \(cards.count)") { withAnimation(.snappy) { showsAll = true } }
                        .buttonStyle(.pltSecondary)
                }
            }
        }
    }

    private func row(_ card: Flashcard, isLast: Bool) -> some View {
        Button { edited = card } label: {
            PLTRow(title: card.front, subtitle: card.back, value: Flashcards.cardTitles[min(Flashcards.top, max(0, card.box))], showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
        .accessibilityHint("Modifier")
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(card) }])
    }

    private func remove(_ card: Flashcard) {
        guard let index = data.cards.firstIndex(where: { $0.id == card.id }) else { return }
        let place: Int? = queue.firstIndex(of: card.id)
        withAnimation(.snappy) {
            queue.removeAll { $0 == card.id }
            _ = data.cards.remove(at: index)
        }
        undoCenter?.register(message: "Fiche supprimée") {
            $data.undo { $0.cards.insert(card, at: min(index, $0.cards.count)) }
            withAnimation(.snappy) {
                if let place = place { queue.insert(card.id, at: min(place, queue.count)) }
            }
        }
    }
}

private struct FlashcardEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Flashcard
    let subjects: [String]
    let save: (Flashcard) -> Void

    init(card: Flashcard, subjects: [String], save: @escaping (Flashcard) -> Void) {
        _draft = State(initialValue: card)
        self.subjects = subjects
        self.save = save
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Fiche") {
                PLTCard {
                    PLTTextField("Question", text: $draft.front, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("Question")
                    PLTTextField("Réponse", text: $draft.back, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("Réponse")
                    PLTTextField("Matière", text: $draft.subject).textFieldStyle(.plt).accessibilityLabel("Matière")
                    if !subjects.isEmpty {
                        DOFlowLayout {
                            ForEach(subjects.prefix(6), id: \.self) { (name: String) in DOPill(title: name, isOn: draft.subject == name) { draft.subject = name } }
                        }
                    }
                }
                Button("Enregistrer") {
                    draft.subject = draft.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled([draft.front, draft.back].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
    }
}
