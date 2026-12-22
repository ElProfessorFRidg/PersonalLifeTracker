import SwiftUI

/// Petites briques partagées par les écrans "Contrat et parcours".
struct CTDeleteButton: View {
    let what: String
    let delete: () -> Void
    @State var asking: Bool = false

    var body: some View {
        Button(role: .destructive) { asking = true } label: {
            Image(systemName: "trash").frame(width: 44, height: 44)
        }
        .accessibilityLabel("Supprimer \(what)")
        .confirmationDialog("Supprimer \(what) ?", isPresented: $asking, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive, action: delete)
            Button("Annuler", role: .cancel) { }
        }
    }
}

struct CTEmployerPicker: View {
    let employers: [EmployerFact]
    @Binding var selection: UUID?
    var title: String = "Employeur"
    var noneTitle: String = "Aucun"

    var body: some View {
        PLTPickerRow(title, selection: $selection) {
            Text(noneTitle).tag(UUID?.none)
            ForEach(employers) { e in
                Text(e.name).tag(UUID?.some(e.id))
            }
        }
    }
}

/// Formulaire d'ajout replié : un bouton, puis la carte de saisie avec « Annuler ».
struct CTAddForm<Content: View>: View {
    private let title: String
    private let isPrimary: Bool
    @Binding private var isOpen: Bool
    private let content: Content

    init(_ title: String, isOpen: Binding<Bool>, isPrimary: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.isPrimary = isPrimary
        self._isOpen = isOpen
        self.content = content()
    }

    var body: some View {
        if isOpen {
            PLTCard {
                HStack {
                    Text(title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Theme.Spacing.s)
                    Button("Annuler") { isOpen = false }
                }
                content
            }
        } else if isPrimary {
            opener.buttonStyle(.pltPrimary)
        } else {
            opener.buttonStyle(.pltSecondary)
        }
    }

    private var opener: some View {
        Button { isOpen = true } label: {
            Label(title, systemImage: "plus")
        }
    }
}

/// Menu « … » au bout d'une ligne de liste.
struct CTRowMenu<Content: View>: View {
    @Environment(\.palette) private var palette
    private let what: String
    private let content: Content

    init(_ what: String, @ViewBuilder content: () -> Content) {
        self.what = what
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(palette.accent)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions pour \(what)")
    }
}

/// État vide en une ligne, avec au plus un bouton.
struct CTEmpty: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(palette.accent)
                .frame(width: 64, height: 64)
                .background(palette.accentSoft, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
                    .buttonStyle(.pltPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.l)
    }
}

/// Détail long mais utile (limites d'un calcul, règle de droit), derrière un libellé court.
struct CTInfoButton: View {
    let title: String
    let text: String
    @State private var isShown: Bool = false

    var body: some View {
        Button { isShown = true } label: {
            Label(title, systemImage: "info.circle")
        }
        .buttonStyle(.pltText)
        .alert(title, isPresented: $isShown) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(text)
        }
    }
}

struct CTNote: View {
    @Environment(\.palette) var palette
    let text: String

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(palette.textSecondary)
    }
}

struct CTSourceLink: View {
    let source: ContratSource

    var body: some View {
        if let url = URL(string: source.url) {
            Link("Source : \(source.title)", destination: url)
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Lecture de réglages utilisable hors des vues (messages d'Accueil).
enum CTPrefs {
    static func birthDate() -> Date? {
        let stamp: Double = UserDefaults.standard.double(forKey: "plt.age_rules.birth")
        return stamp == 0 ? nil : Date(timeIntervalSince1970: stamp)
    }
}
