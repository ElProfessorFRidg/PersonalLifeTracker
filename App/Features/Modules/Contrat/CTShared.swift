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

    var body: some View {
        Picker("Employeur", selection: $selection) {
            Text("Aucun").tag(UUID?.none)
            ForEach(employers) { e in
                Text(e.name).tag(UUID?.some(e.id))
            }
        }
        .frame(minHeight: 44)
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
                .font(.footnote)
                .frame(minHeight: 44, alignment: .leading)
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
