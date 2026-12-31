import SwiftUI
import SwiftData
import MapKit
import UIKit

/// Écran `lieu-ajout`. Présenté en feuille : il porte sa propre NavigationStack.
struct LieuAjoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(GeofenceService.self) private var geofence: GeofenceService?
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var contracts: [Contract]

    @State private var center: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    @State private var radius: Double = PlaceRules.defaultRadius
    @State private var name: String = ""
    @State private var type: PlaceType?
    @State private var address: String = ""
    @State private var positionChosen: Bool = false
    @State private var alsoWorksHere: Bool = false
    @State private var showsIssue: Bool = false
    @State private var saveFailed: Bool = false
    @State private var foundName: String?
    /// Arrêts déjà repérés, lus une fois à l'ouverture.
    @State private var detected: [PlaceProposal] = []
    @State private var selectedStop: DiscoveredPlace?

    private let initialType: PlaceType?
    private static let maxDetected: Int = 3

    init(initialType: PlaceType? = nil) {
        self.initialType = initialType
        _type = State(initialValue: initialType)
    }

    /// En grisé dans le champ : c'est le nom gardé si tu n'écris rien.
    private var suggestedName: String? {
        return PlaceViewRules.suggestedName(found: foundName, address: address, type: type, existingNames: places.map { $0.name })
    }

    private var finalName: String {
        let typed: String = PlaceRules.cleanedName(name)
        return typed.isEmpty ? (suggestedName ?? "") : typed
    }

    /// Premier point manquant, revérifié à chaque frappe.
    private var issue: PlaceViewRules.DraftIssue? {
        // Sans type ni nom, c'est le type qui manque : le nom en découle.
        if positionChosen && type == nil && finalName.isEmpty { return .type }
        return PlaceViewRules.draftIssue(positionChosen: positionChosen, name: finalName,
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
                if !detected.isEmpty { detectedSection }
                PlacePositionEditor(center: $center, radius: $radius, address: $address, positionChosen: $positionChosen,
                                    foundName: $foundName, others: places.map { PlaceMapItem($0) }, tone: type?.tone ?? .accent,
                                    startsAtUser: true)
                typeSection
                PLTTextField(suggestedName ?? "Nom du lieu", text: $name)
                    .textInputAutocapitalization(.sentences)
                    .textFieldStyle(.plt)
                    .accessibilityLabel("Nom du lieu")
                if positionChosen && type != nil {
                    PlaceNameChips(type: type, current: finalName, address: address, latitude: center.latitude, longitude: center.longitude,
                                   existing: places.map { $0.name }, employer: PlaceEmployer.name(for: nil, contracts: contracts)) { (picked: String) in
                        name = picked
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(hasDraft)
        .onAppear { readDetected() }
        .sheet(item: $selectedStop, onDismiss: { readDetected() }) { (stop: DiscoveredPlace) in
            if let discovery = geofence?.discovery {
                DiscoveredPlaceCard(candidate: stop, discovery: discovery, contractPlaceUIDs: contractPlaceUIDs,
                                    initialType: initialType, onSaved: { dismiss() })
            }
        }
    }

    // MARK: Lieux repérés

    private var contractPlaceUIDs: Set<UUID> {
        return Set(contracts.flatMap { (c: Contract) -> [UUID] in return c.placeUIDs })
    }

    private var detectedSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Lieux repérés")
            PLTListGroup {
                ForEach(detected) { (proposal: PlaceProposal) in
                    PLTRow(place: icon(proposal), family: PlaceIcons.family(icon(proposal), type: proposal.guess?.type ?? .autre),
                           title: proposal.title, subtitle: proposal.facts.first, showsChevron: true,
                           showsSeparator: proposal.id != detected.last?.id, action: { selectedStop = proposal.stop })
                }
            }
        }
    }

    private func icon(_ proposal: PlaceProposal) -> PlaceIcon {
        return PlaceIcons.icon(stop: proposal.stop, guess: proposal.guess?.type)
    }

    /// Le type demandé d'abord : « Ajouter un lieu de taf » montre le taf repéré en premier.
    private func readDetected() {
        guard let discovery = geofence?.discovery else { return }
        let now: Date = Date()
        let reading: PlaceReading = discovery.reading(places: places, contractPlaceUIDs: contractPlaceUIDs, now: now)
        let stops: [DiscoveredPlace] = reading.plan.suggestions.map { (i: PlaceSuggestionItem) -> DiscoveredPlace in return i.suggestion }
        let all: [PlaceProposal] = PlaceProposalRules.proposals(suggestions: stops, decisions: reading.decisions, here: nil, spot: nil, hint: nil,
                                                                missing: [initialType].compactMap { (t: PlaceType?) -> PlaceType? in return t },
                                                                now: now, calendar: Calendar.current)
        detected = Array(all.prefix(LieuAjoutView.maxDetected))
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
        let place = Place(name: finalName,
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
    let place: PlaceIcon?
    let family: PlaceIconFamily
    let tone: PLTTone
    let title: String
    let subtitle: String?
    let value: String?
    let selected: Bool
    let showsSeparator: Bool
    let accessibilityText: String?
    let action: () -> Void

    init(symbol: String? = nil,
         place: PlaceIcon? = nil,
         family: PlaceIconFamily = .autre,
         tone: PLTTone = .accent,
         title: String,
         subtitle: String? = nil,
         value: String? = nil,
         selected: Bool,
         showsSeparator: Bool = true,
         accessibilityText: String? = nil,
         action: @escaping () -> Void) {
        self.symbol = symbol
        self.place = place
        self.family = family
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
                if let place = place {
                    PlaceIconBadge(place, family: family)
                } else if let symbol = symbol {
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
        .accessibilityLabel(accessibilityText ?? combinedLabel)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}
