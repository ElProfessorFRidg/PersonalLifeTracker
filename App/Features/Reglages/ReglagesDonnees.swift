import SwiftUI
import SwiftData

/// Export complet demandé depuis les réglages. Les lieux et sessions reçus servent à retrouver la base de l'écran
/// (la vraie, ou celle du mode démo) : tout le reste est lu dedans.
extension DataExport {
    static func document(places: [Place], sessions: [WorkSession], now: Date = Date()) -> ExportDocument {
        let context: ModelContext? = places.first?.modelContext ?? sessions.first?.modelContext ?? fallbackContext()
        if let context = context, let full = try? UndoSnapshots.fullDocument(context: context, now: now) {
            return full
        }
        return makeDocument(places: places.map { UndoSnapshots.exportedPlace($0) },
                            sessions: sessions.map { UndoSnapshots.exportedSession($0) },
                            exportedAt: now)
    }

    /// Aucun lieu ni session : il peut rester des contrats ou un planning. Appelé depuis une vue, donc sur le fil principal.
    private static func fallbackContext() -> ModelContext? {
        if DemoMode.shared.isOn || !Thread.isMainThread { return nil }
        let container: ModelContainer? = MainActor.assumeIsolated { try? IntentStore.sharedContainer() }
        return container.map { ModelContext($0) }
    }
}

/// Explication de la base de calcul des heures (section 13.1).
struct BaseCalculSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    PLTListGroup {
                        PLTRow(title: "Heures pleines",
                               subtitle: "17:56 compte comme 18 h. Entre :15 et :45, c'est toi qui choisis.")
                        PLTRow(title: "Heure exacte",
                               subtitle: "Toujours gardée, quel que soit ton choix.",
                               showsSeparator: false)
                    }
                }
                .padding(Theme.Spacing.m)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Base de calcul")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

/// Suppression totale en deux étapes : lecture de ce qui part, puis saisie du mot SUPPRIMER.
struct SuppressionTotaleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let placeCount: Int
    let sessionCount: Int
    let onConfirm: () -> Void

    @State private var step: Int = 1
    @State private var typed: String = ""

    private var canConfirm: Bool {
        return typed.trimmingCharacters(in: .whitespaces).uppercased() == "SUPPRIMER"
    }

    private var summary: String {
        let lieux: String = DonneesText.plural(placeCount, "lieu", "lieux")
        let saved: String = DonneesText.plural(sessionCount, "session", "sessions")
        return "\(lieux) et \(saved)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    if step == 1 {
                        stepOne
                    } else {
                        stepTwo
                    }
                }
                .padding(Theme.Spacing.m)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Tout supprimer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private var stepOne: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Étape 1 sur 2")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            Text("\(summary), ton planning, tes contrats, ta paie, tes congés, tes notes et les instantanés seront effacés. C'est définitif.")
                .font(.body)
                .foregroundStyle(palette.textPrimary)
            Button("Continuer") { step = 2 }
                .buttonStyle(.pltDestructive)
            Button("Garder mes données") { dismiss() }
                .buttonStyle(.pltSecondary)
        }
    }

    private var stepTwo: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Étape 2 sur 2")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            Text("Écris SUPPRIMER pour confirmer.")
                .font(.body)
                .foregroundStyle(palette.textPrimary)
            TextField("SUPPRIMER", text: $typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(Theme.Spacing.m)
                .frame(minHeight: 44)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
                .accessibilityLabel("Écris SUPPRIMER pour confirmer")
            Button("Tout supprimer") {
                onConfirm()
                dismiss()
            }
            .buttonStyle(.pltDestructive)
            .disabled(!canConfirm)
            .opacity(canConfirm ? 1 : 0.4)
            Button("Garder mes données") { dismiss() }
                .buttonStyle(.pltSecondary)
        }
    }
}
