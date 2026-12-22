import SwiftUI

struct CTInterviewView: View {
    @State private var model: ContratDocs.InterviewModel = .raise
    @State private var mine: String = ""
    @State private var excluded: Set<String> = []

    var body: some View {
        PLTScreen(title: "Préparer un entretien") {
            Picker("Sujet", selection: $model) {
                ForEach(ContratDocs.InterviewModel.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                sheet(facts)
            }
        }
    }

    @ViewBuilder
    private func sheet(_ facts: AppFacts) -> some View {
        let lines: [String] = ContratDocs.interviewFacts(model: model, facts: facts, now: Date(), calendar: Calendar.current)
        PLTCard {
            Text("Des faits tirés de tes données").font(.headline)
            if lines.isEmpty {
                CTNote(text: "Je ne sais pas encore. Ajoute un contrat et quelques sessions.")
            }
            ForEach(lines, id: \.self) { line in
                Toggle(line, isOn: Binding<Bool>(get: { !excluded.contains(line) }, set: { on in
                    if on { excluded.remove(line) } else { excluded.insert(line) }
                }))
                .font(.subheadline)
            }
        }
        PLTCard {
            Text("Tes mots").font(.headline)
            TextField("Responsabilités, demande, questions", text: $mine, axis: .vertical)
                .lineLimit(4...10)
                .textFieldStyle(.roundedBorder)
            ShareLink("Partager la fiche", item: text(lines))
                .frame(minHeight: 44)
            CTNote(text: "Rien n'est envoyé tout seul et rien n'est promis : c'est une préparation.")
        }
    }

    private func text(_ lines: [String]) -> String {
        var out: [String] = ["Entretien : \(model.title)"]
        out += lines.filter { !excluded.contains($0) }.map { "- \($0)" }
        if !mine.isEmpty { out.append("") ; out.append(mine) }
        return out.joined(separator: "\n")
    }
}
