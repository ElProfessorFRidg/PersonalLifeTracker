import Foundation

/// Une nouveauté : son nom, et où elle mène.
struct NewsItem: Identifiable, Equatable {
    /// Petit dessin animé d'un geste ou d'une nouveauté.
    enum Demo: CaseIterable { case back, row, shake, tab, type, phrase, weekend, picks, fill, pin, speed, poster, dial, ticket, jar, sand, carry, plant, cards, path, tag, grade, plane, bag, night, breath, week, curve, coin, stretch, tear, duel, homework, meet, glass, box, peaks, film, flip }

    let id: String
    let title: String
    var symbol: String = "sparkles"
    var demo: Demo? = nil
    /// Nil : rien à ouvrir, ça se passe partout.
    var moduleID: String? = nil
}

/// Les nouveautés d'un même thème, dans une date.
struct NewsTheme: Identifiable, Equatable {
    static let everywhere: String = "Dans toute l'app"
    let name: String
    let items: [NewsItem]
    var id: String { return name }
}

/// Les nouveautés d'une même date. Le titre est aussi celui de la section du CHANGELOG.
struct NewsEdition: Identifiable, Equatable {
    var id: String { return title }
    let title: String
    let items: [NewsItem]

    /// Au-delà, la liste se déplie : personne ne lit quarante lignes.
    static let shown: Int = 6

    var first: ArraySlice<NewsItem> { return items.count <= NewsEdition.shown + 1 ? items[...] : items.prefix(NewsEdition.shown) }
    var others: ArraySlice<NewsItem> { return items.dropFirst(first.count) }

    /// La suite, rangée comme les outils : ce qui t'intéresse se trouve sans tout lire. Vide pour une suite courte, un bouton la déplie.
    var themes: [NewsTheme] {
        if others.count <= NewsEdition.shown * 2 { return [] }
        let known: [String: [NewsItem]] = Dictionary(grouping: others) { (item: NewsItem) -> String in item.moduleID.map { ModuleCatalog.theme(for: $0) } ?? NewsTheme.everywhere }
        return (ModuleCatalog.themeOrder + [NewsTheme.everywhere]).compactMap { (name: String) -> NewsTheme? in known[name].map { NewsTheme(name: name, items: $0) } }
    }
}

/// « Quoi de neuf » : annoncé sur l'Accueil tant qu'une nouveauté n'a pas été lue, puis rangé dans Réglages.
enum News {
    static let key: String = "plt.news.seen"
    /// Ce que l'ancienne app notait une fois la liste ouverte.
    private static let oldMark: String = "2026-12"
    private static let oldItems: Set<String> = ["back", "row", "shake", "tab", "type", "recaps", "ask", "widget"]

