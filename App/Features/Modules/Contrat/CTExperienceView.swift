import SwiftUI

struct CTExperienceView: View {
    @State private var past: [CTExperience] = []
    @State private var draft: CTExperience = CTExperience(role: "", organisation: "")

    private static let store: JSONFileStore<[CTExperience]> = JSONFileStore<[CTExperience]>(fileName: "module_experience_log.json")

    var body: some View {
        PLTScreen(title: "Carnet d'expériences") {
            FactsReader { facts in
                measured(facts)
            }
            manual
            form
        }
        .onAppear { past = CTExperienceView.store.load(defaultValue: []) }
    }

    /// Phrases construites seulement sur les sessions confirmées et terminées.
    private func sentences(_ facts: AppFacts) -> [String] {
        let now: Date = Date()
        var groups: [String: [SessionFact]] = [:]
        for s in ContratWork.workSessions(facts) where s.isConfirmed && s.end != nil {
            let employer: UUID? = ContratWork.employerID(of: s, facts: facts, placeMemory: CTMultiEmployerView.placeMemory(), now: now, calendar: Calendar.current)
            let name: String = facts.employers.first(where: { $0.id == employer })?.name ?? s.placeName ?? "un lieu non précisé"
            groups[name, default: []].append(s)
        }
        return groups.keys.sorted().compactMap { (name: String) -> String? in
            let list: [SessionFact] = groups[name] ?? []
            let minutes: Int = list.reduce(0) { $0 + $1.countedMinutes(base: facts.base, now: now, calendar: Calendar.current) }
            guard minutes >= 60, let first = list.first?.start, let last = list.last?.start else { return nil }
            return ContratDocs.experienceSentence(organisation: name, minutes: minutes, first: first, last: last, calendar: Calendar.current)
        }
    }

    @ViewBuilder
    private func measured(_ facts: AppFacts) -> some View {
        let lines: [String] = sentences(facts)
        if lines.isEmpty {
            PLTEmptyState(symbol: "star", title: "Pas encore d'heures confirmées",
                          message: "Dès que tu as des sessions de taf confirmées, je prépare une phrase de CV factuelle.")
        } else {
            ForEach(lines, id: \.self) { line in
                PLTCard {
                    Text(line).textSelection(.enabled)
                    ShareLink("Partager", item: line).frame(minHeight: 44)
                }
            }
        }
    }

    private var manual: some View {
        ForEach(past) { e in
            PLTCard {
                HStack(alignment: .top) {
                    VStack(alignment: .leading) {
                        Text("\(e.role), \(e.organisation)").font(.headline)
                        CTNote(text: e.period)
                        if !e.missions.isEmpty { Text(e.missions).font(.subheadline) }
                    }
                    Spacer()
                    CTDeleteButton(what: "cette expérience") {
                        past.removeAll { $0.id == e.id }
                        CTExperienceView.store.save(past)
                    }
                }
            }
        }
    }

    private var form: some View {
        PLTCard {
            Text("Ajouter une expérience passée").font(.headline)
            TextField("Poste (stage, job d'été...)", text: $draft.role).textFieldStyle(.roundedBorder)
            TextField("Structure", text: $draft.organisation).textFieldStyle(.roundedBorder)
            TextField("Période", text: $draft.period).textFieldStyle(.roundedBorder)
            TextField("Missions", text: $draft.missions, axis: .vertical).textFieldStyle(.roundedBorder)
            Button("Ajouter") {
                past.append(draft)
                CTExperienceView.store.save(past)
                draft = CTExperience(role: "", organisation: "")
            }
            .buttonStyle(.pltPrimary)
            .disabled(draft.role.isEmpty || draft.organisation.isEmpty)
        }
    }
}
