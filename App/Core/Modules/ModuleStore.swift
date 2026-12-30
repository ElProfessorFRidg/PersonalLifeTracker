import Foundation
import Observation

/// Modules actifs, persistés dans UserDefaults. À injecter avec `.environment(moduleStore)`
/// et à lire avec `@Environment(ModuleStore.self)`.
@Observable
final class ModuleStore {
    static let defaultsKey: String = "plt.modules.enabled"
    /// Identifiants du registre connus lors de la dernière sauvegarde : sert à repérer les modules arrivés depuis (mise à jour de l'app).
    static let seenKey: String = "plt.modules.seen"

    /// Fonctions déjà reprises par celle qui les contient.
    static let mergedKey: String = "plt.modules.merged"

    @ObservationIgnored private let defaults: UserDefaults

    /// Identifiants activés par l'utilisateur (noyau toujours inclus). Passe par `setEnabled` pour respecter les dépendances.
    private(set) var enabledIDs: Set<String> = []

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
        let merged: Set<String> = Set(defaults.stringArray(forKey: ModuleStore.mergedKey) ?? [])
        let carried = ToolMerges.carried(ModuleStore.rawIDs(in: defaults), done: merged)
        for id in carried.turnedOn { ModuleStore.quieten(id, in: defaults) }
        self.enabledIDs = ToolMerges.settled(carried.ids)
        // Une partie coupée qui revient avec sa fonction ne remet pas un vieux réglage oublié.
        // Seulement après une mise à jour : une écriture à chaque création redessine sans fin les écrans qui lisent un réglage.
        guard defaults.array(forKey: ModuleStore.defaultsKey) != nil else { return }
        for id in ToolMerges.revivable where !merged.contains(id) && !carried.ids.contains(id) && enabledIDs.contains(id) {
            ModuleStore.quieten(id, in: defaults)
        }
        save()
    }

    /// Ce qui est activé d'après les réglages enregistrés, nouveautés comprises. Lecture seule.
    private static func storedIDs(in defaults: UserDefaults) -> Set<String> { return ToolMerges.settled(rawIDs(in: defaults)) }

    /// Une fonction allumée parce qu'elle en contient une autre ne se met pas à sonner ni à couper le suivi.
    private static func quieten(_ id: String, in defaults: UserDefaults) {
        switch id {
        case "end_of_day_countdown": defaults.set("", forKey: "plt.end_of_day_countdown.thresholds")
        case "vacation_mode": VacationPauseStore(defaults: defaults).save(nil)
        case "pay_period":
            let store: JSONFileStore<ArgentPeriodData> = ArgentStore.file("pay_period")
            if ArgentPeriodData.load() != ArgentPeriodData() { store.save(ArgentPeriodData()) }
        case "pay_date":
            let store: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
            var data: ArgentPayDateData = ArgentPayDateData.load()
            if data.reminder {
                data.reminder = false
                store.save(data)
            }
        case "biometric_lock": defaults.set(false, forKey: "plt.biometric_lock.on")
        case "privacy_shield": for key in ["switcher", "capture"] { defaults.set(false, forKey: "plt.privacy_shield." + key) }
        case "smart_notifications": NotificationPreferencesStore(defaults: defaults).save(.standard)
        case "live_activity_widgets": defaults.set(false, forKey: "plt.live_activity_widgets.liveActivity")
        case "folder_backup": defaults.set(false, forKey: "plt.folder_backup.auto")
        default: break
        }
    }

    private static func rawIDs(in defaults: UserDefaults) -> Set<String> {
        guard let stored = defaults.array(forKey: ModuleStore.defaultsKey) as? [String] else { return ModuleRegistry.defaultEnabledIDs }
        let known = Set(ModuleRegistry.all.map { $0.id })
        let seen: Set<String>? = (defaults.array(forKey: ModuleStore.seenKey) as? [String]).map { Set($0) }
        let kept = Set(stored).intersection(known)
        // Un module arrivé depuis la dernière sauvegarde et coché par défaut est activé tout seul (avec ses dépendances),
        // sinon une mise à jour ne montrerait jamais ses nouvelles fonctions. Ce que l'utilisateur a décoché reste décoché
        // quand la liste des modules connus existe. Sans elle (versions avant ce correctif), on ne peut pas distinguer un
        // choix d'un oubli : on active les modules livrés des étapes 5 et plus, cochés par défaut, qui manquent.
        let newcomers: Set<String>
        if let seen = seen {
            newcomers = ModuleRegistry.all.filter { $0.defaultOn && !seen.contains($0.id) }.reduce(into: Set<String>()) { $0.insert($1.id) }
        } else {
            newcomers = ModuleRegistry.all.filter { $0.defaultOn && $0.isAvailable && !kept.contains($0.id) && $0.step >= 5 }.reduce(into: Set<String>()) { $0.insert($1.id) }
        }
        var merged: Set<String> = kept.union(ModuleRegistry.mandatoryIDs)
        for id in newcomers.sorted() { merged = ModuleRules.enabling(id, in: merged) }
        return merged
    }

    /// Le magasin de l'app ouverte : Siri allume une fonction sans qu'un ancien réglage l'éteigne ensuite.
    private(set) weak static var live: ModuleStore? = nil

    func becomeLive() { if ModuleStore.live == nil { ModuleStore.live = self } }

    /// Noter avec Siri, c'est se servir de la fonction : son rappel doit sonner.
    static func turnOn(_ id: String) {
        let store: ModuleStore = live ?? ModuleStore()
        if !store.isActive(id) { store.setEnabled(id, true) }
    }

    /// Comme `isActive`, pour un service ou un calcul fait pendant le dessin d'un écran : ne crée rien, n'écrit rien.
    static func isActive(_ id: String, in defaults: UserDefaults) -> Bool {
        return ModuleRegistry.definition(for: id)?.isAvailable == true && storedIDs(in: defaults).contains(id)
    }

    /// Activé dans les réglages (même si le module n'est pas encore livré).
    func isEnabled(_ id: String) -> Bool {
        return enabledIDs.contains(id)
    }

    /// Utilisable maintenant : activé ET livré. C'est ce test que les écrans utilisent pour montrer ou cacher un module.
    func isActive(_ id: String) -> Bool {
        guard let def = ModuleRegistry.definition(for: id) else { return false }
        return def.isAvailable && enabledIDs.contains(id)
    }

    /// Active ou désactive un module en appliquant les dépendances (active les exigences, désactive les dépendants).
    /// Le noyau ne change jamais. Pour prévenir l'utilisateur avant, utilise ModuleRules.missingRequirements / activeDependents.
    func setEnabled(_ asked: String, _ on: Bool) {
        let id: String = ToolMerges.switched(asked)
        let next: Set<String> = on
            ? ModuleRules.enabling(id, in: enabledIDs)
            : ModuleRules.disabling(id, in: enabledIDs)
        apply(next)
    }

    /// Fonctions utiles, sans notification ni effet sur les heures ou la paie, allumées une seule fois.
    /// Ce qui est coupé ensuite reste coupé. Les valeurs par défaut du registre (spec/MODULES.md) ne changent pas.
    static var recommendedIDs: [String] { return ModuleRegistry.recommendedIDs }
    static let recommendedKey: String = "plt.modules.recommended.v1"

    /// Choix fait pendant la configuration : plus rien ne s'allume tout seul après.
    func keepChoice() {
        defaults.set(true, forKey: ModuleStore.recommendedKey)
    }

    var hasChosen: Bool { return defaults.bool(forKey: ModuleStore.recommendedKey) }

    func enableRecommendedOnce() {
        if defaults.bool(forKey: ModuleStore.recommendedKey) { return }
        defaults.set(true, forKey: ModuleStore.recommendedKey)
        var next: Set<String> = enabledIDs
        for id in ModuleStore.recommendedIDs {
            // Une fonction dont la base a été coupée exprès ne la rallume pas.
            guard ModuleRules.missingRequirements(for: id, enabled: next).isEmpty else { continue }
            next = ModuleRules.enabling(id, in: next)
        }
        apply(next)
    }

    /// Remet les valeurs par défaut du registre.
    func resetToDefaults() {
        apply(ModuleRegistry.defaultEnabledIDs)
    }

    private func apply(_ ids: Set<String>) {
        enabledIDs = ToolMerges.settled(ids.union(ModuleRegistry.mandatoryIDs))
        save()
    }

    /// N'écrit que ce qui a changé.
    private func save() {
        let enabled: [String] = enabledIDs.sorted()
        let known: [String] = ModuleRegistry.all.map { $0.id }.sorted()
        let parts: [String] = ToolMerges.settledIDs
        if defaults.stringArray(forKey: ModuleStore.mergedKey) != parts { defaults.set(parts, forKey: ModuleStore.mergedKey) }
        if defaults.stringArray(forKey: ModuleStore.defaultsKey) != enabled { defaults.set(enabled, forKey: ModuleStore.defaultsKey) }
        if defaults.stringArray(forKey: ModuleStore.seenKey) != known { defaults.set(known, forKey: ModuleStore.seenKey) }
    }
}
