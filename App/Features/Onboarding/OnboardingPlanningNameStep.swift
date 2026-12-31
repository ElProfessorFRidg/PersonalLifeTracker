import SwiftUI

/// Ton nom tel qu'il est écrit sur le planning (seulement avec l'import de planning). Gardé à chaque frappe, relu à l'import.
struct OnboardingPlanningNameStep: View {
    let onContinue: () -> Void
    @AppStorage("plt.planning.profileNames") private var profileNames: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        OnboardingPage(symbol: "calendar", title: "Ton nom sur le planning ?",
                       actionTitle: PlaceRules.cleanedName(profileNames).isEmpty ? "Plus tard" : "Continuer",
                       action: { finish() }) {
            PLTTextField("Prénom, nom, initiales", text: $profileNames)
                .focused($isFocused)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .textFieldStyle(.plt)
                .accessibilityLabel("Ton nom sur le planning")
        }
    }

    private func finish() {
        isFocused = false
        onContinue()
    }
}
