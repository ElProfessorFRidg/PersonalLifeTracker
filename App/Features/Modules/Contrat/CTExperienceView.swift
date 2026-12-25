import SwiftUI

struct CTExperienceView: View {
    @State private var past: [CTExperience] = []
    @State private var isAdding: Bool = false
    @State private var draft: CTExperience = CTExperience(role: "", organisation: "")

    private static let store: JSONFileStore<[CTExperience]> = JSONFileStore<[CTExperience]>(fileName: "module_experience_log.json")

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
        .onAppear { past = CTExperienceView.store.load(defaultValue: []) }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let minutes: Int = confirmedMinutes(facts)
        FonctionPage(title: "Carnet d'expériences", hero: {
            ReponseHero(label: "Taf terminé", value: minutes == 0 ? "Aucune heure" : Formatting.duration(minutes: minutes))
        }, content: {
            measured(facts)
            manual
            form(facts)
            exportAll(facts)
        })
        .scrollDismissesKeyboard(.interactively)
    }

    private func confirmedMinutes(_ facts: AppFacts) -> Int {
        let now: Date = Date()
        let done: [SessionFact] = ContratWork.workSessions(facts).filter { $0.isConfirmed && $0.end != nil }
        return done.reduce(0) { $0 + $1.countedMinutes(base: facts.base, now: now, calendar: Calendar.current) }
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
        ForEach(sentences(facts), id: \.self) { line in
            PLTCard {
                Text(line).textSelection(.enabled)
                ShareLink("Partager", item: line)
            }
        }
    }

    @ViewBuilder
    private var manual: some View {
        if !past.isEmpty {
            PLTListGroup {
                ForEach(past) { e in
                    HStack(spacing: 0) {
                        PLTRow(title: "\(e.role), \(e.organisation)", subtitle: detail(e), showsSeparator: e.id != past.last?.id,
                               action: {
                                   draft = e
                                   isAdding = true
                               })
                        CTDeleteButton(what: "cette expérience") {
                            if draft.id == e.id {
                                draft = CTExperience(role: "", organisation: "")
                                isAdding = false
                            }
                            past.removeAll { $0.id == e.id }
                            CTExperienceView.store.save(past)
                        }
                    }
                }
            }
        }
    }

    private func detail(_ e: CTExperience) -> String? {
        let parts: [String] = [e.period, e.missions].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    @ViewBuilder
    private func exportAll(_ facts: AppFacts) -> some View {
        let text: String = ContratDocs.experienceExport(measured: sentences(facts), past: past)
        if !past.isEmpty {
            ShareLink(item: text) {
                Label("Partager tout", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pltSecondary)
        }
    }

    private var isEditing: Bool {
        return past.contains { $0.id == draft.id }
    }

    private var formOpen: Binding<Bool> {
        return Binding<Bool>(get: { isAdding }, set: { (open: Bool) in
            if !open { draft = CTExperience(role: "", organisation: "") }
            isAdding = open
        })
    }

    private func form(_ facts: AppFacts) -> some View {
        CTAddForm(isEditing ? "Modifier l'expérience" : "Ajouter une expérience", isOpen: formOpen) {
            PLTTextField("Poste (stage, job d'été...)", text: $draft.role).textFieldStyle(.plt)
            PLTTextField("Structure", text: $draft.organisation).textFieldStyle(.plt)
            PLTHints(text: $draft.organisation, known: past.reversed().map { $0.organisation } + facts.employers.map { $0.name })
            PLTTextField("Période", text: $draft.period).textFieldStyle(.plt)
            PLTTextField("Missions", text: $draft.missions, axis: .vertical).textFieldStyle(.plt)
            Button(isEditing ? "Enregistrer" : "Ajouter") {
                if let index = past.firstIndex(where: { $0.id == draft.id }) {
                    past[index] = draft
                } else {
                    past.append(draft)
                }
                CTExperienceView.store.save(past)
                draft = CTExperience(role: "", organisation: "")
                isAdding = false
            }
            .buttonStyle(.pltPrimary)
            .disabled(draft.role.isEmpty || draft.organisation.isEmpty)
        }
    }
}
