import Foundation

/// Demande de changement qui touche d'autres modules : à confirmer avant d'appliquer.
struct ModuleChangeRequest: Identifiable, Equatable {
    /// Module que l'utilisateur vient de basculer.
    let moduleID: String
    /// Vrai pour une activation, faux pour une désactivation.
    let turnOn: Bool
    /// Les autres modules qui seront aussi activés (activation) ou coupés (désactivation), dans l'ordre du registre.
    let others: [ModuleDefinition]

    var id: String { return moduleID + (turnOn ? "#on" : "#off") }
}

/// Regroupement par thème, recherche et compteurs de l'écran Fonctionnalités. Pur : Foundation seulement.
enum ModuleCatalog {

    /// Un thème et les modules optionnels qu'il contient.
    struct Group: Identifiable, Equatable {
        let theme: String
        let modules: [ModuleDefinition]
        var id: String { return theme }
    }

    static let defaultTheme: String = "Autres"

    /// Ordre d'affichage des thèmes.
    static let themeOrder: [String] = [
        "Paie",
        "Contrat",
        "Équipe",
        "Congés",
        "Planning",
        "Études",
        "Trajets",
        "Lieux et détection",
        "Confort",
        "Sécurité et données",
        "Autres"
    ]

    /// Les thèmes rangés en grands ensembles, pour l'onglet Outils. « Autres » suit le dernier.
    static let sections: [(title: String, themes: [String])] = [
        (title: "Argent et contrat", themes: ["Paie", "Contrat", "Équipe", "Congés"]),
        (title: "Semaine", themes: ["Planning", "Études", "Trajets"]),
        (title: "App", themes: ["Lieux et détection", "Confort", "Sécurité et données", "Autres"])
    ]

    /// Thème de chaque module du registre. Un identifiant absent d'ici tombe dans "Autres".
    static let themeByID: [String: String] = [
        // Planning
        "planning_ocr": "Planning", "schedule_archive": "Planning", "pattern_detection": "Planning",
        "schedule_rotation": "Planning", "planning_diff": "Planning", "planning_text": "Planning",
        "premium_planner": "Planning", "plan_proposals": "Planning", "weekend_preview": "Planning",
        "month_forecast": "Planning", "load_forecast": "Planning", "availability_planner": "Planning", "meet_up": "Planning",
        "blocked_periods": "Planning", "calendar_constraints": "Planning", "school_calendar": "Planning",
        "holiday_outlook": "Planning", "share_import": "Planning", "low_period_alert": "Planning",
        // Paie, Contrat, Équipe, Congés
        "employment": "Contrat", "pay": "Paie", "contract_hours": "Contrat",
        "multi_employer": "Contrat", "leave": "Congés", "simulator": "Paie",
        "pay_date": "Paie", "tax_threshold": "Paie", "replacements": "Équipe",
        "contract_journal": "Contrat", "work_contacts": "Équipe", "work_messages": "Équipe", "shift_swaps": "Équipe", "till_codes": "Équipe",
        "team_swaps": "Équipe", "payslip_check": "Paie", "interview_prep": "Contrat",
        "job_hunt": "Contrat", "job_duel": "Contrat", "experience_log": "Contrat", "live_earnings": "Paie", "true_hourly_rate": "Paie",
        "notice_check": "Contrat", "pay_reconciliation": "Paie", "contract_check": "Contrat",
        "internship_log": "Contrat", "pay_period": "Paie", "extra_time": "Contrat",
        "age_rules": "Contrat", "leaving_job": "Contrat", "job_perks": "Contrat", "last_minute_offer": "Équipe", "expenses": "Paie", "tips": "Paie", "debts": "Paie", "subscriptions": "Paie", "until_payday": "Paie",
        "savings": "Paie", "price_tag": "Paie", "breaks": "Contrat", "short_night": "Contrat",
        "rest_alert": "Contrat", "proof_pack": "Contrat", "send_hours_reminder": "Paie",
        "badge_reminder": "Contrat", "multi_site": "Contrat", "constraint_counters": "Contrat",
        "missing_hours": "Paie", "vacation_mode": "Congés", "vacation_prep": "Congés",
        "return_recap": "Congés",
        // Études
        "exam_mode": "Études", "study_slots": "Études", "school_timetable": "Études",
        "class_work_tradeoff": "Études", "exam_budget": "Études", "bac_grade": "Études", "parcoursup": "Études", "homework": "Études", "grades": "Études", "flashcards": "Études",
        // Trajets
        "travel_departure": "Trajets", "travel_cost": "Trajets", "going_home": "Trajets",
        "travel_calibration": "Trajets", "delay_log": "Trajets", "departure_checklist": "Trajets",
        "end_of_day_countdown": "Trajets",
        // Lieux et détection
        "place_discovery": "Lieux et détection", "place_calibration": "Lieux et détection",
        "battery_recovery": "Lieux et détection", "detection_help": "Lieux et détection",
        "nfc": "Lieux et détection", "place_memos": "Lieux et détection", "end_prediction": "Lieux et détection",
        "clock_check": "Lieux et détection", "break_in": "Lieux et détection", "heatmap": "Lieux et détection",
        "day_replay": "Lieux et détection", "backup_signals": "Lieux et détection",
        // Confort
        "notes": "Confort", "search": "Confort", "weekly_review": "Paie", "recaps": "Confort",
        "live_activity_widgets": "Confort", "now_card": "Confort", "smart_notifications": "Confort",
        "focus": "Confort", "rough_day": "Confort", "morning_brief": "Confort", "voice_corrections": "Confort",
        "weekly_balance": "Confort", "share_summary": "Confort", "regularity": "Confort",
        "self_compare": "Confort", "trophees": "Confort", "resolutions": "Confort", "ask_assistant": "Confort", "glossary": "Confort", "day_assistant": "Confort", "wake_alarm": "Planning", "big_day": "Planning", "driving_licence": "Planning", "appointments": "Planning", "todos": "Planning", "shopping_list": "Confort", "wallet_cards": "Confort",
        // Sécurité et données
        "undo_safety": "Sécurité et données", "data_trust": "Sécurité et données",
        "biometric_lock": "Sécurité et données", "icloud": "Sécurité et données",
        "tamper_log": "Sécurité et données", "folder_backup": "Sécurité et données",
        "privacy_shield": "Sécurité et données", "reliability_center": "Sécurité et données"
    ]

