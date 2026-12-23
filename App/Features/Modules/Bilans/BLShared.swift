import SwiftData
import SwiftUI

/// Sortie d'un bilan vide : les sessions qui attendent une réponse d'abord, sinon noter une session passée.
struct BLAddSessionButton: View {
    @Query(sort: \WorkSession.startDate, order: .reverse) private var sessions: [WorkSession]
    @State private var isAdding: Bool = false

    var body: some View {
        let pending: [WorkSession] = sessions.filter { $0.endDate != nil && WeeklyReviewView.needsReview($0) }
        return Group {
            if let latest = pending.first {
                NavigationLink {
                    WeeklyReviewView(week: latest.startDate)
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
        .sheet(isPresented: $isAdding) { SessionAjoutView() }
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
