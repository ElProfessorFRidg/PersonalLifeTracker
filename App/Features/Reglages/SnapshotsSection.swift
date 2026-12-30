import SwiftUI
import SwiftData

/// Les copies gardées sur l'iPhone, dans Sauvegarde : une par jour, restauration en deux étapes.
struct SnapshotsSection: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(ModuleStore.self) private var modules
    @Query private var places: [Place]
    @Query private var sessions: [WorkSession]

    @State private var snapshots: [SnapshotInfo] = []
    @State private var restoreCandidate: SnapshotInfo? = nil
    @State private var deleteCandidate: SnapshotInfo? = nil
    @State private var errorMessage: String? = nil
    @State private var showsAll: Bool = false

    private let store: SnapshotStore = SnapshotStore(directory: SnapshotStore.defaultDirectory())

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Sur cet iPhone", actionTitle: "Copier maintenant", action: { createNow() })
            if let message = errorMessage {
                PLTBanner(kind: .error, title: "Ça n'a pas marché", message: message)
            }
            PLTListGroup {
                Toggle("Une copie par jour", isOn: Binding<Bool>(get: { modules.isActive("undo_safety") }, set: { modules.setEnabled("undo_safety", $0) }))
                    .frame(minHeight: 44)
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.xs)
                ForEach(shown) { (info: SnapshotInfo) in snapshotRow(info) }
                if snapshots.count > shown.count {
                    PLTRow(title: "Voir les \(snapshots.count) copies", showsSeparator: false, action: { withAnimation(.snappy) { showsAll = true } })
                }
            }
            if !snapshots.isEmpty {
                Text("\(SnapshotsSection.sizeText(totalBytes)), gardées \(SnapshotPlan.defaultRetentionDays) jours")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .onAppear { reload() }
        .sheet(item: $restoreCandidate) { (info: SnapshotInfo) in
            RestoreConfirmSheet(info: info,
                                currentPlaces: places.count,
                                currentSessions: sessions.count,
                                onConfirm: { restore(info) })
        }
        .confirmationDialog("Supprimer cette copie ?",
                            isPresented: deleteDialogBinding,
                            titleVisibility: .visible,
                            presenting: deleteCandidate) { (info: SnapshotInfo) in
            Button("Supprimer la copie", role: .destructive) { remove(info) }
            Button("Annuler", role: .cancel) { }
        } message: { (info: SnapshotInfo) in
            Text("Tes lieux et tes sessions ne bougent pas.")
        }
    }

    private var deleteDialogBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { return deleteCandidate != nil },
            set: { (newValue: Bool) in
                if !newValue { deleteCandidate = nil }
            })
    }

    // MARK: Contenu

    /// Les dernières d'abord : la liste entière prendrait tout l'écran.
    private var shown: [SnapshotInfo] { return showsAll ? snapshots : Array(snapshots.prefix(3)) }

    private var totalBytes: Int {
        var total: Int = 0
        for s in snapshots { total += s.byteSize }
        return total
    }

    private func snapshotRow(_ info: SnapshotInfo) -> some View {
        let size: String = SnapshotsSection.sizeText(info.byteSize)
        let content: String = SnapshotFormat.summary(places: info.placeCount, sessions: info.sessionCount)
        return DOMenuRow(title: SnapshotsSection.dateText(info.createdAt), subtitle: "\(content), \(size)") {
            Button("Restaurer") { restoreCandidate = info }
            Button("Supprimer", role: .destructive) { deleteCandidate = info }
        }
    }

    // MARK: Actions

    private func reload() {
        snapshots = store.list()
    }

    private func createNow() {
        errorMessage = nil
        do {
            let document: ExportDocument = try UndoSnapshots.currentDocument(context: context, now: Date())
            try store.write(document)
            store.prune(now: Date(), calendar: Calendar.current)
        } catch {
            errorMessage = "Je n'ai pas pu écrire la copie. Vérifie l'espace libre sur ton iPhone."
        }
        reload()
    }

    private func remove(_ info: SnapshotInfo) {
        errorMessage = nil
        do {
            try store.delete(fileName: info.fileName)
        } catch {
            errorMessage = "Je n'ai pas pu supprimer cette copie."
        }
        reload()
    }

    /// Garde d'abord l'état actuel (instantané de sécurité), puis remplace, puis enregistre l'annulation.
    private func restore(_ info: SnapshotInfo) {
        errorMessage = nil
        let ctx: ModelContext = context
        do {
            let target: ExportDocument = try store.load(fileName: info.fileName)
            let before: ExportDocument = try UndoSnapshots.currentDocument(context: ctx, now: Date())
            try store.write(before)
            try UndoSnapshots.restore(target, context: ctx)
            let label: String = SnapshotsSection.dateText(info.createdAt)
            undoCenter?.register(message: "Restauration faite : copie du \(label)") {
                try? UndoSnapshots.restore(before, context: ctx)
            }
        } catch {
            errorMessage = "La restauration n'a pas pu se faire, tes données n'ont pas changé."
        }
        reload()
    }

    // MARK: Formats

    static func dateText(_ date: Date) -> String {
        let style: Date.FormatStyle = Date.FormatStyle(date: .long, time: .shortened)
            .locale(Locale(identifier: "fr_FR"))
        return DonneesText.ordinal(date.formatted(style))
    }

    static func sizeText(_ bytes: Int) -> String {
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

/// Restauration en deux étapes : lecture de ce qui change, puis dernière confirmation.
private struct RestoreConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let info: SnapshotInfo
    let currentPlaces: Int
    let currentSessions: Int
    let onConfirm: () -> Void

    @State private var step: Int = 1

    var body: some View {
        NavigationStack {
            PLTScreen(title: step == 1 ? "Restaurer" : "Dernière vérification") {
                if step == 1 {
                    stepOne
                } else {
                    stepTwo
                }
            }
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
            PLTCard {
                Text("Maintenant")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(SnapshotFormat.summary(places: currentPlaces, sessions: currentSessions))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                Text("Copie du \(SnapshotsSection.dateText(info.createdAt))")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(SnapshotFormat.summary(places: info.placeCount, sessions: info.sessionCount))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
            }
            Text("L'état actuel est gardé dans une nouvelle copie.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Button("Continuer") { step = 2 }
                .buttonStyle(.pltPrimary)
            Button("Annuler") { dismiss() }
                .buttonStyle(.pltSecondary)
        }
    }

    private var stepTwo: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTBanner(kind: .warning,
                      title: "Tes lieux et tes sessions vont être remplacés",
                      message: "Tu vas revenir à l'état du \(SnapshotsSection.dateText(info.createdAt)).")
            Button("Remplacer mes données") {
                onConfirm()
                dismiss()
            }
            .buttonStyle(.pltDestructive)
            Button("Finalement non") { dismiss() }
                .buttonStyle(.pltSecondary)
        }
    }
}
