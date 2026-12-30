import AppIntents
import Foundation

/// Une fonction, telle que Siri et l'app Raccourcis la connaissent.
struct ToolEntity: AppEntity {
    let id: String
    let name: String
    let symbol: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "Fonction")
    static let defaultQuery: ToolQuery = ToolQuery()

    var displayRepresentation: DisplayRepresentation {
        return DisplayRepresentation(title: "\(name)", image: DisplayRepresentation.Image(systemName: symbol))
    }

    init(_ module: ModuleDefinition) {
        id = module.id
        name = ModuleIcons.shortTitle(for: module)
        symbol = ModuleIcons.symbol(for: module.id)
    }
}

/// Seulement les fonctions allumées qui ont un écran. Aucune donnée : que leur nom.
struct ToolQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ToolEntity] {
        return identifiers.compactMap { ModuleRegistry.definition(for: $0) }.map { ToolEntity($0) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ToolEntity] {
        return ModuleCatalog.ranked(query: string, registry: ToolQuery.open()).map { ToolEntity($0) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ToolEntity] {
        return ToolQuery.open().map { ToolEntity($0) }
    }

    @MainActor
    static func open(_ defaults: UserDefaults = UserDefaults.standard) -> [ModuleDefinition] {
        let active: Set<String> = SmartPicksReader.active(defaults)
        return ModuleCatalog.optionalModules().filter { active.contains($0.id) && ModuleScreens.hasScreen($0.id) }
    }
}

struct OpenToolIntent: AppIntent {
    static var title: LocalizedStringResource = "Ouvrir une fonction"
    static var description: IntentDescription = IntentDescription("Ouvre une fonction de l'app.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Fonction", requestValueDialog: IntentDialog("Laquelle ?"))
    var tool: ToolEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppEntry.shared.openedModule = OpenedModule(id: tool.id)
        return .result()
    }
}

/// Les deux messages urgents, tels qu'on les dit.
enum UrgentMessage: String, AppEnum {
    case late
    case sick

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "Message")

    static let caseDisplayRepresentations: [UrgentMessage: DisplayRepresentation] = [
        UrgentMessage.late: DisplayRepresentation(title: "en retard"),
        UrgentMessage.sick: DisplayRepresentation(title: "malade")
    ]
}

/// « Je suis en retard avec Life Tracker » : l'app s'ouvre sur le message déjà écrit. Rien ne part sans toi.
struct TellWorkIntent: AppIntent {
    static var title: LocalizedStringResource = "Prévenir le taf"
    static var description: IntentDescription = IntentDescription("Ouvre le message de retard ou d'absence, déjà écrit.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Message", default: .late)
    var message: UrgentMessage

    @MainActor
    func perform() async throws -> some IntentResult {
        WorkMessageAsk.open(message == .sick ? .sick : .late)
        return .result()
    }
}

extension WorkMessageAsk {
    /// Ouvre l'écran sur ce message. « Retards » connaît ton trajet et note l'heure : le retard passe par lui.
    @MainActor
    static func open(_ kind: WorkMessageKind) {
        if kind == .late {
            AppEntry.shared.openedModule = OpenedModule(id: "delay_log")
            return
        }
        save(kind.rawValue)
        AppEntry.shared.openedModule = OpenedModule(id: "work_messages")
    }
}
