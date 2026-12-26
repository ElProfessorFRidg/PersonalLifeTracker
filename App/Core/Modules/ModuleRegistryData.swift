// Données du registre, extraites de spec/MODULES.md (section 1, une entrée par ligne du tableau).
// Pour livrer un module : passer isAvailable à true ici (une seule ligne) quand son écran existe.
import Foundation

extension ModuleRegistry {
    static let group1: [ModuleDefinition] = [
        ModuleDefinition(id: "planning_ocr", title: "Planning par photo, alerte de planning tardif", summary: "Importe tes horaires à partir d’une photo de ton planning.", step: 7, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "place_discovery", title: "Découverte automatique des lieux", summary: "Repère les endroits où tu passes souvent et te propose de les ajouter.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "employment", title: "Employeurs, contrats, fin de contrat", summary: "Garde tes employeurs, tes contrats et leurs dates de fin.", step: 5, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "pay", title: "Salaire, paie, conventions, primes, historique des taux", summary: "Estime ta paie à partir de tes heures, sans rien envoyer nulle part.", step: 5, defaultOn: true, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "school_calendar", title: "Calendrier scolaire, vacances, jours fériés", summary: "Vacances scolaires et jours fériés dans tes semaines.", step: 9, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "notes", title: "Notes de journée", summary: "Une petite note par journée, quand tu veux.", step: 9, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "search", title: "Recherche globale", summary: "Retrouve une session, un lieu ou une note en quelques lettres.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "weekly_review", title: "Revue de la semaine", summary: "Un point rapide chaque semaine sur ce que tu as fait.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "recaps", title: "Bilans mensuels et annuels", summary: "Un chiffre par jour, et tes bilans de la semaine, du mois et de l'année.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "live_activity_widgets", title: "Live Activity, widgets, App Intents, contrôles, galerie de widgets", summary: "Écran verrouillé, widgets et raccourcis pour suivre ta session.", step: 8, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "missing_hours", title: "Détection d'heures manquantes", summary: "Te signale les heures qui semblent manquer.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "contract_hours", title: "Équilibrage des heures du contrat, compteurs, repos compensateur, alerte de quota", summary: "Suit tes heures par rapport au quota de ton contrat.", step: 6, defaultOn: true, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "pattern_detection", title: "Détection de motifs de planning", summary: "Repère tes rythmes de planning habituels.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "schedule_archive", title: "Historique des plannings", summary: "Retrouve et compare tes semaines passées.", step: 10, defaultOn: true, requires: ["planning_ocr"], isAvailable: true),
        ModuleDefinition(id: "now_card", title: "Carte Maintenant (ActionEngine)", summary: "La seule chose à faire maintenant, en haut de l'Accueil.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "smart_notifications", title: "Notifications", summary: "Choisis lesquelles tu reçois, et quand elles se taisent.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "data_trust", title: "Score de fiabilité des données", summary: "Un score par semaine, par jour et par lieu, avec ce qu'il reste à vérifier.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "undo_safety", title: "Annuler partout et instantanés", summary: "Annuler partout, avec des instantanés quotidiens de tes données.", step: 2, defaultOn: true, requires: [], isAvailable: true),
    ]

    static let group2: [ModuleDefinition] = [
        ModuleDefinition(id: "place_calibration", title: "Auto-calibration des lieux", summary: "Ajuste tout seul la taille de tes lieux selon tes passages.", step: 3, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "battery_recovery", title: "Récupération après batterie vide", summary: "Reconstitue ta journée si ton téléphone s'est éteint.", step: 3, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "detection_help", title: "Assistant de dépannage de la détection", summary: "Un assistant pour comprendre pourquoi une détection a raté.", step: 3, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "multi_employer", title: "Plusieurs employeurs", summary: "Gère plusieurs employeurs en même temps.", step: 10, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "leave", title: "Congés payés", summary: "Compte tes congés payés acquis et pris.", step: 6, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "simulator", title: "Simulateur et semaine en direct", summary: "Ajoute des créneaux imaginaires et vois ce que ça change.", step: 10, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "pay_date", title: "Date de paie attendue", summary: "Te dit quand ta paie devrait arriver.", step: 10, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "tax_threshold", title: "Seuil fiscal", summary: "Suit tes salaires de l'année face au seuil étudiant.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "exam_mode", title: "Mode examens", summary: "Bac, brevet ou CAP aux dates officielles, jour par jour.", step: 9, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "breaks", title: "Pauses", summary: "Suit tes pauses pendant les sessions.", step: 9, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "short_night", title: "Alerte nuit courte", summary: "Te prévient quand la nuit risque d'être courte.", step: 9, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "study_slots", title: "Créneaux libres de révision", summary: "Trouve les créneaux libres pour réviser.", step: 9, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "travel_departure", title: "Trajet et Pars maintenant", summary: "Calcule le trajet et te dit quand partir.", step: 9, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "travel_cost", title: "Coût du trajet", summary: "Combien tes trajets vers le taf te coûtent.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "going_home", title: "Je rentre", summary: "Un message prêt à envoyer avec ton heure d'arrivée.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "savings", title: "Objectifs d'épargne", summary: "Des objectifs d'épargne liés à ta paie estimée.", step: 10, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "send_hours_reminder", title: "Rappel d'envoi des heures", summary: "Te rappelle chaque mois d'envoyer tes heures.", step: 10, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "focus", title: "Concentration", summary: "Un minuteur qui sonne même app fermée, et une plante qui pousse pendant ce temps.", step: 11, defaultOn: false, requires: [], isAvailable: true),
    ]

    static let group3: [ModuleDefinition] = [
        ModuleDefinition(id: "nfc", title: "Tag NFC", summary: "Pointe en posant ton téléphone sur un tag.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "biometric_lock", title: "Verrouillage Face ID", summary: "Demande Face ID ou ton code pour ouvrir l'app.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "icloud", title: "Sauvegarde iCloud", summary: "Explique pourquoi pas de synchro et t'aide à sauvegarder dans iCloud Drive.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "expenses", title: "Suivi des frais", summary: "Note tes frais liés au travail ou aux cours.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "replacements", title: "Remplacements", summary: "Compte à part tes heures de remplacement.", step: 10, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "regularity", title: "Statistiques de régularité", summary: "Tes heures d'arrivée et de départ, sans jugement.", step: 10, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "contract_journal", title: "Journal de contrat", summary: "Les dates clés et échanges avec ton employeur.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "vacation_mode", title: "Mode vacances de l'app", summary: "Met la détection et les rappels en pause pendant tes vacances.", step: 10, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "work_contacts", title: "Contacts du taf", summary: "Appeler ou prévenir ton responsable en un tap.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "badge_reminder", title: "Rappel de badgeuse", summary: "Pense à badger, et compare avec les heures de ton employeur.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "departure_checklist", title: "Check avant de partir", summary: "Ta liste à cocher avant le taf ou les cours.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "voice_corrections", title: "Corrections à la voix", summary: "Dicte « J'ai fini à 21 h 30 hier », je corrige après ton accord.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "weekly_balance", title: "Équilibre de la semaine", summary: "Ce que ta semaine laisse de temps libre.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "share_summary", title: "Résumé partageable", summary: "Envoie tes heures de la semaine ou du mois depuis Stats.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "proof_pack", title: "Dossier justificatif", summary: "Un PDF de tes heures sur une période, prêt à envoyer.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "shift_swaps", title: "Carnet d'échanges de créneaux", summary: "Note qui doit quel créneau à qui.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "end_of_day_countdown", title: "Compte à rebours de fin de journée", summary: "Combien de temps il te reste avant la fin.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "rough_day", title: "Journée difficile", summary: "Marque une journée compliquée en un tap, pour toi seul.", step: 11, defaultOn: false, requires: [], isAvailable: true),
    ]

    static let group4: [ModuleDefinition] = [
        ModuleDefinition(id: "premium_planner", title: "Primes de dimanche et de férié à venir", summary: "Les dimanches et fériés à venir et ce qu'ils rapporteraient.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "month_forecast", title: "Prévision du solde de fin de mois", summary: "Ce qu'il devrait te rester à la fin du mois.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "morning_brief", title: "Brief du matin", summary: "Tes créneaux du jour dans une notification le matin.", step: 10, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "schedule_rotation", title: "Rotation de planning A/B", summary: "Préremplit tes semaines A et B.", step: 10, defaultOn: false, requires: ["planning_ocr"], isAvailable: true),
        ModuleDefinition(id: "rest_alert", title: "Alerte de jours consécutifs et de repos", summary: "Te prévient des séries de jours et des repos courts.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "share_import", title: "Import par la feuille de partage (et planning par texte)", summary: "Importe un planning collé ou depuis un fichier.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "payslip_check", title: "Vérificateur de fiche de paie", summary: "Compare ta fiche de paie avec tes heures, ligne par ligne.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "interview_prep", title: "Préparation d'entretien", summary: "Des faits tirés de tes données avant un entretien.", step: 11, defaultOn: false, requires: ["employment", "pay"], isAvailable: true),
        ModuleDefinition(id: "availability_planner", title: "Générateur de disponibilités", summary: "Prépare le message de tes disponibilités.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "end_prediction", title: "Prédiction d'heure de fin", summary: "Estime ta vraie heure de fin à partir du passé.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "experience_log", title: "Mon CV", summary: "Ton CV rempli avec tes vrais jobs, à envoyer en PDF.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "planning_diff", title: "Détecteur de changements de planning", summary: "Montre ce qui a changé dans une semaine déjà connue.", step: 10, defaultOn: false, requires: ["planning_ocr"], isAvailable: true),
        ModuleDefinition(id: "tamper_log", title: "Journal infalsifiable", summary: "Scelle tes heures confirmées pour repérer une modification.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "load_forecast", title: "Prévision de charge", summary: "Repère les semaines chargées à l'avance.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "exam_budget", title: "Mode bac en approche", summary: "Combien bosser sans casser tes révisions.", step: 11, defaultOn: false, requires: ["exam_mode"], isAvailable: true),
        ModuleDefinition(id: "return_recap", title: "Retour de congé", summary: "Le point après une absence.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "heatmap", title: "Carte de chaleur annuelle", summary: "Une carte de chaleur de ton année.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "place_memos", title: "Mémos de lieu", summary: "Tes notes affichées quand tu es sur place.", step: 11, defaultOn: false, requires: [], isAvailable: true),
    ]

    static let group5: [ModuleDefinition] = [
        ModuleDefinition(id: "travel_calibration", title: "Cohérence du trajet", summary: "Tes vrais temps de trajet entre deux lieux.", step: 11, defaultOn: false, requires: ["travel_departure"], isAvailable: true),
        ModuleDefinition(id: "delay_log", title: "Trace de retard", summary: "Note un retard en un tap et préviens ton responsable.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "pay_reconciliation", title: "Régularisation des heures payées", summary: "Compare les heures faites et payées sur plusieurs mois.", step: 11, defaultOn: false, requires: ["pay", "contract_hours"], isAvailable: true),
        ModuleDefinition(id: "plan_proposals", title: "Plannings proposés", summary: "Propose des plannings qui respectent tes contraintes.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "holiday_outlook", title: "Jours fériés de l'année", summary: "Les fériés, ton planning et les ponts.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "self_compare", title: "Comparaison avec ton passé", summary: "Tes 4 dernières semaines comparées à celles d'avant.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "blocked_periods", title: "Périodes bloquées", summary: "Bloque un jour ou une plage et vois ce que ça change.", step: 10, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "class_work_tradeoff", title: "Arbitrage cours contre travail", summary: "Ce que tu gagnes et ce que tu manques, sans décider à ta place.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "weekend_preview", title: "Aperçu de ta fin de semaine", summary: "Ce qui t'attend sur tes prochains jours.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "low_period_alert", title: "Anticipation des périodes creuses", summary: "Repère les semaines sous ton quota.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "vacation_prep", title: "Prêt à partir en vacances", summary: "Ta liste avant de partir en vacances.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "team_swaps", title: "Équipe et échanges malins", summary: "Avec qui tu bosses, et qui peut échanger.", step: 11, defaultOn: false, requires: ["planning_ocr"], isAvailable: true),
        ModuleDefinition(id: "planning_text", title: "Planning par texte", summary: "Colle un message, tes créneaux sont lus.", step: 10, defaultOn: false, requires: ["planning_ocr"], isAvailable: true),
        ModuleDefinition(id: "live_earnings", title: "Compteur de gains en direct", summary: "Ce que tu as gagné depuis le début de la session.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "true_hourly_rate", title: "Vrai taux horaire", summary: "Ce que rapporte une heure, trajets et frais compris.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "notice_check", title: "Délai de prévenance", summary: "Vérifie si un créneau a été annoncé assez tôt.", step: 11, defaultOn: false, requires: ["planning_ocr", "employment"], isAvailable: true),
        ModuleDefinition(id: "backup_signals", title: "Signaux de secours (Wi-Fi, Bluetooth, CarPlay, charge, NFC)", summary: "Note ton arrivée avec le Wi-Fi, CarPlay, le Bluetooth ou le chargeur.", step: 10, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "folder_backup", title: "Sauvegarde automatique dans un dossier Fichiers", summary: "Une copie de tes données par jour dans un dossier de ton choix, et l'import.", step: 10, defaultOn: true, requires: [], isAvailable: true),
    ]

    static let group6: [ModuleDefinition] = [
        ModuleDefinition(id: "privacy_shield", title: "Protection à la capture et mode démo", summary: "Cache l'app quand tu en sors et la montre avec des données inventées.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "ask_assistant", title: "Demande-moi tout (assistant local)", summary: "Pose une question sur tes heures, je calcule la réponse.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "break_in", title: "Phase de rodage", summary: "Au début, quelques questions rapides pour mieux te suivre.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "clock_check", title: "Contrôle de l'horloge", summary: "Vérifie que l'horloge de ton téléphone est cohérente.", step: 3, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "age_rules", title: "Règles selon l'âge", summary: "Les repères légaux de temps de travail à ton âge.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "last_minute_offer", title: "Demande de dernière minute", summary: "Mesure l'effet d'un créneau proposé par message.", step: 11, defaultOn: false, requires: ["planning_text"], isAvailable: true),
        ModuleDefinition(id: "school_timetable", title: "Emploi du temps scolaire", summary: "Ton emploi du temps de cours, semaine par semaine.", step: 9, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "extra_time", title: "Temps annexes", summary: "Briefing, habillage, rangement : garde-en la trace.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "constraint_counters", title: "Compteurs de contraintes", summary: "Dimanches, fériés, soirées et nuits travaillés.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "pay_period", title: "Période de paie personnalisée", summary: "Une paie du 26 au 25 ? Règle tes périodes.", step: 10, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "contract_check", title: "Vérificateur de contrat avant signature", summary: "Les points à regarder avant de signer.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "internship_log", title: "Carnet de stage ou d'alternance", summary: "Journal de bord et fiche à faire signer.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "day_replay", title: "Rejouer ma journée", summary: "Revois ta journée événement par événement.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "glossary", title: "Termes expliqués", summary: "Brut, net, heures complémentaires : chaque mot en deux phrases.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "multi_site", title: "Déplacements entre sites", summary: "Les trajets entre deux lieux de taf.", step: 11, defaultOn: false, requires: ["employment"], isAvailable: true),
        ModuleDefinition(id: "calendar_constraints", title: "Agenda perso comme contrainte", summary: "Évite tes rendez-vous du calendrier.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "day_assistant", title: "Assistant de journée (détection de l'inhabituel)", summary: "Résume ta journée et te montre ce qui sort de l'ordinaire.", step: 10, defaultOn: true, requires: [], isAvailable: true),
        ModuleDefinition(id: "reliability_center", title: "Centre de fiabilité", summary: "Dit si tout marche et quoi régler en premier.", step: 10, defaultOn: true, requires: [], isAvailable: true),
    ]

    /// Ajoutées hors de la spec.
    static let extras: [ModuleDefinition] = [
        ModuleDefinition(id: "wake_alarm", title: "Réveil automatique", summary: "Un réveil réglé tout seul d'après ton taf et tes cours.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "trophees", title: "Trophées", summary: "Des pin's à gagner avec tes vraies heures.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "price_tag", title: "Le prix en heures", summary: "Un prix, en heures de taf et en jours de ton planning.", step: 11, defaultOn: false, requires: ["pay"], isAvailable: true),
        ModuleDefinition(id: "bac_grade", title: "Ma note au bac", summary: "Tes notes, tes coefficients, et ce qu'il te faut sur le reste.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "parcoursup", title: "Parcoursup", summary: "Les dates limites et tes vœux, avec des rappels.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "job_hunt", title: "Mes candidatures", summary: "Où tu as postulé, qui relancer, et tes entretiens.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "job_duel", title: "Deux jobs, lequel ?", summary: "Ton job et une offre : la paie, le temps, et ton heure une fois le trajet compté.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "big_day", title: "Le jour J", summary: "Concert, permis, voyage : les jours qui restent, et ton taf d'ici là.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "homework", title: "Devoirs", summary: "Une ligne suffit : la matière, le jour et le bon moment viennent de ton emploi du temps.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "meet_up", title: "On se voit quand ?", summary: "Un code à scanner, et vos moments libres en commun. Rien ne passe par internet.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "tips", title: "Pourboires", summary: "Les pièces du service, et le soir qui rapporte le plus.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "leaving_job", title: "Je pars", summary: "Ta dernière paie, le préavis, le message et les papiers.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "flashcards", title: "Fiches", summary: "Une ligne fait une fiche. Chacune revient juste avant que tu l'oublies.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "shopping_list", title: "Courses", summary: "Ta liste rangée par rayon, prête quand tu entres au magasin.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "work_messages", title: "Message au taf", summary: "Retard, maladie, planning, paie : le message est écrit avec tes horaires.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "job_perks", title: "T'as droit à quoi ?", summary: "Mutuelle, visite médicale, compte formation, jours de révision, prime d'activité : ce qu'un job donne en plus.", step: 11, defaultOn: false, requires: [], isAvailable: true),
        ModuleDefinition(id: "driving_licence", title: "Mon permis", summary: "Tes heures de conduite, la prochaine leçon dans un trou du planning, le reste en heures de taf.", step: 11, defaultOn: false, requires: [], isAvailable: true)
    ]

    static let optionalModules: [ModuleDefinition] = group1 + group2 + group3 + group4 + group5 + group6 + extras
}
