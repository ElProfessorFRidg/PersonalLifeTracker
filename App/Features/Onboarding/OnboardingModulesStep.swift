import SwiftUI

/// Étape 2 : préréglages et interrupteurs. Les dépendances sont gérées par ModuleStore.
struct OnboardingModulesStep: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    let onContinue: () -> Void

    @State private var dependencyNote: String = ""
    /// « Je choisis » ouvre la liste, même si la sélection correspond à un préréglage.
    @State private var showsList: Bool = false

    /// Libellés courts du prototype (le registre garde les titres complets).
    private static let shortTitles: [String: String] = [
        "employment": "Employeurs et contrats",
        "pay": "Salaire et paie",
        "contract_hours": "Heures du contrat",
        "leave": "Congés payés",
        "multi_employer": "Plusieurs employeurs",
        "school_calendar": "Calendrier scolaire",
        "exam_mode": "Mode examens",
        "study_slots": "Créneaux de révision",
        "planning_ocr": "Planning par photo",
        "missing_hours": "Heures manquantes",
        "now_card": "Carte Maintenant",
        "notes": "Notes de journée",
        "recaps": "Bilans du mois et de l'année",
        "weekly_review": "Revue de la semaine",
        "live_activity_widgets": "Écran verrouillé et widgets",
        "travel_departure": "Trajet et Pars maintenant"
    ]

    private static let symbols: [String: String] = [
        "employment": "briefcase",
        "pay": "eurosign",
        "contract_hours": "clock",
        "leave": "calendar",
        "multi_employer": "person.2",
        "school_calendar": "book",
        "exam_mode": "star",
        "study_slots": "list.bullet",
        "planning_ocr": "camera",
        "missing_hours": "magnifyingglass",
        "now_card": "bolt",
        "notes": "pencil",
        "recaps": "chart.bar",
        "weekly_review": "arrow.triangle.2.circlepath",
        "live_activity_widgets": "square.grid.2x2",
        "travel_departure": "arrow.triangle.turn.up.right.diamond"
    ]

    private static let planningIDs: [String] = ["planning_ocr", "missing_hours"]
    private static let dailyIDs: [String] = ["now_card", "notes", "recaps", "weekly_review",
                                             "live_activity_widgets", "travel_departure"]

    private var currentPreset: OnboardingPreset {
        return showsList ? .choix : OnboardingFlow.detectPreset(enabled: modules.enabledIDs)
    }

    var body: some View {
        OnboardingPage(title: "Tu veux quoi dans l'app ?", actionTitle: "Continuer", action: {
            modules.keepChoice()
            onContinue()
        }) {
            PLTListGroup {
                presetRow(.recommande, title: "Recommandé")
                presetRow(.complet, title: "Tout")
                presetRow(.essentiel, title: "L'essentiel")
                presetRow(.choix, title: "Je choisis", isLast: true)
            }
            if currentPreset == .choix {
                moduleGroup(title: "Ton taf", ids: OnboardingFlow.workModuleIDs)
                moduleGroup(title: "Tes cours", ids: OnboardingFlow.studyModuleIDs)
                moduleGroup(title: "Ton planning", ids: OnboardingModulesStep.planningIDs)
                moduleGroup(title: "Au quotidien", ids: OnboardingModulesStep.dailyIDs)
                if !dependencyNote.isEmpty {
                    PLTBanner(kind: .info, title: dependencyNote)
                }
            }
        }
        .onAppear {
            // Premier passage : rien à cocher pour partir avec les fonctions utiles.
            if !modules.hasChosen, modules.enabledIDs == ModuleRegistry.defaultEnabledIDs { applyPreset(.recommande) }
        }
    }

    /// Un choix, avec le nombre de fonctions qu'il active.
    private func presetRow(_ preset: OnboardingPreset, title: String, isLast: Bool = false) -> some View {
        let isSelected: Bool = currentPreset == preset
        let ids: Set<String> = preset == .choix ? modules.enabledIDs : OnboardingFlow.presetIDs(preset)
        let count: Int = OnboardingFlow.functionCount(enabled: ids)
        return PLTRow(symbol: isSelected ? "checkmark.circle.fill" : "circle",
                      tone: isSelected ? .accent : .neutral,
                      title: title,
                      value: preset == .choix ? nil : "\(count)",
                      showsSeparator: !isLast,
                      action: { choose(preset) })
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func choose(_ preset: OnboardingPreset) {
        dependencyNote = ""
        showsList = preset == .choix
        if preset != .choix { applyPreset(preset) }
    }

    @ViewBuilder
    private func moduleGroup(title: String, ids: [String]) -> some View {
        let defs: [ModuleDefinition] = ids.compactMap { ModuleRegistry.definition(for: $0) }.filter { $0.isAvailable }
        if !defs.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: title)
                PLTListGroup {
                    ForEach(defs) { def in
                        moduleRow(def, isLast: def.id == defs.last?.id)
                    }
                }
            }
        }
    }

    private func moduleRow(_ def: ModuleDefinition, isLast: Bool) -> some View {
        let name: String = OnboardingModulesStep.shortTitles[def.id] ?? def.title
        let symbol: String = OnboardingModulesStep.symbols[def.id] ?? "square"
        return Toggle(isOn: moduleBinding(def.id)) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(palette.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                    .accessibilityHidden(true)
                Text(name)
                    .font(.body)
                    .foregroundStyle(palette.textPrimary)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
    }

    private func moduleBinding(_ id: String) -> Binding<Bool> {
        return Binding<Bool>(
            get: { return modules.isEnabled(id) },
            set: { newValue in
                let missing: Set<String> = newValue ? ModuleRules.missingRequirements(for: id, enabled: modules.enabledIDs) : []
                let dependents: Set<String> = newValue ? [] : ModuleRules.activeDependents(of: id, enabled: modules.enabledIDs)
                if !missing.isEmpty {
                    dependencyNote = "Activé aussi : \(names(missing))"
                } else if !dependents.isEmpty {
                    dependencyNote = "Coupé aussi : \(names(dependents))"
                } else {
                    dependencyNote = ""
                }
                modules.setEnabled(id, newValue)
            }
        )
    }

    private func names(_ ids: Set<String>) -> String {
        let list: [String] = ids.sorted().map { OnboardingModulesStep.shortTitles[$0] ?? (ModuleRegistry.definition(for: $0)?.title ?? $0) }
        return list.joined(separator: ", ")
    }

    /// Désactive d'abord ce qui sort du préréglage, puis active ce qui y entre (le store gère les dépendances).
    private func applyPreset(_ preset: OnboardingPreset) {
        let target: Set<String> = OnboardingFlow.presetIDs(preset)
        for def in ModuleRegistry.all where !def.isMandatory && !target.contains(def.id) {
            modules.setEnabled(def.id, false)
        }
        for def in ModuleRegistry.all where !def.isMandatory && target.contains(def.id) {
            modules.setEnabled(def.id, true)
        }
    }
}
