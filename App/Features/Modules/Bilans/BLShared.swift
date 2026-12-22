import SwiftUI

/// Sortie d'un bilan vide : noter une session passée, sans quitter l'écran.
struct BLAddSessionButton: View {
    @State private var isAdding: Bool = false

    var body: some View {
        Button("Ajouter une session") { isAdding = true }
            .buttonStyle(.pltPrimary)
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
