# core_geofence : détection par géorepérage (étape 2)

Statut : code écrit, NON COMPILÉ localement (pas de Swift ici), NON TESTÉ sur appareil. Seule la CI compile.

## Architecture
- `App/Core/Detection/DetectionEngine.swift` : machine à états pure (Foundation seulement). Entrées : entrée de zone, sortie de zone, tick. Sorties : démarrer à l'heure exacte d'entrée, arrêter à l'heure exacte de sortie, ignorer une visite courte, demander confirmation, noter une visite de courses, ignorer (session déjà en cours, sortie sans entrée), annuler un départ. Aucun arrondi, aucune horloge lue.
- `RegionSelection.swift` : choix des 20 lieux (les plus proches de la dernière position, sinon ordre de création), coordonnées invalides écartées.
- `GeofenceService.swift` : `@MainActor @Observable`, `CLLocationManager`, une `CLCircularRegion` par lieu (identifiant = UUID du lieu), `requestState` à l'enregistrement, significant-location-change si autorisation Toujours, `startUpdatingLocation` seulement pendant un délai en attente (présence minimale ou grâce) pour garder l'app vivante en arrière-plan. Callbacks `nonisolated` qui rendent la main à l'acteur principal. Avant chaque événement le moteur est resynchronisé avec la base (session en cours et son lieu), ce qui rend la relance de l'app sans état possible. Sessions créées via `SessionService`, puis `source = .gps` et `isConfirmed = false`. Chaque étape écrit une ligne `DetectionEvent`.
- `App/Core/Notifications/` : `DetectionNotificationRules` (pur : textes, zone de doute, heures silencieuses, maximum par jour) et `DetectionNotifier` (UNUserNotificationCenter, catégories, delegate, session à corriger dans `PendingCorrectionStore`, clé UserDefaults `plt.pendingCorrectionSessionUID`).
- `PersonalLifeTrackerApp.init` crée notifier et service, appelle `start()`, les garde en vie dans une liste statique et expose le service via `.environment(geofence)`.
- `project.yml` : ajout de `INFOPLIST_KEY_UIBackgroundModes: location`. Si Xcode n'accepte pas cette clé générée (non vérifié), le code reste sûr : `allowsBackgroundLocationUpdates` n'est activé que si le mode est lu dans le Info.plist du bundle.

