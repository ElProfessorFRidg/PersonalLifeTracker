# live_activity_widgets (sections 44, 125, 133) : NON COMPILÉ, NON TESTÉ

## Fait
- Cible `LifeTrackerWidgets` (Widgets/, bundle id de l'app + `.widgets`), embarquée dans l'app. Versions héritées des réglages du projet.
  Code partagé : Shared/, plus 4 fichiers purs de l'app (Enums, Formatting, Theme, Tones) compilés aussi dans l'extension.
  Ces 4 fichiers ne doivent dépendre de rien d'autre dans l'app, sinon l'extension ne compile plus.
- `LiveActivityService` : relit la base, écrit l'instantané JSON, démarre / met à jour / termine la Live Activity. Déclencheurs : début et fin
  dans SessionService (donc app, raccourcis et géorepérage, sans toucher GeofenceService), `ModelContext.didSave`, retour au premier plan, passage en arrière-plan, lancement.
  `didSave` est signalé peu fiable sur iOS 17 (forums Apple) : une correction ou suppression y est rattrapée au plus tard en quittant l'app.
- Limite de 8 h : rappel local à 7 h 50 (sauf heures silencieuses), relance à partir de 7 h 45 à l'ouverture de l'app. Une activité balayée n'est pas relancée toute seule (bouton dans l'écran du module).
- Départ GPS non confirmé : « Départ à confirmer » reste 2 h sur l'écran verrouillé. Fin manuelle : 5 min.
- Bouton Terminer (LiveActivityIntent, exécuté dans l'app) et bouton Démarrer dans les widgets moyen et grand.
- Widgets « Maintenant » (petit, moyen, grand, rond, rectangle, ligne) et « Mes heures » (petit, rond, rectangle, ligne).
- Écran du module, registre, tests purs (WidgetSnapshotTests), contrôles du .appex dans build_ipa.sh.

## Démarrage en arrière-plan
iOS refuse `Activity.request` hors premier plan (erreur `visibility`), sauf dans un LiveActivityIntent. Donc arrivée GPS app fermée : session comptée,
widgets à jour, mais la Live Activity ne part qu'à la prochaine ouverture (la notification d'arrivée sert à ça).
Le raccourci « Démarrer le taf » est déclaré LiveActivityIntent (StartWorkLiveActivity.swift) ; des échecs via Siri sont signalés sur les forums Apple.

## AltStore et App Group (lu dans le code source AltStore branche develop et AltSign master, le 22/12/2026)
- FetchProvisioningProfilesOperation.updateAppGroups : groupes lus dans `app.entitlements`, puis renommés `groupe.TEAMID`. Fait aussi pour chaque extension.
- ALTApplication.entitlements : lus par ldid dans le BINAIRE. D'où la signature ldid de l'app et du .appex dans build_ipa.sh (installe ldid-procursus par brew).
- ResignAppOperation.prepare : écrit la liste réelle dans `ALTAppGroups` de l'Info.plist, app et extension. `WidgetAppGroup.candidates` s'en sert.
- AltStore vérifie toutes les permissions déclarées lors d'une première installation depuis une source (`reviewPermissions: .all`), les nouvelles pour une mise à jour.
- Selon la version d'iOS, l'extension peut aussi compter dans la limite de 3 apps actives (`activeAppLimitIncludesExtensions`).
- L'installation demande 2 App ID au lieu d'1 (10 au maximum par semaine en compte gratuit). Si l'utilisateur retire les extensions à l'installation, plus de widgets ni de Live Activity.
- NON lu : la FAQ AltStore et la doc Apple (domaines bloqués dans cette session), seulement des extraits de recherche.

## Signature par certificat (Ksign, Feather), le 23/12/2026
- Les droits du profil du certificat remplacent les nôtres, pour l'app et l'extension : App Group sous un autre nom, ou aucun (App ID générique). `containerURL` répond alors nil et les widgets restent vides.
- `SignedEntitlements` lit les groupes accordés dans la signature Mach-O (LC_CODE_SIGNATURE, bloc 0xfade7171), sinon dans `embedded.mobileprovision`. `WidgetAppGroup.candidates` les essaie après les nôtres.
- `WidgetChannel` écrit aussi dans le trousseau, sans groupe précisé : app et extension signées avec le même profil ont le même groupe par défaut (doc Apple, kSecAttrAccessGroup). Lecture : le plus récent gagne.
- `WidgetReceipt` : le widget note l'heure de sa lecture. C'est la seule preuve que le partage marche, affichée dans Outils, Widgets.
- Le trousseau survit à la désinstallation : l'app le réécrit à chaque lancement.

## À faire par l'orchestrateur (hors de mes fichiers)
- `scripts/make_altstore_source.py` publie `appPermissions.entitlements: []`. AltStore peut refuser une app dont un entitlement n'est pas déclaré
  (VerifyAppOperation.verifyPermissions, « Undeclared Permissions ») : y ajouter `com.apple.security.application-groups`, aussi pour une source déjà publiée
  (le script ne remplit ce champ qu'à la création). La même vérification porte sur les clés privacy (localisation, caméra, photos), déjà absentes aujourd'hui.
- docs/CI-CD.md ligne 22 parle encore de App/PersonalLifeTracker.entitlements : le fichier est Shared/LifeTracker.entitlements et ldid est obligatoire.

## Pas fait
Pause dans la Live Activity, widgets configurables et styles (133.2 à 133.4), contrôles iOS 18 (125), liens profonds (un tap ouvre l'app), frise « Ma journée », barre de quota,
choix de l'employeur, thème choisi dans l'app (les widgets suivent clair/sombre du système), aperçus et tests d'image. Le rappel de 7 h 50 part même si l'activité a été balayée.

## Ne se vérifie que sur iPhone
Resignature AltStore et accès réel au groupe, affichage des widgets et de la Dynamic Island, bouton Terminer app fermée, démarrage via raccourci, fin par géorepérage, limite de 8 h, fichier lisible verrouillé.

## Lignes risquées à la compilation
1. StartWorkLiveActivity.swift : conformité LiveActivityIntent par extension (et sa prise en compte par l'extracteur App Intents).
2. LiveActivityService.swift : `ModelContext.didSave`, `#Predicate` avec `endDate == nil`, `@Observable` + `private(set) static var shared`, cas de `ActivityAuthorizationError`.
3. WidgetParts.swift / CurrentSessionWidget.swift : `ProgressView(timerInterval:...)`, `Button(intent:)` générique, `containerBackground(for: .widget)`.
4. SessionLiveIntents.swift : `@Parameter` avec deux init, `isDiscoverable`.
5. build_ipa.sh : ldid sur un binaire non signé, noms des formules brew (non vérifiés sur un runner).
