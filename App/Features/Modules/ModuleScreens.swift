import SwiftUI

/// Contrat d'un groupe de modules : la liste, un écran par module, et les messages pour l'Accueil.
protocol ModuleGroup {
    static var ids: [String] { get }
    @MainActor static func screen(for id: String) -> AnyView?
    /// Pur. Ne renvoie que des messages de modules présents dans `active`.
    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge]
}

/// Table de routage : ouvre l'écran d'un module par son identifiant.
enum ModuleScreens {
    static let groups: [any ModuleGroup.Type] = [EcoleModules.self, PaieModules.self, HorairesModules.self, EchangesModules.self, ContratModules.self, BilansModules.self, QuotidienModules.self, DonneesModules.self]

    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "planning_ocr", "planning_text": return AnyView(PlanningImportView(week: Date()))
        case "employment": return AnyView(EmploiView())
        case "pay": return AnyView(PaieView())
        case "contract_hours": return AnyView(ContratHeuresView())
        case "leave": return AnyView(CongesView())
        case "weekly_review": return AnyView(SessionsView())
        case "missing_hours", "now_card": return AnyView(SessionsView(filter: .toConfirm))
        case "detection_help": return AnyView(DepannageView(session: nil))
        case "clock_check", "battery_recovery": return AnyView(DiagnosticView())
        case "live_activity_widgets": return AnyView(WidgetsModuleView())
        default: break
        }
        for group in groups {
            if let view = group.screen(for: id) { return view }
        }
        // Une partie sans route à elle ouvre la fonction qui la contient.
        return ToolMerges.isPart(id) ? screen(for: ToolMerges.host(of: id)) : nil
    }

    @MainActor
    static func hasScreen(_ id: String) -> Bool { return idsWithScreen.contains(id) }

    /// Calculé une fois : la liste des fonctionnalités le demande à chaque ligne.
    @MainActor
    static let idsWithScreen: Set<String> = Set(ModuleRegistry.all.map { $0.id }.filter { screen(for: $0) != nil })

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        var all: [ModuleNudge] = []
        for group in groups {
            all += group.nudges(facts: facts, active: active, now: now, calendar: calendar)
        }
        return all.filter { active.contains($0.moduleID) }
    }
}
