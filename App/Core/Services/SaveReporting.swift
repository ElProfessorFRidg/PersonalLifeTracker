import SwiftUI
import SwiftData
import OSLog

extension Notification.Name {
    /// Un enregistrement en base a échoué : la racine l'affiche avec « Réessayer ».
    static let pltSaveFailed: Notification.Name = Notification.Name("plt.save.failed")
}

extension ModelContext {
    /// Enregistre, et signale l'échec au lieu de l'avaler. Rien n'est annulé en mémoire : « Réessayer » peut encore tout garder.
    @discardableResult
    func saveOrReport() -> Bool {
        do {
            try save()
            return true
        } catch {
            Logger(subsystem: "io.github.elprofessorfridg.personallifetracker", category: "base")
                .error("Enregistrement impossible : \(error.localizedDescription, privacy: .private)")
            NotificationCenter.default.post(name: .pltSaveFailed, object: nil)
            return false
        }
    }
}

/// À poser une fois à la racine.
struct SaveFailureAlert: ViewModifier {
    @Environment(\.modelContext) private var context
    @State private var isShown: Bool = false

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .pltSaveFailed).receive(on: RunLoop.main)) { _ in
                isShown = true
            }
            .alert("Ça n'a pas été enregistré", isPresented: $isShown) {
                Button("Réessayer") { retry() }
                Button("Plus tard", role: .cancel) { }
            } message: {
                Text("Vérifie qu'il reste de la place sur ton iPhone.")
            }
    }

    private func retry() {
        // Laisse l'alerte se fermer avant d'en montrer une autre si l'échec continue.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            context.saveOrReport()
        }
    }
}
