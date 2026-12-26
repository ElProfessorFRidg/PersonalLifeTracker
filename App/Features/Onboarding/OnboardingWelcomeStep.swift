import SwiftUI

/// Étape 1 : ce que fait l'app, et où sont tes données (feuille).
struct OnboardingWelcomeStep: View {
    let onContinue: () -> Void
    @State private var showsData: Bool = false

    var body: some View {
        OnboardingPage(symbol: "clock.fill", title: "Tes heures, notées toutes seules.", actionTitle: "C'est parti", action: onContinue) {
            PLTListGroup {
                PLTRow(symbol: "mappin.and.ellipse", title: "Arrivées et départs détectés")
                PLTRow(symbol: "chart.bar.fill", title: "Heures de taf et de cours")
                PLTRow(symbol: "lock.shield", title: "Tes données", value: "Sur ton iPhone", showsChevron: true, showsSeparator: false,
                       action: { showsData = true })
            }
        }
        .sheet(isPresented: $showsData) {
            OnboardingDataSheet()
        }
    }
}

private struct OnboardingDataSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Tes données") {
                PLTListGroup {
                    PLTRow(symbol: "iphone", title: "Enregistrées sur ton iPhone")
                    PLTRow(symbol: "person.crop.circle.badge.xmark", title: "Pas de compte")
                    PLTRow(symbol: "map", title: "Dans Plans, Apple reçoit la position de l'arrêt consulté")
                    PLTRow(symbol: "hand.raised.fill", title: "Tout s'exporte et s'efface dans Réglages", showsSeparator: false)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
