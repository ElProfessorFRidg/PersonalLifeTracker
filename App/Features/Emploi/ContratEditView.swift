import SwiftUI
import SwiftData

/// Feuille d'ajout ou de modification d'un contrat. `draft` sert au renouvellement et au passage en CDI (infos reprises).
struct ContratEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0

    let employer: Employer
    let contract: Contract?

    @State private var kind: ContractKind
    @State private var startDate: Date
    @State private var hasEnd: Bool
    @State private var endDate: Date
    /// Valeurs déjà connues, en grisé dans les champs : un champ laissé vide les garde.
    private let knownHours: Double
    private let knownRate: Double?
    @State private var hoursText: String = ""
    @State private var rateText: String = ""
    @State private var hasTrial: Bool
    @State private var trialEnd: Date
    @State private var placeUIDs: Set<UUID>
    @State private var saveFailed: Bool = false
    @State private var showDelete: Bool = false
    @State private var showNewPlace: Bool = false
    @State private var isClosed: Bool = false
    /// Nouvelles heures sur un contrat déjà bien commencé : à partir de quand. Faux : depuis le début, c'était une erreur.
    @State private var isAmended: Bool = true
    @State private var amendedFrom: Date

    /// `places` : les lieux du nouveau contrat, s'ils sont déjà connus.
    init(employer: Employer, contract: Contract?, draft: ContractDraft?, places known: Set<UUID>? = nil) {
        self.employer = employer
        self.contract = contract
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        var k: ContractKind = .cdi
        var start: Date = today
        var end: Date? = nil
        var hours: Double = 0
        var rate: Double? = nil
        var trial: Date? = nil
        var uids: Set<UUID> = []
        if let c = contract {
            k = c.kind
            start = c.startDate
            end = c.endDate
            hours = c.weeklyHours
            rate = c.hourlyGrossRate
            trial = c.trialEndDate
            uids = Set(c.placeUIDs)
        } else if let d = draft {
            k = d.kind
            start = d.startDate
            end = d.endDate
            hours = d.weeklyHours
            rate = d.hourlyGrossRate
            // Le contrat précédent a les mêmes lieux : on les reprend.
            let previous: Contract? = employer.contracts.sorted { (a: Contract, b: Contract) -> Bool in
                return a.startDate > b.startDate
            }.first
            uids = known ?? Set(previous?.placeUIDs ?? [])
        }
        _kind = State(initialValue: k)
        _startDate = State(initialValue: start)
        _hasEnd = State(initialValue: end != nil)
        _endDate = State(initialValue: end ?? (calendar.date(byAdding: .day, value: 90, to: start) ?? start))
        knownHours = hours
        knownRate = rate
        _hasTrial = State(initialValue: trial != nil)
        _trialEnd = State(initialValue: trial ?? (calendar.date(byAdding: .day, value: 14, to: start) ?? start))
        _placeUIDs = State(initialValue: uids)
        _amendedFrom = State(initialValue: HoursChange.proposedStart(contractStart: start, now: Date(), calendar: calendar))
    }

    /// D'autres heures sur un contrat en cours depuis plus de deux semaines : le passé peut garder les siennes.
    private var asksSince: Bool {
        guard let c = contract, knownHours > 0, hours > 0, hours != knownHours else { return false }
        return HoursChange.proposedStart(contractStart: c.startDate, now: Date(), calendar: Calendar.current) > Calendar.current.startOfDay(for: c.startDate)
            && (c.endDate.map { $0 >= Calendar.current.startOfDay(for: Date()) } ?? true)
    }

    /// Le lendemain du début au plus tôt, la fin du contrat au plus tard.
    private var amendRange: ClosedRange<Date> {
        let first: Date = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: contract?.startDate ?? startDate)) ?? startDate
        return first...max(first, contract?.endDate ?? Date.distantFuture)
    }

    // MARK: Valeurs saisies

    private var hours: Double {
        if hoursText.trimmingCharacters(in: .whitespaces).isEmpty { return knownHours }
        return EmploiFormat.parseDecimal(hoursText) ?? -1
    }

    private var isRateEmpty: Bool { return rateText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// SMIC proposé en grisé pour un nouveau contrat sans taux connu.
    private var smic: Decimal? {
        guard contract == nil, knownRate == nil, modules.isActive("pay"), EmploiContrat.canProposeSmic(kind) else { return nil }
        return SmicReference.resolved(overrideValue: smicOverride > 0 ? smicOverride : nil).hourlyGross
    }

    /// 0 retire le taux.
    private var rate: Double? {
        if isRateEmpty { return knownRate }
        guard let value = EmploiFormat.parseDecimal(rateText), value != 0 else { return nil }
        return value
    }

    private var rateTextUnreadable: Bool {
        let trimmed: String = rateText.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && EmploiFormat.parseDecimal(rateText) == nil
    }

    private var issues: [ContractIssue] {
        return ContractRules.validate(kind: kind,
                                      start: startDate,
                                      end: hasEnd ? endDate : nil,
                                      weeklyHours: hours,
                                      trialEnd: hasTrial ? trialEnd : nil,
                                      hourlyRate: rate,
                                      calendar: Calendar.current)
    }

    private var canSave: Bool {
        return !ContractRules.hasBlockingIssue(issues) && !rateTextUnreadable
    }

    private var workPlaces: [Place] {
        return places.filter { (p: Place) -> Bool in p.type == .taf }
    }

    // MARK: Corps

    var body: some View {
        NavigationStack {
            PLTScreen(title: contract == nil ? "Nouveau contrat" : "Ton contrat") {
                datesSection
                hoursSection
                trialSection
                placesSection
                issuesSection
                if saveFailed {
                    PLTBanner(kind: .error, title: "Oups, ça a pas marché.", message: "Le contrat n'a pas été enregistré.")
                }
                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
                    .disabled(!canSave)
                if contract != nil {
                    Button("Supprimer ce contrat", role: .destructive) { showDelete = true }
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
            .sheet(isPresented: $showNewPlace) {
                LieuAjoutView(initialType: .taf)
            }
            .onChange(of: workPlaces.map { $0.uid }) { (old: [UUID], new: [UUID]) in
                // Le lieu qui vient d'être ajouté d'ici est celui du contrat.
                if old.isEmpty { placeUIDs.formUnion(new) }
            }
            .confirmationDialog("Supprimer ce contrat ?", isPresented: $showDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { deleteContract() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Tes sessions et tes stats ne bougent pas.")
            }
        }
    }

    private var datesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTCard {
                PLTPickerRow("Type", selection: $kind) {
                    ForEach(ContractKind.allCases, id: \.self) { (k: ContractKind) in
                        Text(k.title).tag(k)
                    }
                }
                DatePicker("Début", selection: $startDate, displayedComponents: .date)
                    .font(.body)
                    .frame(minHeight: 44)
                Toggle("Date de fin", isOn: $hasEnd)
                    .font(.body)
                    .frame(minHeight: 44)
                if hasEnd {
                    DatePicker("Fin", selection: $endDate, displayedComponents: .date)
                        .font(.body)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private var hoursSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: contract == nil ? "Heures et taux" : "Heures")
            PLTCard {
                EmploiChamp(title: "Heures par semaine", placeholder: knownHours > 0 ? EmploiFormat.plain(knownHours) : "À renseigner", text: $hoursText)
                // Un contrat déjà créé change de taux à une date, depuis la ligne « Taux horaire brut ».
                if contract == nil {
                    EmploiChamp(title: "Taux horaire brut", placeholder: knownRate.map { EmploiFormat.plain($0) } ?? ArgentFormat.rate(smic) ?? "À renseigner",
                                text: $rateText, unit: settings.currency.symbol)
                    if isRateEmpty && smic != nil && smicOverride <= 0 { EmploiSmicSource() }
                }
            }
            if asksSince {
                PLTCard {
                    Picker("Depuis quand", selection: $isAmended) {
                        Text("À partir du").tag(true)
                        Text("Depuis le début").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if isAmended {
                        DatePicker("Premier jour", selection: $amendedFrom, in: amendRange, displayedComponents: .date)
                            .font(.body)
                            .frame(minHeight: 44)
                    }
                }
                .transition(.opacity)
            }
            if rateTextUnreadable {
                Text("Taux illisible")
                    .font(.footnote)
                    .foregroundStyle(palette.danger)
            }
        }
        .pltAnimation(value: asksSince)
        .pltAnimation(value: isAmended)
    }

    private var trialSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTCard {
                Toggle("Période d'essai", isOn: $hasTrial)
                    .font(.body)
                    .frame(minHeight: 44)
                if hasTrial {
                    DatePicker("Fin de l'essai", selection: $trialEnd, displayedComponents: .date)
                        .font(.body)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private var placesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Où tu travailles")
            if workPlaces.isEmpty {
                PLTListGroup {
                    PLTRow(symbol: "plus", title: "Ajouter mon lieu de taf", showsChevron: true, showsSeparator: false, action: { showNewPlace = true })
                }
            } else {
                PLTListGroup {
                    ForEach(workPlaces) { (place: Place) in
                        PLTRow(symbol: placeUIDs.contains(place.uid) ? "checkmark.circle.fill" : "circle",
                               tone: placeUIDs.contains(place.uid) ? .work : .neutral,
                               title: place.name,
                               subtitle: place.address.isEmpty ? nil : place.address,
                               showsSeparator: place.id != workPlaces.last?.id,
                               action: { togglePlace(place) })
                            .accessibilityValue(placeUIDs.contains(place.uid) ? "Rattaché" : "Pas rattaché")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var issuesSection: some View {
        if !issues.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(Array(issues.enumerated()), id: \.offset) { item in
                    Text(item.element.message)
                        .font(.footnote)
                        .foregroundStyle(item.element.isBlocking ? palette.danger : palette.textSecondary)
                }
            }
        }
    }

    // MARK: Actions

    private func togglePlace(_ place: Place) {
        if placeUIDs.contains(place.uid) {
            placeUIDs.remove(place.uid)
        } else {
            placeUIDs.insert(place.uid)
        }
    }

    private func save() {
        if !canSave || isClosed { return }
        let calendar: Calendar = Calendar.current
        let start: Date = calendar.startOfDay(for: startDate)
        let end: Date? = hasEnd ? calendar.startOfDay(for: endDate) : nil
        let trial: Date? = hasTrial ? calendar.startOfDay(for: trialEnd) : nil
        // Lu avant de toucher au contrat : la question dépend de ses anciennes heures.
        let since: Date? = asksSince && isAmended ? calendar.startOfDay(for: amendedFrom) : nil
        let target: Contract
        if let existing = contract {
            target = existing
        } else {
            let created: Contract = Contract(kind: kind, startDate: start, endDate: end, weeklyHours: hours, employer: nil)
            context.insert(created)
            created.employer = employer
            target = created
            if isRateEmpty && smic != nil {
                for entry in PayRateRules.smicEntries(contractStart: start, override: smicOverride, calendar: calendar) {
                    context.insert(PayRate(contractUID: created.uid, effectiveDate: entry.effectiveDate,
                                           hourlyGross: PayMath.double(entry.hourlyGross), note: "SMIC"))
                }
            }
        }
        target.kind = kind
        target.startDate = start
        target.endDate = end
        if since == nil { target.weeklyHours = hours }
        if contract == nil { target.hourlyGrossRate = rate }
        target.trialEndDate = trial
        target.placeUIDs = Array(placeUIDs)
        do {
            try context.save()
            if let from = since { EmploiActions.change(target, to: HoursChange(weeklyHours: hours, from: from), context: context, undo: undoCenter) }
            isClosed = true
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }

    private func deleteContract() {
        guard let existing = contract, !isClosed else { return }
        if EmploiActions.delete(existing, context: context, undo: undoCenter) {
            isClosed = true
            dismiss()
        } else {
            saveFailed = true
        }
    }
}
