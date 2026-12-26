import SwiftUI
import SwiftData

/// Feuille d'ajout ou de modification d'un employeur (nom, couleur). Les lieux se rattachent dans le contrat.
struct EmployeurEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    let employer: Employer?

    @Query(sort: \Place.name) private var places: [Place]
    @Query private var employers: [Employer]
    @State private var name: String
    @State private var colorKey: String
    @State private var saveFailed: Bool = false
    @State private var showDelete: Bool = false
    @State private var isClosed: Bool = false

    init(employer: Employer?) {
        self.employer = employer
        _name = State(initialValue: employer?.name ?? "")
        _colorKey = State(initialValue: employer?.colorHex ?? "work")
    }

    private var trimmedName: String {
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canDelete: Bool {
        guard let employer = employer else { return false }
        return employer.contracts.isEmpty
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: employer == nil ? "Nouvel employeur" : "Ton employeur") {
                nameSection
                colorSection
                if saveFailed {
                    PLTBanner(kind: .error, title: "Oups, ça a pas marché.", message: "Rien n'a été enregistré. Réessaie ?")
                }
                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
                    .disabled(trimmedName.isEmpty)
                if canDelete {
                    Button("Supprimer cet employeur", role: .destructive) { showDelete = true }
                        .buttonStyle(.pltText)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .confirmationDialog("Supprimer cet employeur ?", isPresented: $showDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { deleteEmployer() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Il n'a aucun contrat. Tes sessions ne bougent pas.")
            }
        }
    }

    /// Les lieux de taf qui n'ont pas encore leur employeur.
    private var freePlaces: [String] {
        return places.filter { $0.type == .taf }.map { $0.name }.filter { (n: String) -> Bool in !employers.contains { FieldHints.isSame($0.name, n) } }
    }

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Nom de l'employeur")
            PLTTextField("Nom de l'employeur", text: $name)
                .textInputAutocapitalization(.sentences)
                .textFieldStyle(.plt)
                .accessibilityLabel("Nom de l'employeur")
            if employer == nil { PLTHints(text: $name, known: freePlaces) }
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Couleur")
            HStack(spacing: Theme.Spacing.m) {
                ForEach(EmployerColorChoice.all) { choice in
                    Button {
                        colorKey = choice.key
                    } label: {
                        Circle()
                            .fill(choice.tone.color(palette))
                            .frame(width: 44, height: 44)
                            .overlay {
                                if colorKey == choice.key {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.bold))
                                        .foregroundStyle(palette.surface)
                                }
                            }
                    }
                    .buttonStyle(.pltTap)
                    .accessibilityLabel(choice.title)
                    .accessibilityAddTraits(colorKey == choice.key ? .isSelected : [])
                }
            }
        }
    }

    private func save() {
        if trimmedName.isEmpty || isClosed { return }
        if let existing = employer {
            existing.name = trimmedName
            existing.colorHex = colorKey
        } else {
            let created: Employer = Employer(name: trimmedName)
            created.colorHex = colorKey
            context.insert(created)
        }
        do {
            try context.save()
            isClosed = true
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }

    private func deleteEmployer() {
        guard let existing = employer, !isClosed else { return }
        if EmploiActions.delete(existing, context: context, undo: undoCenter) {
            isClosed = true
            dismiss()
        } else {
            saveFailed = true
        }
    }
}
