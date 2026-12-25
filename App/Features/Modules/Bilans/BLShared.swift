import SwiftData
import SwiftUI

/// Sortie d'un bilan vide : les sessions qui attendent une réponse d'abord, sinon noter une session passée.
struct BLAddSessionButton: View {
    @State private var isAdding: Bool = false

    var body: some View {
        FactsReader { (facts: AppFacts) in buttons(facts) }
            .sheet(isPresented: $isAdding) { SessionAjoutView() }
    }

    private func buttons(_ facts: AppFacts) -> some View {
        let pending: [SessionFact] = facts.sessions.filter { $0.end != nil && (!$0.isConfirmed || $0.hasDoubt || $0.activity == .unknown) }
        return Group {
            if let latest = pending.last {
                NavigationLink {
                    WeeklyReviewView(week: latest.start)
                } label: {
                    Text("Vérifier \(DonneesText.plural(pending.count, "session", "sessions"))")
                }
                .buttonStyle(.pltPrimary)
                Button("Ajouter une session") { isAdding = true }
                    .buttonStyle(.pltSecondary)
            } else {
                Button("Ajouter une session") { isAdding = true }
                    .buttonStyle(.pltPrimary)
            }
        }
    }
}

/// Sortie d'un écran qui attend des créneaux.
struct BLImportPlanningLink: View {
    var body: some View {
        NavigationLink {
            PlanningImportView(week: Date())
        } label: {
            Text("Importer un planning")
        }
        .buttonStyle(.pltSecondary)
    }
}
