import SwiftUI

/// Étape 1 : ce que fait l'app, historique local et feuille "Et mes données ?".
struct OnboardingWelcomeStep: View {
    @Environment(\.palette) private var palette
    let onContinue: () -> Void
    @State private var showsData: Bool = false

    var body: some View {
        VStack(alignment: .center, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: "clock", isLarge: true)
            OnboardingTitle(title: "Tes heures, notées toutes seules.",
                            centered: true)
            PLTListGroup {
                PLTRow(symbol: "mappin.and.ellipse", title: "Arrivées et départs détectés")
                PLTRow(symbol: "chart.bar.fill", title: "Heures de taf et de cours")
                PLTRow(symbol: "lock.shield", title: "Historique sur ton iPhone, sans compte", showsSeparator: false)
            }
            VStack(spacing: Theme.Spacing.s) {
                Button("C'est parti", action: onContinue)
                    .buttonStyle(.pltPrimary)
                Button("Et mes données ?") { showsData = true }
                    .font(.body)
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .sheet(isPresented: $showsData) {
            OnboardingDataSheet()
        }
    }
}

private struct OnboardingDataSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    OnboardingTitle(title: "Tes données")
                    PLTListGroup {
                        PLTRow(symbol: "iphone", title: "Enregistrées sur ton iPhone")
                        PLTRow(symbol: "person.crop.circle.badge.xmark", title: "Pas de compte")
                        PLTRow(symbol: "map", title: "Dans Plans, Apple reçoit la position de l'arrêt consulté")
                        PLTRow(symbol: "hand.raised.fill", title: "Tout s'exporte et s'efface dans Réglages", showsSeparator: false)
                    }
                }
                .padding(Theme.Spacing.m)
            }
            .background(palette.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
