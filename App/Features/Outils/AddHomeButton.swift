import SwiftUI

/// « Ajouter mon domicile », seulement s'il manque : c'est lui qui remplit la distance et les durées.
/// La croix l'enlève de tous les écrans : la durée se règle aussi à la main, et le domicile reste dans Lieux.
struct AddHomeButton: View {
    static let skippedKey: String = "plt.home.skipped"

    let places: [PlaceFact]
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(AddHomeButton.skippedKey) private var isSkipped: Bool = false
    @State private var isAdding: Bool = false

    var body: some View {
        if !isSkipped && !places.isEmpty && !places.contains(where: { $0.type == .domicile }) {
            HStack(spacing: Theme.Spacing.xs) {
                Button("Ajouter mon domicile") { isAdding = true }
                    .buttonStyle(.pltSecondary)
                Button { skip() } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Pas besoin de domicile")
            }
            .sheet(isPresented: $isAdding) { LieuAjoutView(initialType: .domicile) }
        }
    }

    private func skip() {
        withAnimation(.snappy) { isSkipped = true }
        undoCenter?.register(message: "Je ne demande plus ton domicile") {
            UserDefaults.standard.set(false, forKey: AddHomeButton.skippedKey)
        }
    }
}