## Seuils
| Seuil | Valeur | Origine |
|---|---|---|
| Présence minimale avant de compter une arrivée | 5 min | MON CHOIX (la spec dit "durée de présence" sans chiffre, section 8) |
| Délai de grâce avant de confirmer un départ | 3 min | MON CHOIX (section 8 : une perte de GPS n'est pas un départ) |
| Précision de confiance | 100 m (au-delà : arrivée marquée incertaine) | MON CHOIX |
| Max régions | 20 | iOS, section 8 |
| Zone de doute | :15 à :45 | spec section 13, via `FullHourRounding` |
| Notifications par jour | 6 | MON CHOIX (section 45 : "fréquence maximale par jour", sans chiffre) |
| Heures silencieuses | 22:00 à 04:59 | MON CHOIX (section 45 : "heures silencieuses", sans chiffre) |
| Courses | notées, pas de session comptée, même avec "J'y travaille aussi" | consigne de la tâche |

## Pas fait
- Aucun écran : les vues doivent appeler `refreshMonitoredPlaces()` après ajout, modification ou suppression d'un lieu (seul filet : retour au premier plan et changement d'autorisation). Elles doivent lire `PendingCorrectionStore().sessionUID` pour ouvrir la correction.
- Pas de CLVisit, pas de CoreMotion, pas de reconstitution des événements manqués ni de sessions "reconstituées" (section 8).
- Lieu de courses avec "J'y travaille aussi" : pas de score travail/courses (section 11), la visite est seulement notée.
- Notifications groupées (carte Maintenant) et coordinateur smart_notifications non faits : une notification par borne.
- Sortie d'un lieu pendant qu'on est dans un autre lieu qui chevauche : pas de reprise d'une entrée ignorée pendant une session.
- Permission notifications : non demandée ici (PermissionRequester s'en charge). Sans elle, rien n'est affiché.

## Planning et événements ratés (nuit du 23/12/2026)
- `DetectionPlanning` (pur) relie une session à un créneau : même activité, même lieu quand il est connu, arrivée au plus 90 min avant le début. Avec deux tafs, le créneau de l'autre employeur est écarté (`SchedulePlaceReviewRules`).
- Arrivée et départ à 15 min près du créneau : confirmés sans question, notification « comme prévu » avec « Corriger ». MON CHOIX, réglable dans Réglages. Les heures exactes ne changent jamais ; le créneau tranche seulement une heure en zone de doute.
- Sortie ratée : présence de 5 min dans un autre lieu qui ne touche pas le premier, ou position récente loin de la zone (300 m de marge), ou état « dehors » avec une position précise. Fin proposée : fin du créneau si elle est passée, sinon l'heure où on t'a vu ailleurs. Session jamais confirmée seule. Une session démarrée à la main n'est jamais fermée ainsi.
- Arrivée ratée (iOS dit « dedans » sans entrée vue) : le début du créneau en cours est proposé, jamais confirmé seul. Sans créneau, l'heure vue est gardée.
- Session arrêtée ou supprimée à la main sans sortie : l'état « dedans » ne la relance pas pendant 12 h, sauf si un autre créneau commence.
- Cours : `ClassDayRules` compare l'arrivée au cours le plus proche et le départ à la fin de cours la plus proche, avec les cours du planning et de l'emploi du temps (vacances et fériés retirés).
- 20 min après un début prévu sans session : « Prévu à 10:00, je ne te vois pas. Tu y es ? » (`MissedShiftRules`, module Heures manquantes).
- Une mesure par arrivée, prise après 5 min sur place, alimente l'auto-calibration.

## Heures livrées en retard (26/12/2026)
- `PlaceDiscovery.seenArrival` et `seenDeparture` : l'arrivée ou le départ livré par CLVisit, sinon les positions lues par l'app. Servent à proposer un début ou une fin quand la zone a raté l'événement, avant le planning (`DetectionPlanning.missedStart`, `missedEnd`).
- `GuessedHour` (`plt.detection.openGuess`) garde la dernière heure proposée. Quand iOS livre une visite, `GeofenceService.refineGuess` la corrige si tu ne l'as ni confirmée ni changée, et repose la question.
- Sortie sans entrée : `recoverVisit` propose la session depuis l'arrivée livrée, sinon depuis le début du créneau. Rien si une session couvre déjà ce temps ou si elle a été effacée à la main.
- `DetectionDaysTests` rejoue 4500 journées au hasard avec 0, 15 et 40 % d'événements perdus. Le comportement réel d'iOS reste NON TESTÉ.

## Seulement vérifiable sur un vrai iPhone
Le simulateur et les GPX ne prouvent jamais : relance de l'app par un événement de région, délai réel des événements iOS (souvent plusieurs minutes de retard, d'où l'horodatage exact qui peut être tardif), fonctionnement écran verrouillé, effet de l'arrêt forcé, batterie, `startUpdatingLocation` en arrière-plan, affichage des actions de notification, mode Toujours. Les tests unitaires ne couvrent que le moteur, le choix des régions, les textes et les limites.

## Les 5 lignes les plus susceptibles de ne pas compiler
1. `App/PersonalLifeTrackerApp.swift` : `MainActor.assumeIsolated { ... created = service ... }` (capture et mutation d'une variable locale, isolation de `init` de `App`).
2. `GeofenceService.swift` : `@MainActor @Observable final class GeofenceService: NSObject, CLLocationManagerDelegate` avec `private(set) var` et `@ObservationIgnored` (macro Observation avec NSObject).
3. `GeofenceService.swift` : `guard let running = (try? service.runningSession()) ?? nil` (aplatissement de `try?`).
4. `DetectionNotifier.swift` : le `Task { @MainActor in ... completionHandler() }` dans la méthode delegate `nonisolated` (capture d'une closure non Sendable).
5. `GeofenceService.swift` : `Task { [weak self] in ... self?.tick() }` dans `scheduleTick` (héritage de l'acteur principal) et `locationManager(_:monitoringDidFailFor:withError:)` (signature avec `CLRegion?`).

## Jour sans taf (28/12)

Un lieu de taf est traité comme un lieu à double usage (`isMixedUse`) quand le contrat est fini depuis deux jours sans rien de confirmé ni de prévu après (`FormerJob`), ou un jour de congé : visite notée, classée à la sortie. Moins de 20 min : rien. Entre les deux : question. Plus de 2 h : taf à confirmer. Jamais pendant une session en cours ici. NON TESTÉ sur un vrai iPhone.