    static func theme(for id: String) -> String {
        return themeByID[id] ?? defaultTheme
    }

    /// Minuscules et sans accents : "Éléphant" et "elephant" deviennent identiques.
    static func normalize(_ text: String) -> String {
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// Sans le « s » du pluriel. « bus » et « ds » restent entiers.
    private static func plain(_ word: String) -> String {
        return word.count > 4 && word.hasSuffix("s") ? String(word.dropLast()) : word
    }

    /// Les mots d'une fonction, prêts à comparer.
    private struct Words {
        let title: String
        let summary: String
        let foldedTitle: String
        let keywords: [String]
        let all: [String]
        /// Les noms des fonctions qu'elle contient maintenant.
        let formerTitles: [String]
        /// Titre et mots associés, sans leur « s » final.
        let exact: Set<String>

        init(_ module: ModuleDefinition) {
            title = module.title
            summary = module.summary
            foldedTitle = ModuleCatalog.normalize(module.title)
            let inside = ToolMerges.words(of: module.id)
            formerTitles = inside.titles.map { ModuleCatalog.normalize($0) }
            keywords = SearchWords.split(([ModuleKeywords.words(for: module.id)] + inside.titles + inside.keywords).joined(separator: " "))
            all = SearchWords.split("\(module.title) \(module.summary) " + inside.summaries.joined(separator: " ")) + keywords
            exact = Set((SearchWords.split(module.title) + keywords).map { ModuleCatalog.plain($0) })
        }
    }

    /// Découpés une fois pour toutes, pas à chaque lettre tapée.
    private static let knownWords: [String: Words] = Dictionary(ModuleRegistry.all.map { ($0.id, Words($0)) }, uniquingKeysWith: { (first: Words, _: Words) in first })

    private static func words(_ module: ModuleDefinition) -> Words {
        if let known = knownWords[module.id], known.title == module.title, known.summary == module.summary { return known }
        return Words(module)
    }

    /// Chaque mot de la recherche doit se trouver dans le titre, le résumé ou les mots associés. Recherche vide : tout passe.
    static func matches(_ module: ModuleDefinition, query: String, typo: Bool = false) -> Bool {
        return matches(module, typed: typed(query), typo: typo)
    }

    /// La recherche en mots, chacun découpé : repliée une fois, pas pour chaque fonction.
    private static func typed(_ query: String) -> [[String]] {
        return normalize(query).split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map { SearchWords.split(String($0)) }.filter { !$0.isEmpty }
    }

    private static func matches(_ module: ModuleDefinition, typed words: [[String]], typo: Bool) -> Bool {
        if words.isEmpty { return true }
        let known: [String] = ModuleCatalog.words(module).all
        return words.allSatisfy { SearchWords.finds(parts: $0, in: known, typo: typo) }
    }

    /// Une faute de frappe n'est cherchée que si la recherche exacte ne donne rien.
    private static func found(_ query: String, in modules: [ModuleDefinition]) -> [ModuleDefinition] {
        let words: [[String]] = typed(query)
        let exact: [ModuleDefinition] = modules.filter { matches($0, typed: words, typo: false) }
        return exact.isEmpty ? modules.filter { matches($0, typed: words, typo: true) } : exact
    }

    /// Résultats du plus proche au moins proche : titre qui commence par la recherche, titre qui la contient, puis le reste.
    static func ranked(query: String, registry: [ModuleDefinition] = ModuleRegistry.all) -> [ModuleDefinition] {
        let wanted: String = normalize(query).trimmingCharacters(in: .whitespacesAndNewlines)
        if wanted.isEmpty { return [] }
        let found: [ModuleDefinition] = self.found(wanted, in: everyModule(registry: registry))
        let typed: [[String]] = self.typed(wanted)
        func rank(_ module: ModuleDefinition) -> Int {
            let known: Words = words(module)
            let title: String = known.foldedTitle
            // Le nom d'une fonction devenue une partie de celle-ci vaut un titre.
            if known.formerTitles.contains(where: { $0 == wanted }) { return 0 }
            if title.hasPrefix(wanted), title.dropFirst(wanted.count).first?.isLetter != true { return 0 }
            // Le mot entier d'abord : « cours » n'est pas « courses », « caf » n'est pas « café ».
            if typed.allSatisfy({ (parts: [String]) -> Bool in parts.allSatisfy { known.exact.contains(plain($0)) } }) { return 1 }
            if title.hasPrefix(wanted) { return 2 }
            if title.contains(wanted) { return 3 }
            // Un mot associé à la fonction dit mieux ce que tu cherches qu'un mot au milieu de son résumé.
            if typed.allSatisfy({ SearchWords.finds(parts: $0, in: known.keywords) }) { return 4 }
            return 5
        }
        let levels: [(level: Int, module: ModuleDefinition)] = found.map { (level: rank($0), module: $0) }
        return (0...5).flatMap { (level: Int) -> [ModuleDefinition] in levels.filter { $0.level == level }.map { $0.module } }
    }

    /// Tout ce qui s'ouvre : les fonctions et les réglages, sans celles qui sont une partie d'une autre.
    static func everyModule(registry: [ModuleDefinition] = ModuleRegistry.all) -> [ModuleDefinition] {
        return registry.filter { !$0.isMandatory && !ToolMerges.isPart($0.id) }
    }

    /// Les fonctions à allumer ou couper. Les réglages ont leur place dans Réglages.
    static func optionalModules(registry: [ModuleDefinition] = ModuleRegistry.all) -> [ModuleDefinition] {
        return everyModule(registry: registry).filter { !ToolMerges.settings.contains($0.id) }
    }

    /// Groupes par thème, dans l'ordre de `themeOrder`, sans groupe vide. Chaque module optionnel
    /// apparaît dans exactement un groupe. L'ordre du registre est gardé dans un groupe.
    static func groups(registry: [ModuleDefinition] = ModuleRegistry.all, query: String = "") -> [Group] {
        let candidates: [ModuleDefinition] = found(query, in: optionalModules(registry: registry))
        var byTheme: [String: [ModuleDefinition]] = [:]
        for m in candidates {
            byTheme[theme(for: m.id), default: []].append(m)
        }
        var result: [Group] = []
        for t in themeOrder {
            if let list = byTheme[t], !list.isEmpty { result.append(Group(theme: t, modules: list)) }
        }
        return result
    }

    /// (actifs, total) sur les modules optionnels. Actif = activé ET livré (même règle que ModuleStore.isActive).
    static func counts(enabled: Set<String>, registry: [ModuleDefinition] = ModuleRegistry.all) -> (active: Int, total: Int) {
        let optional: [ModuleDefinition] = optionalModules(registry: registry)
        var active: Int = 0
        for m in optional where m.isAvailable && enabled.contains(m.id) { active += 1 }
        return (active, optional.count)
    }

    /// Nombre de modules pas encore livrés.
    static func comingSoonCount(registry: [ModuleDefinition] = ModuleRegistry.all) -> Int {
        return optionalModules(registry: registry).filter { !$0.isAvailable }.count
    }

    /// Ce qui change en plus quand on bascule `id`. Nil si rien d'autre n'est touché (on applique direct).
    static func changeRequest(for id: String, turnOn: Bool, enabled: Set<String>,
                              registry: [ModuleDefinition] = ModuleRegistry.all) -> ModuleChangeRequest? {
        let ids: Set<String> = turnOn
            ? ModuleRules.missingRequirements(for: id, enabled: enabled, registry: registry)
            : ModuleRules.activeDependents(of: id, enabled: enabled, registry: registry)
        if ids.isEmpty { return nil }
        let others: [ModuleDefinition] = registry.filter { ids.contains($0.id) && !$0.isMandatory && !ToolMerges.isPart($0.id) && !ToolMerges.settings.contains($0.id) }
        if others.isEmpty { return nil }
        return ModuleChangeRequest(moduleID: id, turnOn: turnOn, others: others)
    }
}
