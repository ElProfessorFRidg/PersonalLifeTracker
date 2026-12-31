# modules_quotidien : groupe « Au quotidien »

STATUT : NON COMPILÉ, NON TESTÉ (pas de Swift ici). Tests écrits, jamais exécutés.

## Fait
- now_card : `DaySummary.decideNow` gagne `.confirmDetected`, `postponed:`, `waiting`, `calmMessage`, `looksFinished`. Carte : « Oui, c'est bon » (annulable), « Corriger l'heure », « Pas maintenant » (1 h, 4 h, 24 h, mémorisé), « Voir les autres (n) », « Pourquoi cette carte ? », premier jour avec « Ajouter un lieu » et « Plus tard ». Module coupé : simple bandeau « à confirmer ».
- « Corriger » dans une notification : l'Accueil lit `PendingCorrectionStore` (apparition, premier plan, notification interne) et ouvre la session, ou le choix de l'heure en cas de doute.
- smart_notifications : heures silencieuses, maximum par jour et types coupés, lus par `DetectionNotifier`. `NotificationCoordinator.sweep` retire ensuite les rappels de modules refusés. Proposition de couper après 5 rappels de suite sans réaction en 24 h, une fois par mois et par type.
- vacation_mode : `VacationPauseStore`, respecté par GeofenceService, DetectionNotifier et le coordinateur. Notification de reprise à 9:00.
- morning_brief, day_assistant, rough_day, focus, end_of_day_countdown, departure_checklist, badge_reminder, going_home, delay_log, vacation_prep, travel_calibration : un écran chacun. Rappels reprogrammés par `QuotidienSync`, posé derrière l'Accueil. App fermée, `QuoBackgroundReminders` programme badge et compte à rebours à l'arrivée détectée, et annule le compte à rebours au départ.

## Moteur de détection : trois corrections
1. Délais en cours (présence minimale, grâce) gardés dans UserDefaults (`plt.geofence.openDelays`) et repris au lancement. Si le délai s'est terminé app fermée, l'arrivée ne compte qu'avec une preuve (iOS dit « dedans », ou vraie sortie), et reste marquée incertaine. iOS dit « dehors » : elle est oubliée après 20 s, le temps que l'éventuelle sortie passe avant.
2. Retour dans la zone après la fin du délai de grâce mais sans tick (app endormie) : l'ancien code annulait le départ, même 90 min plus tard. Maintenant : départ à l'heure de sortie, puis nouvelle arrivée.
3. Un vieux départ repris n'arrête pas une session démarrée après lui.

## Choix hors spec
- Vacances : les zones restent enregistrées chez iOS et leurs événements sont ignorés (la spec demande de les arrêter). Sinon la reprise automatique serait impossible sans ouvrir l'app. Les changements significatifs sont bien arrêtés. Une session en cours peut encore se terminer.
- Une session non confirmée de plus de 14 jours n'est plus proposée sur l'Accueil.
- Session en cours déjà confirmée : « Tout roule, je compte. » « T'as fini ? » n'apparaît qu'après la fin prévue, ou après 10 h sans fin prévue.
- Arrivées et départs ne sont jamais proposés à la coupe (essentiels), mais se coupent à la main.
- Trajets : 1 à 90 min entre deux sessions, planning exclu, 8 trajets avant de conseiller une marge.
- going_home et travel_calibration demandent une estimation à Plans : les coordonnées des deux lieux partent chez Apple, comme pour « Pars maintenant ».

## Pas fait
- now_card : pas de vrai ActionEngine multi-modules. Les messages des autres modules restent dans « À savoir ».
- smart_notifications : pas de décalage d'horaire appris ni de regroupement. « Envoyé » est déduit des rappels en attente au passage précédent : approximatif.
- vacation_mode : la découverte de lieux (`PlaceDiscovery`) et les statistiques ne savent pas qu'on est en vacances.
- focus : pas de filtre de Concentration ni de lecture de l'état iOS.
- badge_reminder : réglage global, pas par employeur. delay_log : ni position, ni photo, ni lien avec le journal de contrat.
- morning_brief : pas d'heure de départ conseillée, pas de version réduite en mode examens. going_home : pas de contact favori ni de widget.
- travel_calibration : pas de tri par créneau horaire ou jour. Les trajets depuis le domicile ne sont pas mesurables avec les sessions.

## À faire par d'autres (fichiers non possédés)
- `ModuleReminderScheduler.usable` garde 22:00 à 05:00 en dur : réduire la plage ne libère pas les rappels de modules (écrit dans l'écran). Il suffit d'y passer `preferences: NotificationPreferencesStore().effective()`.
- RootView : si l'app s'ouvre sur un autre onglet, la session à corriger attend le retour sur l'Accueil. Il faudrait y sélectionner l'onglet Accueil.
- DiagnosticView : pendant les vacances, la surveillance s'affiche « En cours ».
- notes/core_geofence.md dit encore que l'état du moteur n'est pas persisté.

## Lignes risquées à la compilation
1. `AccueilView.routed(_:)` et `body` : longue chaîne de modificateurs, `navigationDestination(item:)` avec un `@Model`.
2. `QuoSessionLink.init` : `Query(filter: #Predicate<WorkSession> { $0.uid == sessionID })`.
3. `QuoBackgroundReminders.countdownReminders` : `#Predicate` qui capture `start`.
4. `DetectionEngine.handleEntered` : récursion et `pendingArrivals[uid]?.needsPresence = false`.
5. `QuotidienSyncTask.Key` : `.task(id:)` sur une clé qui contient `AppFacts`.

## Seulement vérifiable sur un vrai iPhone
Reprise après mort de l'app, rappels programmés en arrière-plan, notification de reprise, tap sur « Corriger » app fermée.
