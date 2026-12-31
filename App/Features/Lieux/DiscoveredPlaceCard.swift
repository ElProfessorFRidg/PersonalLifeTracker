import SwiftUI
import MapKit
import SwiftData

struct DiscoveredPlaceCard: View {
    let candidate: DiscoveredPlace
    let discovery: PlaceDiscovery
    var contractPlaceUIDs: Set<UUID> = []
    /// Type demandé par l'écran d'avant, choisi d'avance.
    var initialType: PlaceType? = nil
    var onSaved: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(GeofenceService.self) private var geofence: GeofenceService?
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var type: PlaceType?
    @State private var name = ""
    @State private var alsoWorksHere = false
    @State private var saveFailed = false
    @State private var lookupResult: Bool?
    @State private var showsVisits = false
    @State private var lookupAttempt = 0
    @Query private var places: [Place]
    @Query private var contracts: [Contract]

    private var currentCandidate: DiscoveredPlace {
        discovery.current(candidate)
    }

    var body: some View {
        let current = currentCandidate
        let decision: PlaceKindDecision = discovery.identification(for: current, places: places,
                                                                  contractPlaceUIDs: contractPlaceUIDs)

        PlanningFormSheet(title: "Vérifier le lieu", actionTitle: "Enregistrer le lieu", isEnabled: type != nil, action: { save(current) }) {
            locationSection(current)
            identificationSection(decision, venueType: current.context?.category, current: current)
            typeSection
            if !current.arrivals.isEmpty { visitSection(current) }
            if saveFailed {
                PLTBanner(kind: .error, title: "Lieu non enregistré",
                          message: discovery.confirmationError ?? "Vérifie le nom et réessaie.")
            }
            Button("Ignorer ce lieu", role: .destructive) { ignore(current) }
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity)
        }
        .onAppear {
            guard type == nil else { return }
            type = initialType ?? (decision.verdict == .confident ? decision.leaning : nil)
        }
        .task(id: lookupAttempt) {
            lookupResult = nil
            let succeeded = await discovery.enrich(currentCandidate)
            if !Task.isCancelled {
                lookupResult = succeeded
            }
        }
    }

    private func locationSection(_ current: DiscoveredPlace) -> some View {
        let coordinate = CLLocationCoordinate2D(latitude: current.latitude, longitude: current.longitude)
        let icon: PlaceIcon = PlaceIcons.icon(stop: current, guess: type)

        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: coordinate, latitudinalMeters: 350, longitudinalMeters: 350)),
                interactionModes: []) {
                Annotation("Arrêt détecté", coordinate: coordinate, anchor: .bottom) {
                    PlacePin(icon, family: PlaceIcons.family(icon, type: type ?? .autre))
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Carte de l'arrêt détecté")
            .accessibilityValue(current.context?.address ?? coordinateAccessibilityValue(coordinate))

            PLTCard {
                Label(current.context?.name ?? "Position de l'arrêt", systemImage: "mappin.circle.fill")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let address = current.context?.address {
                    Text(address)
                        .font(.subheadline)
                        .textSelection(.enabled)
                }
                if lookupResult == nil && current.context == nil {
                    ProgressView("Recherche dans Plans…")
                        .font(.footnote)
                } else if current.context?.address == nil && current.context?.name == nil {
                    Text(lookupResult == true
                         ? "Pas d'adresse trouvée."
                         : "Recherche d'adresse échouée.")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    if lookupResult == false {
                        Button("Relancer la recherche") { lookupAttempt += 1 }
                            .font(.subheadline)
                            .frame(minHeight: 44)
                    }
                }
                DOMention(text: "Position envoyée à Apple Plans pour l'adresse.")
            }
        }
    }

    private func coordinateAccessibilityValue(_ coordinate: CLLocationCoordinate2D) -> String {
        let latitude = coordinate.latitude.formatted(.number.precision(.fractionLength(4)))
        let longitude = coordinate.longitude.formatted(.number.precision(.fractionLength(4)))
        return "Latitude \(latitude), longitude \(longitude)"
    }

    private func identificationSection(_ decision: PlaceKindDecision, venueType: PlaceType?, current: DiscoveredPlace) -> some View {
        let buildings: Int = current.mergedIDs?.count ?? 1
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if buildings > 1 {
                DOMention(text: "\(buildings) arrêts voisins réunis en un lieu.")
            }
            if decision.verdict == .confident, let guess = decision.leaning {
                PLTCard {
                    Label("\(guess.title) probable", systemImage: guess.symbolName)
                        .font(.headline)
                        .foregroundStyle(guess.tone.color(palette))
                    factLines(decision)
                    if guess == .taf && venueType == .courses && !(type == .courses && alsoWorksHere) {
                        Button("Je travaille et je fais mes courses ici") {
                            type = .courses
                            alsoWorksHere = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                    }
                    if type != guess {
                        Button("Choisir « \(guess.title) »") { type = guess }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                }
            } else {
                PLTCard {
                    Label(decision.question, systemImage: "questionmark.circle")
                        .font(.headline)
                    factLines(decision)
                    answerLayout {
                        answerButton("Mon taf", isOn: type == .taf) { type = .taf; alsoWorksHere = false }
                        answerButton("Mon école", isOn: type == .cours) { type = .cours; alsoWorksHere = false }
                        answerButton("Domicile", isOn: type == .domicile) { type = .domicile; alsoWorksHere = false }
                    }
                    answerButton("Aucun, juste un endroit", isOn: false) { ignore(current) }
                }
            }
        }
    }

    /// « 4 créneaux sur 5 correspondent », « Plans : école » : les preuves, en chiffres.
    private func factLines(_ decision: PlaceKindDecision) -> some View {
        ForEach(decision.facts, id: \.self) { (fact: String) in
            Text(fact)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var answerLayout: AnyLayout {
        return typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
    }

    private func answerButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isOn ? palette.accentOn : palette.accent)
                .background(isOn ? palette.accent : palette.accentSoft,
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func visitSection(_ current: DiscoveredPlace) -> some View {
        let now = Date()
        let arrivals = PlaceDiscoveryRules.freshArrivals(current, now: now).sorted(by: >)
        let visits = discovery.observations(for: current, now: now)
        let count = arrivals.count
        let title = count == 1 ? "1 passage repéré" : "\(count) passages repérés"

        return PLTCard {
            DisclosureGroup(isExpanded: $showsVisits) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(arrivals, id: \.self) { arrival in
                        let departure = visits.first { $0.arrival == arrival }?.departure
                        HStack(alignment: .firstTextBaseline) {
                            Text(PlaceFormat.dayLabel(arrival, now: now, calendar: .current))
                            Spacer(minLength: Theme.Spacing.s)
                            Text(visitHours(arrival: arrival, departure: departure, now: now))
                                .multilineTextAlignment(.trailing)
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, Theme.Spacing.s)
            } label: {
                Text(title)
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: showsVisits)
        }
    }

    private func visitHours(arrival: Date, departure: Date?, now: Date) -> String {
        let calendar = Calendar.current
        let start = Formatting.clock(arrival, calendar: calendar)
        guard let departure else { return "\(start) · Départ inconnu" }
        let end = Formatting.clock(departure, calendar: calendar)
        if calendar.isDate(arrival, inSameDayAs: departure) {
            return "\(start) à \(end)"
        }
        let day = PlaceFormat.dayLabel(departure, now: now, calendar: calendar)
        return "\(start) à \(end) (\(day))"
    }

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Type et nom")

            PLTCard {
                PlaceCategoryPicker(type: $type, alsoWorksHere: $alsoWorksHere)
                PLTTextField(currentCandidate.context?.name ?? "Nom du lieu (facultatif)", text: $name)
                    .textContentType(.organizationName)
                    .textFieldStyle(.plt)
                    .accessibilityLabel("Nom du lieu")
                    .frame(minHeight: 44)
                if let chosen = type {
                    let current: DiscoveredPlace = currentCandidate
                    PlaceNameChips(type: chosen, current: name, address: current.context?.address ?? "", latitude: current.latitude, longitude: current.longitude,
                                   existing: places.map { $0.name }, employer: PlaceEmployer.name(for: nil, contracts: contracts)) { (picked: String) in
                        name = picked
                    }
                }
            }
        }
    }

    private func ignore(_ current: DiscoveredPlace) {
        PlaceFixActions.ignore(current, discovery: discovery, undo: undoCenter)
        dismiss()
    }

    private func save(_ current: DiscoveredPlace) {
        guard let type else { return }
        if PlaceFixActions.confirm(current, type: type, name: name, alsoWorksHere: alsoWorksHere, context: context,
                                   undo: undoCenter, geofence: geofence, discovery: discovery) {
            dismiss()
            onSaved?()
        } else {
            saveFailed = true
        }
    }
}

struct PlaceCategoryPicker: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var type: PlaceType?
    @Binding var alsoWorksHere: Bool

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            PLTPickerRow("Type de lieu", selection: $type) {
                Text("À choisir").tag(nil as PlaceType?)
                ForEach(PlaceType.allCases) { (placeType: PlaceType) in
                    Label(placeType.title, systemImage: placeType.symbolName).tag(Optional(placeType))
                }
            }
            if type == .courses {
                Toggle("J'y travaille aussi", isOn: $alsoWorksHere)
                    .frame(minHeight: 44)
                    .transition(.opacity)
            }
            if let type {
                DOMention(text: type.usageDescription(alsoWorksHere: alsoWorksHere))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: type)
        .onChange(of: type) { _, newType in
            if newType != .courses { alsoWorksHere = false }
        }
    }
}

extension PlaceType {
    func usageDescription(alsoWorksHere: Bool = false) -> String {
        switch self {
        case .taf:
            return "Compté dans tes heures de taf."
        case .cours:
            return "Compté à part du taf."
        case .courses where alsoWorksHere:
            return "Taf ou courses : trié selon la durée et ton planning."
        case .courses, .domicile, .sport, .sortie, .autre:
            return "Pas compté dans tes heures."
        }
    }
}
