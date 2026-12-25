import SwiftUI

/// Cases cochées de la checklist de fin de contrat, gardées dans UserDefaults (par contrat). Rien d'important : ça ne bloque rien.
enum EndChecklistStore {
    private static func key(_ contractUID: UUID) -> String {
        return "plt.employment.checklist.\(contractUID.uuidString)"
    }

    static func checked(for contractUID: UUID) -> [String] {
        return UserDefaults.standard.stringArray(forKey: key(contractUID)) ?? []
    }

    static func save(_ ids: [String], for contractUID: UUID) {
        UserDefaults.standard.set(ids, forKey: key(contractUID))
    }
}

/// Feuille "Fin de contrat, les papiers" (prototype 50_emploi.html).
struct FinContratChecklistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let contractUID: UUID
    @State private var checked: [String] = []

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Papiers à demander") {
                PLTListGroup {
                    ForEach(ContractRules.endChecklist, id: \.id) { (item: EndChecklistItem) in
                        PLTRow(symbol: checked.contains(item.id) ? "checkmark.square.fill" : "square",
                               tone: checked.contains(item.id) ? .accent : .neutral,
                               title: item.title,
                               showsSeparator: item.id != ContractRules.endChecklist.last?.id,
                               action: { toggle(item.id) })
                            .accessibilityHint(item.purpose)
                            .accessibilityValue(checked.contains(item.id) ? "Coché" : "Pas coché")
                    }
                }
                Text("\(ContractRules.checklistDoneCount(checkedIDs: checked)) sur \(ContractRules.endChecklist.count)")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onAppear {
                checked = EndChecklistStore.checked(for: contractUID)
            }
        }
    }

    private func toggle(_ id: String) {
        if let index = checked.firstIndex(of: id) {
            checked.remove(at: index)
        } else {
            checked.append(id)
        }
        EndChecklistStore.save(checked, for: contractUID)
    }
}

/// Feuille "Indemnité de fin de contrat". Aucun calcul ici : à vérifier sur les sites officiels.
struct IndemniteInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Indemnité de fin de contrat") {
                PLTBanner(kind: .info,
                          title: "À vérifier",
                          message: "Pas toujours due, par exemple pour certains jobs saisonniers ou d'étudiant. L'app ne la calcule pas ici.")
                PLTListGroup {
                    source("service-public.fr", address: "https://www.service-public.fr")
                    source("code.travail.gouv.fr", address: "https://code.travail.gouv.fr")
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

    @ViewBuilder
    private func source(_ title: String, address: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                PLTRow(symbol: "link", title: title, value: "Ouvrir")
            }
            .buttonStyle(.pltRow)
        }
    }
}
