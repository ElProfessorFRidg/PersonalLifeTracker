import SwiftUI

/// « Ajouter mon domicile », seulement s'il manque : c'est lui qui remplit la distance et les durées.
/// La croix l'enlève de tous les écrans : la durée se règle aussi à la main, et le domicile reste dans Lieux.
struct AddHomeButton: View {
    /// La même liste que « Masquer » dans Lieux : dit une fois, su partout.
    static let hiddenKey: String = "plt.places.hiddenMissing"

    let places: [PlaceFact]
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(AddHomeButton.hiddenKey) private var hidden: String = ""
    @State private var isAdding: Bool = false

    private var isSkipped: Bool { return hidden.components(separatedBy: ",").contains(OnboardingPlaceSlot.home.rawValue) }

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
        let before: String = hidden
        let all: Set<String> = Set(before.components(separatedBy: ",").filter { !$0.isEmpty }).union([OnboardingPlaceSlot.home.rawValue])
        withAnimation(.snappy) { hidden = all.sorted().joined(separator: ",") }
        undoCenter?.register(message: "Je ne demande plus ton domicile") {
            UserDefaults.standard.set(before, forKey: AddHomeButton.hiddenKey)
        }
    }
}
