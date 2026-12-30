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

    /// Ordre d'affichage des thèmes : les sujets d'une vie, puis l'app elle-même.
    static let themeOrder: [String] = [
        "Argent",
        "Taf",
        "Planning et congés",
        "Études",
        "Trajets et réveil",
        "Quotidien",
        "Lieux et détection",
        "Sécurité et données",
        "Autres"
    ]

    /// Thème de chaque module du registre. Un identifiant absent d'ici tombe dans "Autres".
    static let themeByID: [String: String] = [
        // Argent
        "pay": "Argent", "live_earnings": "Argent", "true_hourly_rate": "Argent", "simulator": "Argent", "premium_planner": "Argent",
        "month_forecast": "Argent", "until_payday": "Argent", "pay_date": "Argent", "pay_period": "Argent", "payslip_check": "Argent",
        "pay_reconciliation": "Argent", "tax_threshold": "Argent", "savings": "Argent", "price_tag": "Argent", "expenses": "Argent", "tips": "Argent",
        "debts": "Argent", "subscriptions": "Argent", "glossary": "Argent",
        // Taf
        "employment": "Taf", "contract_hours": "Taf", "multi_employer": "Taf", "multi_site": "Taf", "weekly_review": "Taf", "missing_hours": "Taf",
        "now_card": "Taf", "day_assistant": "Taf", "share_summary": "Taf", "send_hours_reminder": "Taf", "contract_journal": "Taf", "contract_check": "Taf",
        "notice_check": "Taf", "internship_log": "Taf", "interview_prep": "Taf", "job_hunt": "Taf", "job_duel": "Taf", "job_perks": "Taf",
        "experience_log": "Taf", "leaving_job": "Taf", "extra_time": "Taf", "breaks": "Taf", "badge_reminder": "Taf", "rest_alert": "Taf", "age_rules": "Taf",
        "proof_pack": "Taf", "work_messages": "Taf", "delay_log": "Taf", "work_contacts": "Taf", "till_codes": "Taf", "shift_swaps": "Taf",
        "replacements": "Taf", "team_swaps": "Taf", "last_minute_offer": "Taf",
        // Planning et congés
        "planning_ocr": "Planning et congés", "planning_text": "Planning et congés", "share_import": "Planning et congés",
        "planning_diff": "Planning et congés", "pattern_detection": "Planning et congés", "schedule_rotation": "Planning et congés",
        "plan_proposals": "Planning et congés", "load_forecast": "Planning et congés", "low_period_alert": "Planning et congés",
        "availability_planner": "Planning et congés", "meet_up": "Planning et congés", "blocked_periods": "Planning et congés",
        "calendar_constraints": "Planning et congés", "school_calendar": "Planning et congés", "holiday_outlook": "Planning et congés",
        "leave": "Planning et congés", "vacation_mode": "Planning et congés", "vacation_prep": "Planning et congés", "return_recap": "Planning et congés",
        // Études
        "school_timetable": "Études", "class_work_tradeoff": "Études", "homework": "Études", "grades": "Études", "flashcards": "Études",
        "study_slots": "Études", "exam_mode": "Études", "exam_budget": "Études", "bac_grade": "Études", "parcoursup": "Études",
        // Trajets et réveil
        "wake_alarm": "Trajets et réveil", "travel_departure": "Trajets et réveil", "travel_calibration": "Trajets et réveil",
        "travel_cost": "Trajets et réveil", "departure_checklist": "Trajets et réveil", "short_night": "Trajets et réveil",
        "morning_brief": "Trajets et réveil", "end_of_day_countdown": "Trajets et réveil", "end_prediction": "Trajets et réveil",
        "going_home": "Trajets et réveil",
        // Quotidien
        "notes": "Quotidien", "place_memos": "Quotidien", "todos": "Quotidien", "appointments": "Quotidien", "big_day": "Quotidien",
        "shopping_list": "Quotidien", "wallet_cards": "Quotidien", "driving_licence": "Quotidien", "focus": "Quotidien", "rough_day": "Quotidien",
        "resolutions": "Quotidien", "trophees": "Quotidien", "recaps": "Quotidien", "heatmap": "Quotidien", "constraint_counters": "Quotidien",
        "weekly_balance": "Quotidien", "schedule_archive": "Quotidien", "regularity": "Quotidien", "self_compare": "Quotidien", "day_replay": "Quotidien",
        "ask_assistant": "Quotidien", "search": "Quotidien", "voice_corrections": "Quotidien",
        // Lieux et détection
        "break_in": "Lieux et détection", "backup_signals": "Lieux et détection", "nfc": "Lieux et détection", "reliability_center": "Lieux et détection",
        "data_trust": "Lieux et détection", "place_discovery": "Lieux et détection", "place_calibration": "Lieux et détection",
        "detection_help": "Lieux et détection", "clock_check": "Lieux et détection", "battery_recovery": "Lieux et détection",
        // Sécurité et données
        "smart_notifications": "Sécurité et données", "weekend_preview": "Sécurité et données", "live_activity_widgets": "Sécurité et données",
        "privacy_shield": "Sécurité et données", "biometric_lock": "Sécurité et données", "folder_backup": "Sécurité et données",
        "icloud": "Sécurité et données", "undo_safety": "Sécurité et données", "tamper_log": "Sécurité et données"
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
