import SwiftUI

struct CTInterviewView: View {
    /// Un entretien d'embauche prévu passe devant.
    @State private var model: ContratDocs.InterviewModel = JobHuntData.load().applications.contains { $0.state == .interview } ? .hire : .raise
    @AppStorage("plt.interview_prep.hire") private var hireWords: String = ""
    /// Questions d'embauche déjà prêtes, puis celles à revoir.
    @AppStorage("plt.interview_prep.ready") private var readyRaw: String = ""
    @AppStorage("plt.interview_prep.again") private var againRaw: String = ""
    /// Un texte par sujet, gardé d'une ouverture à l'autre.
    @AppStorage("plt.interview_prep.raise") private var raiseWords: String = ""
    @AppStorage("plt.interview_prep.hours") private var hoursWords: String = ""
    @AppStorage("plt.interview_prep.trial") private var trialWords: String = ""
    @State private var excluded: Set<String> = []

    var body: some View {
        PLTScreen(title: "Préparer un entretien") {
            Picker("Sujet", selection: $model) {
                ForEach(ContratDocs.InterviewModel.allCases) { Text($0.shortTitle).tag($0) }
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                sheet(facts)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var mine: String {
        switch model {
        case .hire: return hireWords
        case .raise: return raiseWords
        case .hours: return hoursWords
        case .trial: return trialWords
        }
    }

    private var words: Binding<String> {
        switch model {
        case .hire: return $hireWords
        case .raise: return $raiseWords
        case .hours: return $hoursWords
        case .trial: return $trialWords
        }
    }

    @ViewBuilder
    private func sheet(_ facts: AppFacts) -> some View {
        let lines: [String] = ContratDocs.interviewFacts(model: model, facts: facts, now: Date(), calendar: Calendar.current)
        if model == .hire { training }
        if model != .hire || !lines.isEmpty { numbers(lines) }
        PLTCard {
            Text("Tes mots").font(.headline)
            PLTTextField("Responsabilités, demande, questions", text: words, axis: .vertical)
                .lineLimit(4...10)
                .textFieldStyle(.plt)
            ShareLink("Partager la fiche", item: text(lines))
                .buttonStyle(.pltPrimary)
        }
    }

    // MARK: - S'entraîner

    private var ready: Set<String> { return Set(readyRaw.split(separator: ",").map { String($0) }) }
    private var again: Set<String> { return Set(againRaw.split(separator: ",").map { String($0) }) }

    @ViewBuilder
    private var training: some View {
        let left: [PLTDeck.Card] = ContratDocs.hireQuestions.filter { !ready.contains($0.id) && !again.contains($0.id) }.map { PLTDeck.Card(id: $0.id, title: $0.title) }
        if left.isEmpty {
            PLTCard {
                Text("\(ready.count) réponses prêtes sur \(ContratDocs.hireQuestions.count)").font(.headline)
                ForEach(ContratDocs.hireQuestions.filter { again.contains($0.id) }, id: \.id) { (question: (id: String, title: String)) in
                    Label(question.title, systemImage: "arrow.counterclockwise").font(.subheadline)
                }
                Button(again.isEmpty ? "Recommencer" : "Revoir ces questions") {
                    withAnimation(.snappy) {
                        if again.isEmpty { readyRaw = "" }
                        againRaw = ""
                    }
                }
                .buttonStyle(.pltSecondary)
            }
            .transition(.scale(scale: 0.96).combined(with: .opacity))
        } else {
            PLTDeck(cards: left, total: ContratDocs.hireQuestions.count, yes: "Je sais", no: "À revoir", skip: "Passer") { (id: String, choice: Bool?) in
                withAnimation(.snappy) {
                    if choice == true { readyRaw = (ready.union([id])).sorted().joined(separator: ",") } else { againRaw = (again.union([id])).sorted().joined(separator: ",") }
                }
            }
        }
    }

    private func numbers(_ lines: [String]) -> some View {
        PLTCard {
            Text("Tes chiffres").font(.headline)
            if lines.isEmpty {
                CTNote(text: "Aucun chiffre sans contrat ni session.")
                NavigationLink("Ajouter mon contrat") { EmploiView() }
                    .buttonStyle(.pltSecondary)
            }
            ForEach(lines, id: \.self) { line in
                Toggle(line, isOn: Binding<Bool>(get: { !excluded.contains(line) }, set: { on in
                    if on { excluded.remove(line) } else { excluded.insert(line) }
                }))
                .font(.subheadline)
            }
        }
    }

    private func text(_ lines: [String]) -> String {
        var out: [String] = ["Entretien : \(model.title)"]
        out += lines.filter { !excluded.contains($0) }.map { "- \($0)" }
        if !mine.isEmpty { out.append("") ; out.append(mine) }
        return out.joined(separator: "\n")
    }
}
