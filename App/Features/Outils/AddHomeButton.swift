import SwiftUI

/// « Ajouter mon domicile », seulement s'il manque : c'est lui qui remplit la distance et les durées.
struct AddHomeButton: View {
    let places: [PlaceFact]
    @State private var isAdding: Bool = false

    var body: some View {
        if !places.isEmpty && !places.contains(where: { $0.type == .domicile }) {
            Button("Ajouter mon domicile") { isAdding = true }
                .buttonStyle(.pltSecondary)
                .sheet(isPresented: $isAdding) { LieuAjoutView(initialType: .domicile) }
        }
    }
}
