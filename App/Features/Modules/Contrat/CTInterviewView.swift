import SwiftUI

struct CTInterviewView: View {
    @State private var model: ContratDocs.InterviewModel = .raise
    @State private var mine: String = ""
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
    }

    @ViewBuilder
    private func sheet(_ facts: AppFacts) -> some View {
        let lines: [String] = ContratDocs.interviewFacts(model: model, facts: facts, now: Date(), calendar: Calendar.current)
        PLTCard {
            Text("Tes chiffres").font(.headline)
            if lines.isEmpty {
                CTNote(text: "Il me faut un contrat ou quelques sessions.")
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
            PLTTextField("Responsabilités, demande, questions", text: $mine, axis: .vertical)
                .lineLimit(4...10)
                .textFieldStyle(.plt)
            ShareLink("Partager la fiche", item: text(lines))
                .buttonStyle(.pltPrimary)
        }
    }

    private func text(_ lines: [String]) -> String {
        var out: [String] = ["Entretien : \(model.title)"]
        out += lines.filter { !excluded.contains($0) }.map { "- \($0)" }
        if !mine.isEmpty { out.append("") ; out.append(mine) }
        return out.joined(separator: "\n")
    }
}