    /// La plus récente d'abord. À compléter à chaque bêta : `scripts/check_progress.py` compare avec le CHANGELOG.
    static let editions: [NewsEdition] = [
        NewsEdition(title: "31 décembre", items: [
            NewsItem(id: "place_icons", title: "Tes lieux ont leur icône : piscine, gare, bar…", symbol: "mappin.circle.fill", demo: .pin),
            NewsItem(id: "habits_one", title: "Régularité : tes jours, avant et maintenant", symbol: "waveform.path.ecg", moduleID: "regularity"),
            NewsItem(id: "brief_notifications", title: "Le brief du matin se règle dans Notifications", symbol: "sunrise.fill", moduleID: "smart_notifications"),
            NewsItem(id: "busy_one", title: "Ton agenda perso avec tes périodes bloquées", symbol: "nosign", moduleID: "blocked_periods"),
            NewsItem(id: "vacation_one", title: "Mode vacances : la pause et ta liste de départ", symbol: "airplane", moduleID: "vacation_mode")
        ]),
        NewsEdition(title: "30 décembre", items: [
            NewsItem(id: "fewer_twins", title: "37 fonctions rangées dans une autre", symbol: "square.stack.3d.up.fill", moduleID: "folder_backup"),
            NewsItem(id: "one_sessions", title: "Un seul endroit pour confirmer tes heures : Sessions", symbol: "checklist", moduleID: "weekly_review"),
            NewsItem(id: "pay_whole", title: "Paie : ce qu'il te reste, clôture et virement", symbol: "eurosign.circle.fill", moduleID: "pay"),
            NewsItem(id: "year_tab", title: "Toute ton année dans Statistiques", symbol: "calendar", moduleID: "recaps"),
            NewsItem(id: "one_late", title: "Un seul message de retard, déjà écrit", symbol: "figure.run", moduleID: "work_messages"),
            NewsItem(id: "one_import", title: "Un seul endroit pour importer un planning", symbol: "square.and.arrow.down.fill", moduleID: "planning_ocr"),
            NewsItem(id: "tools_by_subject", title: "Outils par sujet, une seule barre de recherche", symbol: "square.grid.2x2.fill", moduleID: "ask_assistant"),
            NewsItem(id: "feasts_tabs", title: "Vacances et fériés : un écran, deux onglets", symbol: "flag.fill", moduleID: "school_calendar"),
            NewsItem(id: "typical_weeks", title: "Semaines types : ton habitude, ou A et B", symbol: "repeat", moduleID: "pattern_detection"),
            NewsItem(id: "rest_limits", title: "Repos et limites, selon ton âge", symbol: "bed.double.fill", moduleID: "rest_alert"),
            NewsItem(id: "settings_home", title: "Réglages : notifications, verrouillage et widgets", symbol: "gearshape.fill", moduleID: "smart_notifications"),
            NewsItem(id: "likely_end", title: "Fin de journée dit vers quelle heure tu finiras", symbol: "hourglass", moduleID: "end_of_day_countdown"),
            NewsItem(id: "slip_months", title: "Fiche de paie : l'écart de chaque mois, dessous", symbol: "doc.text.magnifyingglass", moduleID: "payslip_check"),
            NewsItem(id: "net_details", title: "Dimanche, nuit, heures en plus : vus dans le net", symbol: "eurosign.circle.fill", moduleID: "pay"),
            NewsItem(id: "tiny_planning", title: "Les captures de planning minuscules se lisent", symbol: "text.viewfinder", moduleID: "planning_ocr"),
            NewsItem(id: "printed_totals", title: "Tes heures vérifiées avec le total de la feuille", symbol: "checkmark.seal.fill", moduleID: "planning_ocr")
        ]),
        NewsEdition(title: "29 décembre", items: [
            NewsItem(id: "whole_team", title: "Toute ton équipe, dans chaque journée", symbol: "person.3.fill", moduleID: "team_swaps"),
            NewsItem(id: "team_unread", title: "Un collègue mal lu ne disparaît plus", symbol: "eye.trianglebadge.exclamationmark", moduleID: "team_swaps")
        ]),
        NewsEdition(title: "28 décembre", items: [
            NewsItem(id: "same_pay", title: "Le même salaire affiché partout", symbol: "equal.circle.fill", moduleID: "pay"),
            NewsItem(id: "paid_break", title: "Pause payée et dimanches, prêts à compter", symbol: "cup.and.saucer.fill", moduleID: "pay"),
            NewsItem(id: "extra_rate", title: "Tes heures en plus, au bon taux", symbol: "percent", moduleID: "contract_hours"),
            NewsItem(id: "more_agreements", title: "24 conventions de plus, lues sur Légifrance", symbol: "books.vertical.fill", moduleID: "pay"),
            NewsItem(id: "habits_from_hours", title: "Tes horaires types, même sans planning rentré", symbol: "repeat", moduleID: "pattern_detection"),
            NewsItem(id: "habit_said", title: "« Sport 2 fois par semaine » : écris-le, c'est suivi", symbol: "figure.run", moduleID: "resolutions"),
            NewsItem(id: "one_hour", title: "« Hier j'ai fini à 21h30 » suffit à noter ta session", symbol: "clock.badge.checkmark", moduleID: "voice_corrections"),
            NewsItem(id: "slip_feeds", title: "Ta fiche de paie sert partout", symbol: "doc.text.magnifyingglass", moduleID: "payslip_check"),
            NewsItem(id: "former_job", title: "Ton ancien taf ne lance plus de session", symbol: "building.2.crop.circle", moduleID: "reliability_center"),
            NewsItem(id: "search_noted", title: "Recherche : tout ce que t'as noté, au même endroit", symbol: "magnifyingglass", moduleID: "search"),
            NewsItem(id: "said_at_work", title: "« J'ai fini y a 20 min », « stop 14h » : compris", symbol: "text.bubble.fill", moduleID: "voice_corrections"),
            NewsItem(id: "just_a_place", title: "En vacances, plus de « Tu habites ici ? »", symbol: "xmark.circle.fill", moduleID: "reliability_center"),
            NewsItem(id: "deleted_stays", title: "Une session supprimée ne revient plus", symbol: "trash.fill", moduleID: "reliability_center"),
            NewsItem(id: "long_lunch", title: "Une longue pause le midi, plus aucune question", symbol: "fork.knife", moduleID: "breaks"),
            NewsItem(id: "same_month", title: "Le même mois de paie sur tous les écrans", symbol: "eurosign.circle.fill", moduleID: "pay"),
            NewsItem(id: "same_hours", title: "Les mêmes heures partout, nuits comprises", symbol: "clock.fill", moduleID: "pay"),
            NewsItem(id: "leave_carried", title: "Tes congés d'avant juin restent comptés", symbol: "sun.max.fill", moduleID: "leave"),
            NewsItem(id: "all_jobs", title: "Fin de mois compte tous tes jobs", symbol: "building.2.fill", moduleID: "month_forecast"),
            NewsItem(id: "swap_edit", title: "Un échange noté se modifie", symbol: "pencil", moduleID: "shift_swaps"),
            NewsItem(id: "name_is_enough", title: "Rendez-vous : « Dentiste », et le reste après", symbol: "calendar.badge.plus", moduleID: "appointments")
        ]),
        NewsEdition(title: "27 décembre", items: [
            NewsItem(id: "passed_by", title: "Juste passé au taf ? Un toucher, c'est retiré", symbol: "figure.walk", moduleID: "break_in"),
            NewsItem(id: "ask_how", title: "« Comment je note… ? » : la phrase, prête à écrire", symbol: "pencil.line", moduleID: "ask_assistant"),
            NewsItem(id: "ask_memos", title: "« C'est quoi le code du casier ? » : il te le donne", symbol: "lock.open.fill", moduleID: "ask_assistant"),
            NewsItem(id: "said_bought", title: "« J'ai acheté le lait » coche ta liste", symbol: "cart.fill", moduleID: "shopping_list"),
            NewsItem(id: "began_at", title: "« J'ai commencé à 9h » démarre ta session à 9 h", symbol: "play.circle.fill", moduleID: "ask_assistant"),
            NewsItem(id: "spoken_numbers", title: "« De neuf heures à midi » : lu, même en lettres", symbol: "waveform", moduleID: "voice_corrections"),
            NewsItem(id: "leave_suns", title: "Tes congés en soleils : pris, prévus, restants", symbol: "sun.max.fill", moduleID: "leave"),
            NewsItem(id: "days_in_a_row", title: "« Les 18, 19 et 21 9h-17h » : trois jours notés", symbol: "calendar.badge.plus", moduleID: "planning_text"),
            NewsItem(id: "in_your_place", title: "« Samedi c'est Tom qui te remplace » : jour enlevé", symbol: "person.2.fill", moduleID: "planning_text"),
            NewsItem(id: "past_line", title: "« 5 janvier 9h-12h » : l'oubli est noté", symbol: "clock.badge.checkmark", moduleID: "voice_corrections"),
            NewsItem(id: "copied_table", title: "Un tableau copié se lit comme un planning", symbol: "tablecells", moduleID: "planning_text"),
            NewsItem(id: "ask_if", title: "« Si je fais 25 h, je touche combien ? »", symbol: "questionmark.bubble", moduleID: "ask_assistant"),
            NewsItem(id: "in_eight", title: "« Lundi en 8 », « samedi de la semaine pro »", symbol: "calendar.badge.clock", moduleID: "planning_text"),
            NewsItem(id: "line_you", title: "« Léa : lundi, toi : jeudi » : que tes jours à toi", symbol: "person.fill.checkmark", moduleID: "planning_text"),
            NewsItem(id: "first_name_sam", title: "« Bonjour Sam » n'est plus un samedi", symbol: "text.bubble.fill", moduleID: "planning_text"),
            NewsItem(id: "capital_days", title: "Un tableau « LUN MAR MER » collé : lu juste", symbol: "tablecells.fill", moduleID: "planning_text"),
            NewsItem(id: "month_total", title: "« J'aurai fait combien d'heures fin janvier ? »", symbol: "sum", moduleID: "ask_assistant"),
            NewsItem(id: "holiday_leave", title: "Congés : un férié fermé ne te coûte plus un jour", symbol: "beach.umbrella.fill", moduleID: "leave"),
            NewsItem(id: "weekend_said", title: "« Ce week-end je bosse pas » : les deux jours", symbol: "sun.max.fill", moduleID: "ask_assistant"),
            NewsItem(id: "ask_own", title: "« Le numéro de Karim », « où en est mon objectif »", symbol: "phone.fill", moduleID: "ask_assistant"),
            NewsItem(id: "goal_said", title: "« Objectif 500 € pour le permis » : c'est posé", symbol: "target", moduleID: "savings"),
            NewsItem(id: "boss_name", title: "« Mon chef s'appelle Karim » : dans tes contacts", symbol: "person.crop.circle.badge.plus", moduleID: "work_contacts"),
            NewsItem(id: "applied_said", title: "« J'ai postulé chez Fnac » : relance prévue", symbol: "paperplane.fill", moduleID: "job_hunt"),
            NewsItem(id: "pay_day_said", title: "« Ma paie tombe le 5 » : c'est réglé", symbol: "calendar.badge.checkmark", moduleID: "pay_date"),
            NewsItem(id: "refused_leave", title: "« Ton congé est refusé » : ton taf reste là", symbol: "text.bubble.fill", moduleID: "planning_text"),
            NewsItem(id: "contract_hours_change", title: "« Mon contrat passe à 20h lundi » : tout suit", symbol: "doc.badge.clock", moduleID: "ask_assistant"),
            NewsItem(id: "pay_span", title: "« Ma paie va du 21 au 20 » : réglé d'une phrase", symbol: "calendar.badge.clock", moduleID: "pay_period"),
            NewsItem(id: "swap_days", title: "« J'échange samedi contre dimanche » suffit", symbol: "arrow.left.arrow.right", moduleID: "ask_assistant"),
            NewsItem(id: "contract_end", title: "« Mon contrat finit le 28 février » : c'est noté", symbol: "calendar.badge.checkmark", moduleID: "ask_assistant"),
            NewsItem(id: "not_coming", title: "« Reste chez toi samedi » : le créneau s'enlève", symbol: "house.fill", moduleID: "planning_text"),
            NewsItem(id: "two_dates", title: "« Mes heures du 1er au 15 ? » : la réponse est là", symbol: "calendar", moduleID: "ask_assistant"),
            NewsItem(id: "split_shift", title: "« 11h-23h, coupure 15h-18h » : deux services", symbol: "rectangle.split.2x1.fill", moduleID: "planning_text"),
            NewsItem(id: "next_ones", title: "« Mes prochains créneaux » : la liste d'un coup", symbol: "list.bullet.rectangle.fill", moduleID: "ask_assistant"),
            NewsItem(id: "minor_rules", title: "Moins de 18 ans : ton SMIC et ton heure limite", symbol: "person.badge.clock.fill", moduleID: "ask_assistant")
        ]),
        NewsEdition(title: "26 décembre", items: [
            NewsItem(id: "by_slot", title: "« Ouverture : Léa, Tom » : tes créneaux trouvés", symbol: "person.2.badge.gearshape.fill", moduleID: "planning_text"),
            NewsItem(id: "day_move", title: "« Viens dimanche au lieu de vendredi » : déplacé", symbol: "arrow.right.square.fill", moduleID: "planning_text"),
            NewsItem(id: "no_clock", title: "Pas pointé ? Sablier et bocal tournent quand même", symbol: "hourglass", moduleID: "end_of_day_countdown"),
            NewsItem(id: "midnight", title: "Le 31 à minuit, garde l'app ouverte", symbol: "sparkles", moduleID: "resolutions"),
            NewsItem(id: "past_expense", title: "« Taxi 18,50 hier » va au bon jour", symbol: "creditcard.fill", moduleID: "expenses"),
            NewsItem(id: "replaced_hours", title: "« Ton 14h-18h devient 10h-14h » : c'est remplacé", symbol: "arrow.left.arrow.right", moduleID: "planning_text"),
            NewsItem(id: "moment_hours", title: "« Lundi matin » sans heure : ton horaire habituel", symbol: "sun.horizon.fill", moduleID: "planning_text"),
            NewsItem(id: "week_pairs", title: "« Semaine paire, semaine impaire » aux bonnes dates", symbol: "calendar.badge.clock", moduleID: "planning_text"),
            NewsItem(id: "sheet_shapes", title: "Tableau d'équipe dans tous les sens : lu", symbol: "tablecells.badge.ellipsis", moduleID: "share_import"),
            NewsItem(id: "count_columns", title: "Tableau reçu : la pause et le total sont ignorés", symbol: "tablecells", moduleID: "share_import"),
            NewsItem(id: "plural_days", title: "« Les mardis 18h-22h » : toutes les semaines", symbol: "repeat", moduleID: "planning_text"),
            NewsItem(id: "chat_export", title: "Exporte ta discussion WhatsApp, le planning en sort", symbol: "square.and.arrow.down.on.square.fill", moduleID: "share_import"),
            NewsItem(id: "ask_plain", title: "« Combien je perds si je loupe demain ? »", symbol: "questionmark.bubble.fill", moduleID: "ask_assistant"),
            NewsItem(id: "chat_answer", title: "Le jour dans un message, l'heure dans l'autre : lu", symbol: "bubble.left.and.bubble.right.fill", moduleID: "planning_text"),
            NewsItem(id: "roster_codes", title: "« M = 6h-14h » : les codes d'équipe sont lus", symbol: "tablecells.badge.ellipsis", moduleID: "planning_text"),
            NewsItem(id: "agency_sms", title: "Colle le SMS de ton agence, il est lu", symbol: "text.bubble.fill", moduleID: "planning_text"),
            NewsItem(id: "comeback", title: "Reprise après un arrêt ou des congés : le bon mot", symbol: "arrow.uturn.forward.circle.fill", moduleID: "leave"),
            NewsItem(id: "ask_mission", title: "Demande-moi : intérim, stage, froid et chaleur", symbol: "thermometer.medium", moduleID: "ask_assistant"),
            NewsItem(id: "missions", title: "Intérim : la mission suivante se remplit seule", symbol: "shippingbox.fill", moduleID: "employment"),
            NewsItem(id: "trouble", title: "Caméra, tenue à laver, faute grave : Demande-moi", symbol: "exclamationmark.bubble.fill", moduleID: "ask_assistant"),
            NewsItem(id: "share_hours", title: "Tes heures au patron : le message est écrit", symbol: "paperplane.fill", moduleID: "share_summary"),
            NewsItem(id: "retro_job", title: "Fin de contrat : ton récap dans une valise", symbol: "suitcase.fill", moduleID: "recaps"),
            NewsItem(id: "season", title: "Saison, CDD, paie pas arrivée : demande", symbol: "sun.max.fill", moduleID: "ask_assistant"),
            NewsItem(id: "last_service", title: "Dernier service d'un contrat : l'Accueil le sait", symbol: "flag.checkered", moduleID: "experience_log"),
            NewsItem(id: "work_bag", title: "Taf après les cours : le sac rappelé le matin", symbol: "backpack.fill", moduleID: "departure_checklist"),
            NewsItem(id: "apprentice", title: "Alternance : salaire, CFA, congés, demande", symbol: "graduationcap.circle.fill", moduleID: "ask_assistant"),
            NewsItem(id: "service", title: "Coupure, repas, pourboires : Demande-moi sait", symbol: "fork.knife", moduleID: "ask_assistant"),
            NewsItem(id: "latehours", title: "Arrivée ratée : la vraie heure est retrouvée après", symbol: "clock.arrow.circlepath", moduleID: "missing_hours"),
            NewsItem(id: "nightreminders", title: "Fin de service à 23 h 30 ? Le rappel sonne", symbol: "bell.badge.fill", moduleID: "end_of_day_countdown"),
            NewsItem(id: "calmafterwork", title: "Les rappels attendent la fin de ton service", symbol: "bell.and.waves.left.and.right.fill", moduleID: "smart_notifications"),
            NewsItem(id: "openingmonth", title: "Le 1er, ta paie s'ouvre sur le mois fini", symbol: "calendar.badge.checkmark", moduleID: "pay"),
            NewsItem(id: "inclass", title: "En cours, l'Accueil dit quand ça finit", symbol: "graduationcap.fill", moduleID: "school_timetable"),
            NewsItem(id: "fulltime", title: "RTT, télétravail, retraite : Demande-moi répond", symbol: "briefcase.fill", moduleID: "ask_assistant"),
            NewsItem(id: "jobimport", title: "Deux jobs : l'import demande lequel", symbol: "building.2.crop.circle", moduleID: "planning_ocr"),
            NewsItem(id: "ignoredpicks", title: "« Pour toi » change quand tu ignores une carte", demo: .picks),
            NewsItem(id: "twojobs", title: "Deux jobs : chacun ses heures et sa paie", symbol: "building.2.fill", moduleID: "multi_employer"),
            NewsItem(id: "newjobday", title: "Premier jour, nuit, fin de contrat : le bon mot", symbol: "hand.wave.fill", moduleID: "employment"),
            NewsItem(id: "closinghour", title: "« 14h-fermeture » : l'app connaît l'heure", symbol: "door.left.hand.closed", moduleID: "planning_text"),
            NewsItem(id: "pastedtable", title: "Planning collé : tableau et « sauf jeudi » compris", symbol: "tablecells", moduleID: "planning_text"),
            NewsItem(id: "askwishes", title: "Dis « bonne année » à l'app, pour voir", symbol: "party.popper.fill", moduleID: "ask_assistant"),
            NewsItem(id: "notifthemes", title: "Notifications : tout un thème coupé d'un toucher", symbol: "bell.badge.fill", moduleID: "smart_notifications"),
            NewsItem(id: "nextjar", title: "Gains en direct dit ce que vaut ton prochain taf", symbol: "eurosign.circle.fill", moduleID: "live_earnings"),
            NewsItem(id: "tillcodes", title: "Codes de caisse : retrouvés d'un mot, appris au pavé", symbol: "circle.grid.3x3.fill", moduleID: "till_codes"),
            NewsItem(id: "livingobjects", title: "Tirelire, cadenas, réveil : touche-les pour voir", symbol: "hand.tap.fill", moduleID: "savings"),
            NewsItem(id: "messagesaid", title: "« Je peux pas venir samedi » : le message le sait", symbol: "text.bubble.fill", moduleID: "work_messages"),
            NewsItem(id: "askchain", title: "« Et dimanche ? » : Demande-moi suit la discussion", symbol: "bubble.left.and.bubble.right.fill", moduleID: "ask_assistant"),
            NewsItem(id: "lifehappens", title: "Grève, neige, deuil : tes droits, le message prêt", symbol: "cross.case.fill", moduleID: "ask_assistant"),
            NewsItem(id: "feastobjects", title: "Chaque fête a son dessin, et l'Accueil s'anime", symbol: "sparkles", moduleID: "holiday_outlook"),
            NewsItem(id: "feasts", title: "« Le prochain pont ? » : la date et le jour à poser", symbol: "party.popper", moduleID: "ask_assistant"),
            NewsItem(id: "calculator", title: "« 12 h à 13 euros » : le calcul est fait", symbol: "function", moduleID: "ask_assistant"),
            NewsItem(id: "resolutions", title: "Tes résolutions, comptées toutes seules", symbol: "lightbulb.fill", moduleID: "resolutions"),
            NewsItem(id: "fourweeks", title: "Cours et taf, quatre semaines d'un coup d'œil", symbol: "calendar", moduleID: "class_work_tradeoff"),
            NewsItem(id: "usualquestions", title: "Tes questions habituelles, reposées d'un toucher", symbol: "clock.arrow.circlepath", moduleID: "ask_assistant"),
            NewsItem(id: "moneygoal", title: "« Gagner 300 € de plus » : les heures qu'il faut", symbol: "target", moduleID: "ask_assistant"),
            NewsItem(id: "saidbreak", title: "« Je suis en pause » : lancée d'un toucher", symbol: "cup.and.saucer.fill", moduleID: "breaks"),
            NewsItem(id: "everyweek", title: "« Foot tous les mardis 18h » : noté chaque semaine", symbol: "repeat", moduleID: "appointments"),
            NewsItem(id: "classoff", title: "« Prof d'anglais absent jeudi » : le cours s'annule", symbol: "graduationcap", moduleID: "school_timetable"),
            NewsItem(id: "quicktyping", title: "Tape vite : « jdois 20 balles a lea », c'est lu", symbol: "text.bubble", moduleID: "ask_assistant"),
            NewsItem(id: "paydaywidget", title: "Widget : une pièce par jour jusqu'à la paie", symbol: "eurosign.circle", moduleID: "live_activity_widgets"),
            NewsItem(id: "untilpayday", title: "Jusqu'à la paie : combien tu peux dépenser par jour", symbol: "figure.walk.circle.fill", moduleID: "until_payday"),
            NewsItem(id: "subscriptions", title: "Mes abonnements : le total en heures de taf", symbol: "repeat.circle.fill", moduleID: "subscriptions"),
            NewsItem(id: "walletcards", title: "Mes cartes : la bonne s'ouvre au bon magasin", symbol: "creditcard.fill", moduleID: "wallet_cards"),
            NewsItem(id: "rights", title: "« Je peux refuser ? » : la règle et son lien", symbol: "checkmark.shield.fill", moduleID: "ask_assistant"),
            NewsItem(id: "paidmonths", title: "Date de paie : tes paies reçues, mois par mois", symbol: "chart.bar.xaxis", moduleID: "pay_date"),
            NewsItem(id: "shortones", title: "« Resto vendredi soir », « focus 25 min » : dis-le", symbol: "text.bubble.fill", moduleID: "ask_assistant"),
            NewsItem(id: "debts", title: "« Paul me doit 15 € » : qui doit quoi, en balance", symbol: "arrow.left.arrow.right.circle.fill", moduleID: "debts"),
            NewsItem(id: "timewish", title: "« 2h de sport jeudi » : l'app trouve le trou", demo: .fill),
            NewsItem(id: "grades", title: "« 14 en maths » : ta moyenne et la note à viser", demo: .grade, moduleID: "grades"),
            NewsItem(id: "todos", title: "À faire : l'app te le rappelle quand t'es libre", symbol: "checklist.unchecked", moduleID: "todos"),
            NewsItem(id: "driving", title: "Mon permis : tes heures de conduite sur la route", symbol: "car.fill", moduleID: "driving_licence"),
            NewsItem(id: "appointments", title: "« dentiste jeudi 15h » : posé, avec son rappel", symbol: "calendar.badge.plus", moduleID: "appointments"),
            NewsItem(id: "asknumbers", title: "« Ma plus grosse semaine ? » : réponse en barres", symbol: "chart.bar.fill", moduleID: "ask_assistant"),
            NewsItem(id: "planchange", title: "Planning en une phrase : « annule samedi »", symbol: "calendar.badge.clock", moduleID: "ask_assistant"),
            NewsItem(id: "noted", title: "« J'ai rendu les clés » : c'est coché", symbol: "checkmark.circle.fill", moduleID: "ask_assistant"),
            NewsItem(id: "sameweek", title: "« Pareil que la semaine dernière » : c'est posé", symbol: "doc.on.doc.fill", moduleID: "ask_assistant"),
            NewsItem(id: "askeveryday", title: "« Je peux sortir vendredi ? » : Demande-moi sait", symbol: "bubble.left.and.text.bubble.right.fill", moduleID: "ask_assistant"),
            NewsItem(id: "askweek", title: "Demande-moi : « j'ai quoi cette semaine ? »", symbol: "bubble.left.fill", moduleID: "ask_assistant"),
            NewsItem(id: "personalrows", title: "Planning : tes jours J et tes leçons à leur jour", symbol: "calendar", moduleID: "big_day"),
            NewsItem(id: "jobperks", title: "T'as droit à quoi ? Cinq coupons à réclamer", symbol: "ticket.fill", moduleID: "job_perks"),
            NewsItem(id: "sirinote", title: "Siri : « Note un truc dans Life Tracker »", symbol: "mic.fill", moduleID: "live_activity_widgets"),
            NewsItem(id: "saidleave", title: "Écris « malade demain » : le congé se remplit", symbol: "sun.max.fill", moduleID: "ask_assistant"),
            NewsItem(id: "dayoff", title: "En congé, plus aucun rappel ne parle du taf", symbol: "bell.slash.fill", moduleID: "leave"),
            NewsItem(id: "askwork", title: "Demande-moi : malade, démission, pause, chômage", symbol: "bubble.left.and.bubble.right.fill", moduleID: "ask_assistant"),
            NewsItem(id: "familyleave", title: "Famille, JDC : des jours payés hors congés", symbol: "person.2.fill", moduleID: "leave"),
            NewsItem(id: "holidayclosed", title: "Férié et magasin fermé : ce jour t'est payé", symbol: "door.garage.closed", moduleID: "holiday_outlook"),
            NewsItem(id: "joblossright", title: "Fin de contrat : as-tu droit au chômage ?", symbol: "checkmark.seal.fill", moduleID: "leaving_job"),
            NewsItem(id: "accident", title: "Accident au taf : le message, et ce que tu touches", symbol: "bandage.fill", moduleID: "work_messages"),
            NewsItem(id: "sickpay", title: "Malade ? Ce que la Sécu te verse, jour par jour", symbol: "cross.case.fill", moduleID: "leave"),
            NewsItem(id: "hoursraise", title: "12 semaines au-dessus : ton contrat doit suivre", symbol: "arrow.up.forward.circle.fill", moduleID: "contract_hours"),
            NewsItem(id: "cityyear", title: "Ta ville de l'année : douze quartiers à envoyer", symbol: "building.2.crop.circle.fill", moduleID: "heatmap"),
            NewsItem(id: "smicgap", title: "Taux sous le SMIC : le rattrapage chiffré", symbol: "arrow.up.right.circle.fill", moduleID: "work_messages")
        ]),
        NewsEdition(title: "25 décembre", items: [
            NewsItem(id: "groceries", title: "Courses : ta liste t'attend à l'entrée du magasin", symbol: "cart.fill", moduleID: "shopping_list"),
            NewsItem(id: "citywidget", title: "Widget : ta ville, avec le ciel de l'heure", symbol: "building.2.fill", moduleID: "live_activity_widgets"),
            NewsItem(id: "internpay", title: "Stage de plus de deux mois : ce qu'il doit payer", symbol: "graduationcap.fill", moduleID: "internship_log"),
            NewsItem(id: "city", title: "Ta ville du mois : un immeuble par journée", symbol: "building.2.fill", moduleID: "heatmap"),
            NewsItem(id: "owed", title: "Paie : tout ce qu'on te doit, au même endroit", symbol: "eurosign.circle.fill", moduleID: "pay"),
            NewsItem(id: "transit", title: "Abonnement de transport : la part qu'on te doit", symbol: "tram.fill", moduleID: "travel_cost"),
            NewsItem(id: "lateanswer", title: "Notif « Tu y es ? » : réponds « En retard »", symbol: "bell.badge.fill", moduleID: "delay_log"),
            NewsItem(id: "sirilate", title: "Siri : « Je suis en retard avec Life Tracker »", symbol: "mic.fill", moduleID: "delay_log"),
            NewsItem(id: "workmessage", title: "Message au taf : retard, malade, paie, déjà écrit", symbol: "bubble.right.fill", moduleID: "work_messages"),
            NewsItem(id: "cv", title: "Mon CV : déjà rempli, à envoyer en PDF", symbol: "doc.text.fill", moduleID: "experience_log"),
            NewsItem(id: "stamp", title: "Stage : ta semaine au cahier, tamponnée « Vu »", symbol: "text.book.closed.fill", moduleID: "internship_log"),
            NewsItem(id: "overrun", title: "Fini plus tard que prévu : noté d'un toucher", symbol: "clock.badge.exclamationmark", moduleID: "extra_time"),
            NewsItem(id: "offer", title: "Dernière minute : tes réponses déjà écrites", symbol: "bubble.left.and.bubble.right.fill", moduleID: "last_minute_offer"),
            NewsItem(id: "diff", title: "Planning changé : garde ou refuse un par un", symbol: "arrow.left.arrow.right", moduleID: "planning_diff"),
            NewsItem(id: "since", title: "Lieux : « Tu y es depuis », toujours affiché", symbol: "location.fill", demo: .pin),
            NewsItem(id: "team", title: "Mon équipe : qui est là, qui prend ta suite", symbol: "person.3.fill", moduleID: "team_swaps"),
            NewsItem(id: "postit", title: "Mémos de lieu : un post-it, touche pour le soulever", symbol: "note.text", moduleID: "place_memos"),
            NewsItem(id: "spike", title: "Frais : chaque ticket s'embroche sur le pique-notes", symbol: "pin.fill", moduleID: "expenses"),
            NewsItem(id: "badge", title: "Badgeuse : pose ton badge sur la borne", symbol: "person.text.rectangle.fill", moduleID: "badge_reminder"),
            NewsItem(id: "flashcards", title: "Fiches : tape, retourne, balaye, retiens", demo: .flip, moduleID: "flashcards"),
            NewsItem(id: "triproad", title: "Coût du trajet : la route se dessine, le prix suit", symbol: "car.fill", moduleID: "travel_cost"),
            NewsItem(id: "askmore", title: "Dis « j'ai fini à 21 h hier », c'est corrigé", demo: .type, moduleID: "ask_assistant"),
            NewsItem(id: "dayfilm", title: "Rejoue ta journée : le film de tes lieux", demo: .film, moduleID: "day_replay"),
            NewsItem(id: "suitcase", title: "Vacances : une valise, un autocollant par étape", symbol: "suitcase.fill", moduleID: "vacation_prep"),
            NewsItem(id: "breakcup", title: "Pause : ta tasse se vide, touche-la pour finir", symbol: "cup.and.saucer.fill", moduleID: "breaks"),
            NewsItem(id: "habitplan", title: "Planning : ta semaine d'habitude, déjà prête", symbol: "arrow.triangle.2.circlepath", moduleID: "plan_proposals"),
            NewsItem(id: "wallpaper", title: "Ta semaine en fond d'écran, un pic par jour", demo: .peaks),
            NewsItem(id: "homework", title: "Devoirs : tape une ligne, l'app devine le jour", demo: .homework, moduleID: "homework"),
            NewsItem(id: "meetup", title: "On se voit quand ? Un code, vos moments libres", demo: .meet, moduleID: "meet_up"),
            NewsItem(id: "tips", title: "Pourboires : remplis ton verre, vois ton bon soir", demo: .glass, moduleID: "tips"),
            NewsItem(id: "leaving", title: "Tu quittes un job ? Ta dernière paie, calculée", demo: .box, moduleID: "leaving_job"),
            NewsItem(id: "quicknote", title: "Tape « maths ex 12 pour jeudi », c'est noté", demo: .type, moduleID: "homework"),
            NewsItem(id: "studymap", title: "Révisions : touche un trou de ta semaine", demo: .week, moduleID: "study_slots"),
            NewsItem(id: "bigday", title: "Le jour J : une page par jour, et son widget", demo: .tear, moduleID: "big_day"),
            NewsItem(id: "duel", title: "Deux jobs, lequel ? Compare avec une offre", demo: .duel, moduleID: "job_duel"),
            NewsItem(id: "sorting", title: "Outils, Modifier : tes favoris choisis en glissant", symbol: "rectangle.stack.fill", demo: .cards),
            NewsItem(id: "ruler", title: "Session oubliée : étire-la sur ta journée", demo: .stretch),
            NewsItem(id: "wakedrag", title: "Réveil : glisse-le sur ta matinée", symbol: "alarm.fill", moduleID: "wake_alarm"),
            NewsItem(id: "sky", title: "Ta fin de semaine : vois ton temps libre", symbol: "sun.horizon.fill", moduleID: "weekend_preview"),
            NewsItem(id: "planwidget", title: "Nouveau widget : tes sept prochains jours", demo: .week, moduleID: "live_activity_widgets"),
            NewsItem(id: "leaveideas", title: "Congés : quand poser pour souffler plus longtemps", symbol: "sun.max.fill", moduleID: "leave"),
            NewsItem(id: "earningscurve", title: "Fin de mois : regarde ta paie monter", demo: .curve, moduleID: "month_forecast"),
            NewsItem(id: "bittencoin", title: "Ce que le trajet mange sur ton heure", demo: .coin, moduleID: "true_hourly_rate"),
            NewsItem(id: "weekshape", title: "Ta semaine type, avant et maintenant", symbol: "chart.bar.fill", moduleID: "self_compare"),
            NewsItem(id: "route", title: "Pars maintenant : ta route et ta marge, dessinées", symbol: "figure.walk", moduleID: "travel_departure"),
            NewsItem(id: "arrivals", title: "Régularité : chaque arrivée est un point", symbol: "circle.grid.3x3.fill", moduleID: "regularity"),
            NewsItem(id: "holidayweek", title: "Fériés : ceux que tu perds le week-end", symbol: "flag.fill", moduleID: "holiday_outlook"),
            NewsItem(id: "yearribbon", title: "Toutes tes vacances en un ruban", symbol: "calendar", moduleID: "school_calendar"),
            NewsItem(id: "trace", title: "Session : ton avance et ton retard, dessinés", demo: .fill),
            NewsItem(id: "tripdots", title: "Temps de trajet : tous tes trajets d'un coup d'œil", symbol: "car.fill", moduleID: "travel_calibration"),
            NewsItem(id: "slip", title: "Fiche de paie : l'écart se voit d'un coup", symbol: "doc.text.magnifyingglass", moduleID: "payslip_check"),
            NewsItem(id: "yeargrid", title: "Tes dimanches et tes soirées, mois par mois", symbol: "square.grid.3x3.fill", moduleID: "constraint_counters"),
            NewsItem(id: "scale", title: "Échanges : une balance dit qui doit des heures", symbol: "scalemass.fill", moduleID: "shift_swaps"),
            NewsItem(id: "jobhunt", title: "Mes candidatures : qui relancer, et quand", demo: .plane, moduleID: "job_hunt"),
            NewsItem(id: "hire", title: "Entretien d'embauche : entraîne-toi en cartes", demo: .cards, moduleID: "interview_prep"),
            NewsItem(id: "bag", title: "Avant de partir : remplis ton sac d'un toucher", demo: .bag, moduleID: "departure_checklist"),
            NewsItem(id: "bed", title: "À quelle heure te coucher pour dormir 8\u{00A0}h", demo: .night, moduleID: "short_night"),
            NewsItem(id: "breath", title: "Journée difficile ? Souffle une minute", demo: .breath, moduleID: "rough_day"),
            NewsItem(id: "bac", title: "Ma note au bac : ce qu'il te faut sur le reste", demo: .grade, moduleID: "bac_grade"),
            NewsItem(id: "parcoursup", title: "Parcoursup : les dates limites te préviennent", symbol: "signpost.right.fill", moduleID: "parcoursup"),
            NewsItem(id: "price", title: "Un prix, en heures de taf", demo: .tag, moduleID: "price_tag"),
            NewsItem(id: "exams", title: "Bac, brevet, CAP : chaque jour avant l'épreuve", demo: .path, moduleID: "exam_mode"),
            NewsItem(id: "deck", title: "Avant de signer : trie ton contrat en cartes", demo: .cards, moduleID: "contract_check"),
            NewsItem(id: "garden", title: "Concentration : fais pousser ton jardin", demo: .plant, moduleID: "focus"),
            NewsItem(id: "jar", title: "Épargne : un bocal par objectif", demo: .jar, moduleID: "savings"),
            NewsItem(id: "jarwidget", title: "Deux widgets : ton bocal et tes examens", symbol: "square.grid.2x2.fill", moduleID: "live_activity_widgets"),
            NewsItem(id: "sand", title: "Fin de journée : retourne le sablier", demo: .sand, moduleID: "end_of_day_countdown"),
            NewsItem(id: "carry", title: "Planning du mois : déplace un jour au doigt", demo: .carry),
            NewsItem(id: "simulator", title: "Simulateur : touche un horaire, vois la paie", symbol: "slider.horizontal.3", moduleID: "simulator"),
            NewsItem(id: "trophees", title: "Tes trophées : des pin's à gagner", demo: .pin, moduleID: "trophees"),
            NewsItem(id: "poster", title: "Envoie ta semaine en affiche", demo: .poster),
            NewsItem(id: "ticket", title: "Taf fini ? Ton ticket s'imprime", demo: .ticket),
            NewsItem(id: "dial", title: "Accueil : garde le doigt sur l'anneau et tourne", demo: .dial),
            NewsItem(id: "carcost", title: "Coût du trajet : la puissance de ta voiture suffit", symbol: "fuelpump.fill", moduleID: "travel_cost"),
            NewsItem(id: "months", title: "Sessions : un mois à la fois", demo: .weekend),
            NewsItem(id: "premiums", title: "Primes à venir : dimanches et fériés comptés", symbol: "star.circle.fill", moduleID: "premium_planner"),
            NewsItem(id: "lexicon", title: "Touche la phrase de l'Accueil, une autre arrive", demo: .phrase),
            NewsItem(id: "weekend", title: "Tes samedis et tes dimanches, dans le récap", demo: .weekend, moduleID: "recaps"),
            NewsItem(id: "picks", title: "« Pour toi » : la bonne fonction au bon moment", demo: .picks),
            NewsItem(id: "fill", title: "Les champs se remplissent d'un toucher", demo: .fill),
            NewsItem(id: "speed", title: "Tout s'ouvre plus vite", demo: .speed)
        ]),
        NewsEdition(title: "24 décembre", items: [
            NewsItem(id: "back", title: "Glisse vers la droite pour revenir", demo: .back),
            NewsItem(id: "row", title: "Glisse une ligne pour la valider ou la supprimer", demo: .row),
            NewsItem(id: "shake", title: "Secoue pour annuler", demo: .shake),
            NewsItem(id: "tab", title: "Retouche l'onglet Outils pour chercher", demo: .tab),
            NewsItem(id: "type", title: "Tape « samedi 14h 18h » ou « frais 12 » : c'est prêt", demo: .type),
            NewsItem(id: "recaps", title: "Un récap différent chaque mois", symbol: "gift.fill", moduleID: "recaps"),
            NewsItem(id: "ask", title: "Demande-moi connaît tes questions du moment", symbol: "text.bubble.fill", moduleID: "ask_assistant"),
            NewsItem(id: "widget", title: "Widget « Pour toi » et Siri", symbol: "square.grid.2x2.fill", moduleID: "live_activity_widgets")
        ])
    ]

    static var items: [NewsItem] { return editions.flatMap { $0.items } }

    static func seen(_ stored: String) -> Set<String> {
        return stored == oldMark ? oldItems : Set(stored.split(separator: ",").map(String.init))
    }

    /// Ce qui n'a jamais été lu, la nouveauté la plus récente en tête.
    static func fresh(stored: String) -> [NewsItem] {
        let known: Set<String> = seen(stored)
        return items.filter { !known.contains($0.id) }
    }

    /// Annoncé à qui connaît déjà l'app : le premier jour, tout est nouveau.
    static func waiting(stored: String, sessions: Int) -> [NewsItem] {
        return sessions > 0 ? fresh(stored: stored) : []
    }

    static func stored(in defaults: UserDefaults = .standard) -> String {
        return defaults.string(forKey: key) ?? ""
    }

    static func markRead(in defaults: UserDefaults = .standard) {
        defaults.set(items.map { $0.id }.joined(separator: ","), forKey: key)
    }
}
