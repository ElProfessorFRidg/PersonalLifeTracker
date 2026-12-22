import SwiftUI
import SwiftData
import MapKit
import UIKit

/// Écran `lieu-ajout`. Présenté en feuille : il porte sa propre NavigationStack.
struct LieuAjoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Query(sort: \Place.name) private var places: [Place]

    @State private var center: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    @State private var radius: Double = PlaceRules.defaultRadius
    @State private var name: String = ""
    @State private var type: PlaceType?
    @State private var address: String = ""
    @State private var positionChosen: Bool = false
    @State private var alsoWorksHere: Bool = false
    @State private var showsIssue: Bool = false
    @State private var saveFailed: Bool = false

    private let locateOnOpen: Bool

    init(locateOnOpen: Bool = false, initialType: PlaceType? = nil) {
        self.locateOnOpen = locateOnOpen
        _type = State(initialValue: initialType)
    }

    /// Premier point manquant, revérifié à chaque frappe.
    private var issue: PlaceViewRules.DraftIssue? {
        return PlaceViewRules.draftIssue(positionChosen: positionChosen, name: name,
                                         existingNames: places.map { $0.name }, hasType: type != nil)
    }

    private var hasDraft: Bool {
        return !PlaceRules.cleanedName(name).isEmpty || !PlaceRules.cleanedName(address).isEmpty
    }

    private var message: String? {
        if saveFailed { return "Lieu pas enregistré. Réessaie." }
        return showsIssue ? issue?.message : nil
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Nouveau lieu") {
                PlacePositionEditor(center: $center, radius: $radius, address: $address, positionChosen: $positionChosen,
                                    others: places.map { PlaceMapItem($0) }, tone: type?.tone ?? .accent,
                                    startsAtUser: true, asksPermission: locateOnOpen)
                TextField("Nom du lieu", text: $name)
                    .textInputAutocapitalization(.sentences)
                    .textFieldStyle(.plt)
                    .accessibilityLabel("Nom du lieu")
                typeSection
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(hasDraft)
    }

    private var bar: some View {
        PLTActionBar {
            if let message = message {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.danger)
            }
            Button("Enregistrer ce lieu") { save() }
                .buttonStyle(.pltPrimary)
        }
    }

    // MARK: Type

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Type")
            DOFlowLayout {
                ForEach(PlaceType.allCases) { (placeType: PlaceType) in
                    DOPill(title: placeType.title, isOn: type == placeType) {
                        type = placeType
                        if placeType != .courses { alsoWorksHere = false }
                    }
                }
            }
            if type == .courses {
                Toggle("J'y travaille aussi", isOn: $alsoWorksHere)
                    .tint(palette.accent)
                    .frame(minHeight: 44)
            }
            if let type = type {
                DOMention(text: type.usageDescription(alsoWorksHere: alsoWorksHere))
            }
        }
    }

    // MARK: Actions

    private func save() {
        showsIssue = true
        saveFailed = false
        if let found = issue {
            UIAccessibility.post(notification: .announcement, argument: found.message)
            return
        }
        guard let type = type else { return }
        guard PlaceRules.isRadiusValid(radius),
              PlaceRules.isValidCoordinate(latitude: center.latitude, longitude: center.longitude) else {
            saveFailed = true
            return
        }
        let place = Place(name: PlaceRules.cleanedName(name),
                          type: type,
                          latitude: center.latitude,
                          longitude: center.longitude,
                          radius: radius,
                          address: address.trimmingCharacters(in: .whitespacesAndNewlines),
                          alsoWorksHere: type == .courses ? alsoWorksHere : false)
        context.insert(place)
        do {
            try context.save()
            dismiss()
        } catch {
            context.delete(place)
            saveFailed = true
        }
    }
}

/// Ligne de choix unique (radio) comme `role="radio"` de la maquette : tuile d'icône, titre, sous-titre, valeur et coche.
/// À placer dans un PLTListGroup.
struct PLTRadioRow: View {
    @Environment(\.palette) private var palette
    let symbol: String?
    let tone: PLTTone
    let title: String
    let subtitle: String?
    let value: String?
    let selected: Bool
    let showsSeparator: Bool
    let accessibilityText: String?
    let action: () -> Void

    init(symbol: String? = nil,
         tone: PLTTone = .accent,
         title: String,
         subtitle: String? = nil,
         value: String? = nil,
         selected: Bool,
         showsSeparator: Bool = true,
         accessibilityText: String? = nil,
         action: @escaping () -> Void) {
        self.symbol = symbol
        self.tone = tone
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.selected = selected
        self.showsSeparator = showsSeparator
        self.accessibilityText = accessibilityText
        self.action = action
    }

    private var combinedLabel: String {
        let parts: [String?] = [title, subtitle, value]
        return parts.compactMap { (part: String?) -> String? in part }.joined(separator: ", ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.m) {
                if let symbol = symbol {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tone.color(palette))
                        .frame(width: 36, height: 36)
                        .background(tone.soft(palette), in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: Theme.Spacing.s)
                if let value = value {
                    Text(value)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                }
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? palette.accent : palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if showsSeparator {
                    Rectangle()
                        .fill(palette.separator)
                        .frame(height: 0.5)
                        .padding(.leading, Theme.Spacing.m)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText ?? combinedLabel)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}
