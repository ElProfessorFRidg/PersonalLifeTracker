import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Sauvegarde lue, en attente de confirmation.
private struct PendingRestore: Identifiable {
    let id: UUID = UUID()
    let title: String
    let document: ExportDocument
    let preview: BackupPreview
}

/// Écran `folder_backup` : mes données survivront-elles à la perte du téléphone ?
@MainActor
struct FolderBackupView: View {
    private enum Picking {
        case folder
        case file
    }

    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(FolderBackupService.folderNameKey) private var folderName: String = ""
    @AppStorage(FolderBackupService.lastSuccessKey) private var lastSuccess: Double = 0
    @AppStorage(FolderBackupService.lastErrorKey) private var lastError: String = ""
    @State private var files: [FolderBackupFile] = []
    @State private var picking: Picking = .folder
    @State private var showsPicker: Bool = false
    @State private var isBusy: Bool = false
    @State private var errorMessage: String? = nil
    @State private var doneMessage: String? = nil
    @State private var pending: PendingRestore? = nil
    @State private var asksForget: Bool = false

    private var hasFolder: Bool { return !folderName.isEmpty }

    var body: some View {
        PLTScreen(title: "Sauvegarde") {
            messages
            if hasFolder { statusCard } else { setupCard }
            if hasFolder { filesSection }
            importSection
            Text("Le fichier contient tes lieux, sessions, contrats, taux, planning, congés, notes et réglages, en clair. Garde-le dans un endroit à toi.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
        .task(id: folderName) { await reload() }
        .fileImporter(isPresented: $showsPicker, allowedContentTypes: picking == .folder ? [UTType.folder] : [UTType.json]) { (result: Result<URL, Error>) in
            picked(result)
        }
        .sheet(item: $pending) { (item: PendingRestore) in
            BackupPreviewSheet(title: item.title, preview: item.preview) { (prefersBackup: Bool) in
                restore(item.document, prefersBackup: prefersBackup)
            }
        }
        .confirmationDialog("Ne plus sauvegarder dans ce dossier ?", isPresented: $asksForget, titleVisibility: .visible) {
            Button("Arrêter", role: .destructive) { FolderBackupService.forget() }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text("Les fichiers déjà écrits restent dans le dossier.")
        }
    }

    // MARK: Contenu

    @ViewBuilder
    private var messages: some View {
        if let message = errorMessage {
            PLTBanner(kind: .error, title: "Ça n'a pas marché", message: message)
        } else if hasFolder && !lastError.isEmpty {
            PLTBanner(kind: .warning, title: "Dernière sauvegarde ratée", message: lastError, actionTitle: "Choisir un dossier", action: { open(.folder) })
        }
        if let message = doneMessage {
            PLTBanner(kind: .info, title: message)
        }
    }

    private var setupCard: some View {
        PLTCard {
            PLTEmptyState(symbol: "folder.badge.plus", title: "Aucun dossier choisi",
                          message: "Choisis un dossier dans Fichiers, par exemple dans iCloud Drive. J'y mets une copie par jour, au moment où tu quittes l'app.",
                          actionTitle: "Choisir un dossier", action: { open(.folder) })
        }
    }

    private var statusCard: some View {
        PLTCard {
            Text(lastText)
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text("Dossier « \(folderName) ». Une copie par jour au plus, quand tu quittes l'app.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Button(isBusy ? "En cours..." : "Sauvegarder maintenant") { saveNow() }
                .buttonStyle(.pltPrimary)
                .disabled(isBusy)
            Button("Changer de dossier") { open(.folder) }
                .buttonStyle(.pltSecondary)
            Button("Ne plus utiliser ce dossier") { asksForget = true }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private var lastText: String {
        if lastSuccess <= 0 { return "Pas encore de sauvegarde" }
        let age: String = FolderBackupRules.age(Date(timeIntervalSince1970: lastSuccess), now: Date(), calendar: Calendar.current)
        return "Dernière sauvegarde : \(age)"
    }

    @ViewBuilder
    private var filesSection: some View {
        if !files.isEmpty {
            PLTSectionHeader(title: "Restaurer")
            PLTListGroup {
                ForEach(files) { (file: FolderBackupFile) in
                    PLTRow(symbol: "doc.text", title: InstantanesView.dateText(file.date), showsChevron: true,
                           showsSeparator: file.id != files.last?.id, action: { load(file) })
                }
            }
            Text("Je garde les \(FolderBackupRules.keepRecent) dernières, puis une par mois.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var importSection: some View {
        PLTListGroup {
            PLTRow(symbol: "square.and.arrow.down", title: "Importer un fichier", subtitle: "Un export JSON de Life Tracker",
                   showsChevron: true, showsSeparator: false, action: { open(.file) })
        }
    }

    // MARK: Actions

    private func open(_ what: Picking) {
        picking = what
        showsPicker = true
    }

    private func reload() async {
        if !hasFolder {
            files = []
            return
        }
        let calendar: Calendar = Calendar.current
        let found: [FolderBackupFile]? = await Task.detached { () -> [FolderBackupFile]? in
            return try? FolderBackupService.list(calendar: calendar)
        }.value
        files = found ?? []
        if found == nil { errorMessage = FolderBackupService.message(for: FolderBackupError.accessLost) }
    }

    private func picked(_ result: Result<URL, Error>) {
        errorMessage = nil
        doneMessage = nil
        guard case .success(let url) = result else {
            errorMessage = "Je n'ai pas pu ouvrir ce que tu as choisi."
            return
        }
        switch picking {
        case .folder:
            do {
                try FolderBackupService.remember(folder: url)
                saveNow()
            } catch {
                errorMessage = "Je n'arrive pas à garder l'accès à ce dossier. Essaie avec un autre."
            }
        case .file:
            read(title: url.lastPathComponent) { () throws -> Data in try FolderBackupService.readPicked(url) }
        }
    }

    private func saveNow() {
        errorMessage = nil
        doneMessage = nil
        if DemoMode.shared.isOn {
            errorMessage = "Quitte d'abord le mode démo."
            return
        }
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        guard let document = try? UndoSnapshots.fullDocument(context: context, now: now), let data = try? DataExport.encode(document) else {
            errorMessage = "Je n'ai pas réussi à préparer la copie."
            return
        }
        isBusy = true
        Task { @MainActor in
            let problem: String? = await Task.detached { () -> String? in
                do {
                    try FolderBackupService.write(data, now: now, calendar: calendar)
                    return nil
                } catch {
                    return FolderBackupService.message(for: error)
                }
            }.value
            isBusy = false
            errorMessage = problem
            if problem == nil { doneMessage = "Copie écrite et relue, tout y est." }
            await reload()
        }
    }

    private func load(_ file: FolderBackupFile) {
        errorMessage = nil
        doneMessage = nil
        read(title: "Sauvegarde du \(InstantanesView.dateText(file.date))") { () throws -> Data in try FolderBackupService.read(file) }
    }

    private func read(title: String, _ source: @escaping @Sendable () throws -> Data) {
        isBusy = true
        Task { @MainActor in
            let result: Result<Data, Error> = await Task.detached { () -> Result<Data, Error> in
                return Result { try source() }
            }.value
            isBusy = false
            do {
                let document: ExportDocument = try DataExport.importDocument(try result.get())
                let current: ExportDocument = try UndoSnapshots.currentDocument(context: context, now: Date())
                pending = PendingRestore(title: title, document: document, preview: BackupMerge.preview(current: current, backup: document))
            } catch {
                errorMessage = FolderBackupService.message(for: error)
            }
        }
    }

    private func restore(_ document: ExportDocument, prefersBackup: Bool) {
        if DemoMode.shared.isOn {
            errorMessage = "Quitte d'abord le mode démo."
            return
        }
        do {
            try BackupRestorer.apply(document, prefersBackup: prefersBackup, context: context, undoCenter: undoCenter)
            doneMessage = "C'est fait. Ferme puis rouvre l'app pour que tous tes réglages reviennent."
        } catch {
            errorMessage = "La restauration n'a pas pu se faire, tes données n'ont pas changé."
        }
    }
}

/// Ce qui va changer, puis confirmation.
private struct BackupPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    let title: String
    let preview: BackupPreview
    let onConfirm: (Bool) -> Void
    @State private var prefersBackup: Bool = false

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Restaurer") {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                PLTListGroup {
                    PLTRow(title: "Dans le fichier", value: SnapshotFormat.summary(places: preview.backupPlaces, sessions: preview.backupSessions))
                    PLTRow(title: "Sessions à ajouter", value: "\(preview.newSessions)")
                    PLTRow(title: "Lieux à ajouter", value: "\(preview.newPlaces)")
                    PLTRow(title: "Contrats, planning, congés à ajouter", value: "\(preview.newOthers)", showsSeparator: false)
                }
                if !preview.changesNothing { changedCard }
                Text("Rien de ce que tu as maintenant n'est effacé. Je garde d'abord une copie de sécurité, et tu peux annuler juste après.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Button(preview.addsNothing && !prefersBackup ? "Récupérer notes et réglages" : "Restaurer") {
                    onConfirm(prefersBackup)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
    }

    private var changedCard: some View {
        PLTCard {
            Toggle("Remettre aussi les anciennes valeurs", isOn: $prefersBackup)
                .tint(palette.accent)
                .frame(minHeight: 44)
            Text("\(preview.changedSessions + preview.changedOthers) élément(s) ont changé depuis cette copie. Sans cette option, je garde ta version actuelle.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

/// Écran `icloud` : pourquoi pas de synchro iCloud, et ce qui marche à la place.
struct ICloudView: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @AppStorage(FolderBackupService.folderNameKey) private var folderName: String = ""
    @AppStorage(FolderBackupService.lastSuccessKey) private var lastSuccess: Double = 0

    var body: some View {
        PLTScreen(title: "iCloud") {
            PLTCard {
                Text(status)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("La synchro iCloud intégrée demande un compte développeur Apple payant. Cette version de l'app n'en a pas, donc je ne peux pas l'activer. À la place, je peux écrire une copie par jour dans un dossier de ton iCloud Drive.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            NavigationLink {
                FolderBackupView()
            } label: {
                PLTListGroup {
                    PLTRow(symbol: "folder.fill", title: folderName.isEmpty ? "Choisir un dossier iCloud Drive" : "Gérer la sauvegarde",
                           subtitle: folderName.isEmpty ? "30 secondes, une seule fois" : "Dossier « \(folderName) »", showsChevron: true, showsSeparator: false)
                }
            }
            .buttonStyle(.plain)
            if !modules.isActive("folder_backup") {
                PLTBanner(kind: .warning, title: "La copie automatique est coupée",
                          message: "Le module de sauvegarde dans un dossier est désactivé.",
                          actionTitle: "L'activer", action: { modules.setEnabled("folder_backup", true) })
            }
            Text("C'est iOS qui envoie le fichier vers iCloud ensuite. Je sais quand je l'ai écrit, pas quand il est arrivé. Ce n'est pas une synchro : deux téléphones ne se mettent pas à jour tout seuls.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var status: String {
        if folderName.isEmpty { return "Pas encore de copie" }
        if lastSuccess <= 0 { return "Dossier choisi, première copie à venir" }
        return "Dernière copie : \(FolderBackupRules.age(Date(timeIntervalSince1970: lastSuccess), now: Date(), calendar: Calendar.current))"
    }
}
