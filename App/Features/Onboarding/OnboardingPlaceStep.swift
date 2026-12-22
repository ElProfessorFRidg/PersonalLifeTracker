import SwiftUI
import SwiftData

/// Résumé du premier lieu créé, gardé par l'onboarding pour le récap.
struct OnboardingPlaceSummary: Equatable {
    let name: String
    let typeTitle: String
    let radius: Double
}

/// Étape 6 : premier lieu (Taf ou Cours) à la position actuelle. Passable.
struct OnboardingPlaceStep: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    let permissions: PermissionRequester
    let created: OnboardingPlaceSummary?
    let onCreated: (OnboardingPlaceSummary) -> Void
    let onContinue: () -> Void

    /// Nil tant que la première question n'a pas de réponse.
    @State private var type: PlaceType? = nil
    @State private var name: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMessage: String = ""
    @FocusState private var nameFocused: Bool

    private var hasLocation: Bool {
        return permissions.location == .whenInUse || permissions.location == .always
    }

    private var trimmedName: String {
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    var body: some View {
        if let place = created {
            doneView(place)
        } else if !hasLocation {
            OnboardingPage(symbol: "mappin.slash", kind: .warning, title: "Ton premier lieu",
                           lead: "Sans localisation, ajoute-le plus tard depuis Lieux.", actionTitle: "Continuer", action: onContinue)
        } else if let chosen = type {
            nameView(chosen)
        } else {
            typeView
        }
    }

    /// Première question : la réponse fait avancer, « Plus tard » laisse la découverte automatique.
    private var typeView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                OnboardingHero(symbol: "mappin.and.ellipse", kind: .accent)
                OnboardingTitle(title: "Tu es où, là ?")
                PLTListGroup {
                    PLTRow(symbol: "briefcase.fill", tone: .work, title: "Mon taf", showsChevron: true, action: { type = .taf })
                    PLTRow(symbol: "graduationcap.fill", tone: .study, title: "Ma fac ou mon lycée", showsChevron: true,
                           action: { type = .cours })
                    PLTRow(symbol: "clock", title: "Ailleurs, je l'ajoute plus tard", showsChevron: true, showsSeparator: false,
                           action: onContinue)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.l)
        }
    }

    private func nameView(_ chosen: PlaceType) -> some View {
        OnboardingPage(symbol: chosen == .cours ? "graduationcap.fill" : "briefcase.fill", title: "Il s'appelle comment ?",
                       actionTitle: isSaving ? "Recherche de ta position..." : "Ajouter ce lieu",
                       isActionEnabled: trimmedName.count >= 2 && !isSaving, action: { save(chosen) }) {
            PLTTextField("Nom du lieu", text: $name)
                .focused($nameFocused)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .textFieldStyle(.plt)
                .accessibilityLabel("Nom du lieu")
            Text("Placé là où tu es, zone de \(Int(PlaceRules.defaultRadius)) m.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            if !errorMessage.isEmpty {
                PLTBanner(kind: .error, title: "Le lieu n'a pas pu être ajouté", message: errorMessage)
            }
            Button(chosen == .cours ? "Ce n'est pas mes cours" : "Ce n'est pas mon taf") { type = nil }
                .buttonStyle(.pltText)
                .disabled(isSaving)
        }
    }

    private func doneView(_ place: OnboardingPlaceSummary) -> some View {
        OnboardingPage(symbol: "checkmark", kind: .ok, title: "Lieu ajouté", actionTitle: "Continuer", action: onContinue) {
            PLTListGroup {
                PLTRow(symbol: place.typeTitle == PlaceType.cours.title ? "graduationcap.fill" : "briefcase.fill",
                       tone: place.typeTitle == PlaceType.cours.title ? .study : .work,
                       title: place.name,
                       subtitle: "\(place.typeTitle), zone de \(Int(place.radius)) m",
                       showsSeparator: false)
            }
        }
    }

    private func save(_ chosenType: PlaceType) {
        let cleanName: String = trimmedName
        nameFocused = false
        errorMessage = ""
        isSaving = true
        Task { @MainActor in
            let coordinate: PermissionCoordinate? = await permissions.currentCoordinate()
            guard let coordinate = coordinate else {
                isSaving = false
                errorMessage = "Position introuvable. Essaie dehors."
                return
            }
            let place: Place = Place(name: cleanName, type: chosenType,
                                     latitude: coordinate.latitude, longitude: coordinate.longitude)
            context.insert(place)
            do {
                try context.save()
                isSaving = false
                onCreated(OnboardingPlaceSummary(name: cleanName, typeTitle: chosenType.title, radius: place.radius))
            } catch {
                context.delete(place)
                isSaving = false
                errorMessage = "Une erreur est survenue en enregistrant. Réessaie."
            }
        }
    }
}
