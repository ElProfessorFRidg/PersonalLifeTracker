import XCTest
@testable import PersonalLifeTracker

final class OnboardingFlowTests: XCTestCase {

    private func def(_ id: String, defaultOn: Bool, requires: [String] = [], mandatory: Bool = false) -> ModuleDefinition {
        return ModuleDefinition(id: id, title: id, summary: id, step: 1, defaultOn: defaultOn,
                                requires: requires, isAvailable: true, isMandatory: mandatory)
    }

    private let withPlanning: Set<String> = ["core", "planning_ocr"]
    private let withoutPlanning: Set<String> = ["core"]

    /// Pile obtenue en touchant « Continuer » jusqu'à `step`.
    private func walk(to step: OnboardingStep, enabled: Set<String>) -> [OnboardingRoute] {
        var path: [OnboardingRoute] = []
        while (path.last ?? .start).step != step {
            let next: [OnboardingRoute] = OnboardingFlow.advancing(path, from: path.last ?? .start, enabledModules: enabled)
            if next == path { break }
            path = next
        }
        return path
    }

    // MARK: Étapes

    func testAllEightStepsWhenPlanningModuleIsOn() {
        let steps = OnboardingFlow.steps(enabledModules: withPlanning)
        XCTAssertEqual(steps, [.welcome, .modules, .location, .home, .places, .planningName, .notifications, .ready])
    }

    func testPlanningNameIsSkippedWhenPlanningModuleIsOff() {
        let steps = OnboardingFlow.steps(enabledModules: withoutPlanning)
        XCTAssertEqual(steps, [.welcome, .modules, .location, .home, .places, .notifications, .ready])
    }

    func testNextSkipsPlanningNameWhenOff() {
        XCTAssertEqual(OnboardingFlow.next(after: .places, enabledModules: withoutPlanning), .notifications)
        XCTAssertEqual(OnboardingFlow.next(after: .places, enabledModules: withPlanning), .planningName)
    }

    func testNoNextOnLastStep() {
        XCTAssertNil(OnboardingFlow.next(after: .ready, enabledModules: withoutPlanning))
        XCTAssertEqual(OnboardingFlow.next(after: .welcome, enabledModules: withoutPlanning), .modules)
    }

    func testNextFromHiddenPlanningNameGoesToNotifications() {
        XCTAssertEqual(OnboardingFlow.next(after: .planningName, enabledModules: withoutPlanning), .notifications)
    }

    // MARK: Retour

    func testBackGoesThroughEveryStepInReverse() {
        var path: [OnboardingRoute] = walk(to: .ready, enabled: withPlanning)
        var seen: [OnboardingStep] = []
        while let top = path.last {
            seen.append(top.step)
            path.removeLast()
        }
        XCTAssertEqual(seen, [.ready, .notifications, .planningName, .places, .home, .location, .modules])
    }

    func testBackSkipsPlanningNameWhenOff() {
        let path: [OnboardingRoute] = walk(to: .notifications, enabled: withoutPlanning)
        XCTAssertEqual(path.dropLast().last?.step, .places)
    }

    func testSecondTapOnContinueDoesNothing() {
        let first: OnboardingRoute = OnboardingRoute(step: .modules)
        let once: [OnboardingRoute] = OnboardingFlow.advancing([first], from: first, enabledModules: withPlanning)
        let twice: [OnboardingRoute] = OnboardingFlow.advancing(once, from: first, enabledModules: withPlanning)
        XCTAssertEqual(once.map { $0.step }, [.modules, .location])
        XCTAssertEqual(twice, once)
    }

    func testLateAnswerAfterBackDoesNotMoveForward() {
        // L'autorisation arrive alors que tu es déjà revenu aux fonctions.
        let path: [OnboardingRoute] = [OnboardingRoute(step: .modules)]
        XCTAssertEqual(OnboardingFlow.advancing(path, from: OnboardingRoute(step: .location), enabledModules: withPlanning), path)
    }

    func testDetourFromRecapComesBackToRecap() {
        let recap: [OnboardingRoute] = walk(to: .ready, enabled: withPlanning)
        let detour: [OnboardingRoute] = OnboardingFlow.detour(recap, to: .location)
        XCTAssertEqual(detour.last, OnboardingRoute(step: .location, isDetour: true))
        XCTAssertEqual(OnboardingFlow.detour(detour, to: .modules), detour)
        XCTAssertEqual(OnboardingFlow.advancing(detour, from: detour.last ?? .start, enabledModules: withPlanning), recap)
    }

    func testPlacePageOpensOnceAndReturnsToTheList() {
        let list: [OnboardingRoute] = walk(to: .places, enabled: withPlanning)
        let page: [OnboardingRoute] = OnboardingFlow.opening(.home, in: list)
        XCTAssertEqual(page.last?.place, .home)
        XCTAssertEqual(OnboardingFlow.opening(.work, in: page), page)
        XCTAssertEqual(OnboardingFlow.advancing(page, from: page.last ?? .start, enabledModules: withPlanning), list)
    }

    func testPlacePageFromRecapReturnsToTheListThenRecap() {
        let recap: [OnboardingRoute] = walk(to: .ready, enabled: withPlanning)
        let list: [OnboardingRoute] = OnboardingFlow.detour(recap, to: .places)
        let page: [OnboardingRoute] = OnboardingFlow.opening(.school, in: list)
        let back: [OnboardingRoute] = OnboardingFlow.advancing(page, from: page.last ?? .start, enabledModules: withPlanning)
        XCTAssertEqual(back, list)
        XCTAssertEqual(OnboardingFlow.advancing(back, from: back.last ?? .start, enabledModules: withPlanning), recap)
    }

    func testModuleTurnedOffFromRecapRemovesItsStepFromBack() {
        let recap: [OnboardingRoute] = walk(to: .ready, enabled: withPlanning)
        let detour: [OnboardingRoute] = OnboardingFlow.detour(recap, to: .modules)
        XCTAssertEqual(OnboardingFlow.settled(detour, enabledModules: withoutPlanning), detour)
        let back: [OnboardingRoute] = OnboardingFlow.settled(recap, enabledModules: withoutPlanning)
        XCTAssertEqual(back.map { $0.step }, [.modules, .location, .home, .places, .notifications, .ready])
        XCTAssertEqual(OnboardingFlow.advancing(detour, from: detour.last ?? .start, enabledModules: withoutPlanning), back)
    }

    // MARK: Reprise

    func testResumesAtTheSameScreen() {
        let list: [OnboardingRoute] = OnboardingFlow.detour(walk(to: .ready, enabled: withPlanning), to: .places)
        let path: [OnboardingRoute] = OnboardingFlow.opening(.work, in: list)
        XCTAssertEqual(OnboardingFlow.restored(from: OnboardingFlow.encoded(path)), path)
    }

    func testUnreadableOrMissingProgressStartsOver() {
        XCTAssertEqual(OnboardingFlow.restored(from: nil), [])
        XCTAssertEqual(OnboardingFlow.restored(from: Data("pas du JSON".utf8)), [])
        XCTAssertEqual(OnboardingFlow.restored(from: Data("[{\"step\":\"photos\",\"isDetour\":false}]".utf8)), [])
    }

    func testProgressKeysAreNeverBackedUp() {
        XCTAssertTrue(OnboardingFlow.pathKey.hasPrefix("plt.setup."))
        XCTAssertTrue(OnboardingFlow.alwaysAskedKey.hasPrefix("plt.setup."))
    }

    // MARK: Autorisations

    func testLocationAsksOneThingAtATime() {
        XCTAssertEqual(OnboardingFlow.locationStage(.notDetermined, hasAskedAlways: false, isPrecise: true), .ask)
        XCTAssertEqual(OnboardingFlow.locationStage(.whenInUse, hasAskedAlways: false, isPrecise: true), .askAlways)
        XCTAssertEqual(OnboardingFlow.locationStage(.always, hasAskedAlways: true, isPrecise: true), .ready)
    }

    func testLocationGoesToSettingsWhenIOSWillNotAskAgain() {
        XCTAssertEqual(OnboardingFlow.locationStage(.whenInUse, hasAskedAlways: true, isPrecise: true), .limited)
        XCTAssertEqual(OnboardingFlow.locationStage(.denied, hasAskedAlways: false, isPrecise: true), .refused)
        XCTAssertEqual(OnboardingFlow.locationStage(.restricted, hasAskedAlways: false, isPrecise: true), .refused)
    }

    func testApproximatePositionIsNotReady() {
        XCTAssertEqual(OnboardingFlow.locationStage(.always, hasAskedAlways: true, isPrecise: false), .approximate)
        XCTAssertTrue(OnboardingFlow.isDetectionLimited(location: .always, isPrecise: false))
    }

    func testAllowOnceExpiredAsksAgain() {
        // « Autoriser une fois » expire : iOS repart de zéro, même si « Toujours » avait été demandé.
        XCTAssertEqual(OnboardingFlow.locationStage(.notDetermined, hasAskedAlways: true, isPrecise: true), .ask)
    }

    func testDoubleTapFromPreviousScreenOpensNoSystemPrompt() {
        let shown: Date = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(OnboardingFlow.canAsk(shownAt: shown, now: shown.addingTimeInterval(0.3)))
        XCTAssertTrue(OnboardingFlow.canAsk(shownAt: shown, now: shown.addingTimeInterval(0.8)))
    }

    func testPromptEndsAsSoonAsTheAnswerIsKnown() {
        var watcher: PromptWatcher = PromptWatcher()
        XCTAssertFalse(watcher.isOver(hasAnswer: false, isAppActive: false))
        XCTAssertTrue(watcher.isOver(hasAnswer: true, isAppActive: false))
    }

    func testPromptClosedWithoutChangeEndsAfterClosing() {
        // « Garder lorsque l'app est active » ne change pas l'état : seule la fermeture se voit.
        var watcher: PromptWatcher = PromptWatcher()
        for _ in 0..<50 { XCTAssertFalse(watcher.isOver(hasAnswer: false, isAppActive: false)) }
        XCTAssertFalse(watcher.isOver(hasAnswer: false, isAppActive: true))
        XCTAssertTrue(watcher.isOver(hasAnswer: false, isAppActive: true))
    }

    func testPromptNeverShownGivesUp() {
        var watcher: PromptWatcher = PromptWatcher()
        var steps: Int = 1
        while !watcher.isOver(hasAnswer: false, isAppActive: true) && steps < 100 { steps += 1 }
        XCTAssertEqual(steps, PromptWatcher.patience)
    }

    // MARK: Lieux

    func testThreePlacesAreOffered() {
        XCTAssertEqual(OnboardingPlaceSlot.allCases.map { $0.type }, [.domicile, .taf, .cours])
    }

    func testShopWhereYouWorkCountsAsWork() {
        XCTAssertTrue(OnboardingPlaceSlot.work.matches(type: .courses, alsoWorksHere: true))
        XCTAssertFalse(OnboardingPlaceSlot.work.matches(type: .courses, alsoWorksHere: false))
        XCTAssertFalse(OnboardingPlaceSlot.home.matches(type: .taf, alsoWorksHere: false))
    }

    func testPlaceTakesTheNameOfTheShopNotOfTheStreet() {
        XCTAssertEqual(OnboardingFlow.placeName(.work, found: "Épicerie Lune", address: "4 rue des Essais, Villefictive", existingNames: []),
                       "Épicerie Lune")
        XCTAssertEqual(OnboardingFlow.placeName(.work, found: "4 rue des Essais", address: "4 Rue des Essais, Villefictive", existingNames: []),
                       "Mon taf")
        XCTAssertEqual(OnboardingFlow.placeName(.home, found: "Résidence Lune", address: "4 rue des Essais", existingNames: []), "Domicile")
    }

    func testPlaceNameKeepsYoursAndStaysUnique() {
        XCTAssertEqual(OnboardingFlow.placeName(.school, found: nil, address: nil, current: "Lycée Test", existingNames: ["Domicile"]), "Lycée Test")
        XCTAssertEqual(OnboardingFlow.placeName(.work, found: nil, address: nil, existingNames: ["mon taf", "Mon taf 2"]), "Mon taf 3")
    }

    func testCurrentPositionCannotBeTwoPlaces() {
        let home: PlaceRules.Zone = PlaceRules.Zone(name: "Domicile", latitude: 10, longitude: 10, radius: 100)
        XCTAssertEqual(OnboardingFlow.placeAlreadyThere(latitude: 10.0001, longitude: 10, among: [home]), "Domicile")
        XCTAssertNil(OnboardingFlow.placeAlreadyThere(latitude: 10.01, longitude: 10, among: [home]))
    }

    /// Le domicile est demandé juste après la localisation, avant la liste. Une pile enregistrée par l'ancienne version reste lisible.
    func testHomeComesRightAfterLocationAndCanBeSkipped() {
        let home: [OnboardingRoute] = walk(to: .home, enabled: withPlanning)
        XCTAssertEqual(home.map { $0.step }, [.modules, .location, .home])
        XCTAssertEqual(OnboardingFlow.advancing(home, from: home.last ?? .start, enabledModules: withPlanning).last?.step, .places)
        let old: Data = Data("[{\"step\":\"modules\",\"isDetour\":false},{\"step\":\"places\",\"isDetour\":false,\"place\":\"home\"}]".utf8)
        XCTAssertEqual(OnboardingFlow.restored(from: old), [OnboardingRoute(step: .modules), OnboardingRoute(step: .places, place: .home)])
    }

    func testMissingPlacesFollowYourFunctionsAndWhatYouHid() {
        XCTAssertEqual(OnboardingFlow.missingPlaces(known: [], enabledModules: ["school_calendar"]), [.home, .work, .school])
        XCTAssertEqual(OnboardingFlow.missingPlaces(known: [], enabledModules: ["employment"]), [.home, .work])
        XCTAssertEqual(OnboardingFlow.missingPlaces(known: [.work], enabledModules: ["school_timetable"], hidden: [.school]), [.home])
        XCTAssertEqual(OnboardingFlow.missingPlaces(known: Set(OnboardingPlaceSlot.allCases), enabledModules: ["school_calendar"]), [])
    }

    func testListProposesWorkOnceHomeWasAsked() {
        XCTAssertEqual(OnboardingFlow.proposedPlace(known: [], homeWasAsked: true), .work)
        XCTAssertEqual(OnboardingFlow.proposedPlace(known: [.home], homeWasAsked: true), .work)
        XCTAssertNil(OnboardingFlow.proposedPlace(known: [.school], homeWasAsked: true))
        XCTAssertNil(OnboardingFlow.proposedPlace(known: [.home, .work], homeWasAsked: false))
        XCTAssertEqual(OnboardingFlow.proposedPlace(known: [.work], homeWasAsked: false), .home)
    }

    // MARK: Progression

    func testPositionWithEightSteps() {
        let p = OnboardingFlow.position(of: .location, enabledModules: withPlanning)
        XCTAssertEqual(p?.number, 3)
        XCTAssertEqual(p?.total, 8)
    }

    func testPositionWithSevenSteps() {
        let p = OnboardingFlow.position(of: .ready, enabledModules: withoutPlanning)
        XCTAssertEqual(p?.number, 7)
        XCTAssertEqual(p?.total, 7)
        XCTAssertNil(OnboardingFlow.position(of: .planningName, enabledModules: withoutPlanning))
    }

    func testProgressFractions() {
        XCTAssertEqual(OnboardingFlow.progress(of: .welcome, enabledModules: withPlanning), 1.0 / 8.0, accuracy: 0.0001)
        XCTAssertEqual(OnboardingFlow.progress(of: .ready, enabledModules: withPlanning), 1.0, accuracy: 0.0001)
        XCTAssertEqual(OnboardingFlow.progress(of: .modules, enabledModules: withoutPlanning), 2.0 / 7.0, accuracy: 0.0001)
        XCTAssertEqual(OnboardingFlow.progress(of: .planningName, enabledModules: withoutPlanning), 0, accuracy: 0.0001)
    }

    // MARK: Préréglages

    func testCompletIncludesEverythingInRegistry() {
        let registry = [def("core", defaultOn: true, mandatory: true),
                        def("a", defaultOn: false),
                        def("b", defaultOn: true, requires: ["a"])]
        XCTAssertEqual(OnboardingFlow.presetIDs(.complet, registry: registry), ToolMerges.settled(["core", "a", "b"]))
    }

    func testChoixIsRegistryDefaults() {
        let registry = [def("core", defaultOn: true, mandatory: true),
                        def("a", defaultOn: false),
                        def("b", defaultOn: true)]
        XCTAssertEqual(OnboardingFlow.presetIDs(.choix, registry: registry), ToolMerges.settled(["core", "b"]))
    }

    func testEssentielDropsOfferedModulesAndTheirDependents() {
        // "employment" fait partie des modules proposés à l'étape 2, "reporting" n'en fait pas partie mais l'exige.
        let registry = [def("core", defaultOn: true, mandatory: true),
                        def("employment", defaultOn: true),
                        def("reporting", defaultOn: true, requires: ["employment"]),
                        def("undo_safety", defaultOn: true),
                        def("exam_mode", defaultOn: false)]
        XCTAssertEqual(OnboardingFlow.presetIDs(.essentiel, registry: registry), ToolMerges.settled(["core", "undo_safety"]))
    }

    func testEssentielOnRealRegistryKeepsCoreAndDropsFinanceAndPhotos() {
        let ids = OnboardingFlow.presetIDs(.essentiel)
        XCTAssertTrue(ids.contains("core"))
        XCTAssertTrue(ids.contains("undo_safety"))
        XCTAssertFalse(ids.contains("employment"))
        XCTAssertFalse(ids.contains("pay"))
        XCTAssertFalse(ids.contains("planning_ocr"))
        // schedule_archive exige planning_ocr dans le registre : doit partir avec lui.
        XCTAssertFalse(ids.contains("schedule_archive"))
    }

    func testCompletOnRealRegistryHasEveryModule() {
        let ids = OnboardingFlow.presetIDs(.complet)
        XCTAssertEqual(ids.count, ModuleRegistry.all.count)
        XCTAssertTrue(ids.contains("travel_departure"))
        XCTAssertTrue(ids.contains("exam_mode"))
    }

    func testDetectPreset() {
        XCTAssertEqual(OnboardingFlow.detectPreset(enabled: OnboardingFlow.presetIDs(.essentiel)), .essentiel)
        XCTAssertEqual(OnboardingFlow.detectPreset(enabled: OnboardingFlow.presetIDs(.complet)), .complet)
        var custom = OnboardingFlow.presetIDs(.essentiel)
        custom.insert("notes")
        XCTAssertEqual(OnboardingFlow.detectPreset(enabled: custom), .choix)
    }

    func testFunctionCountLeavesTheCoreOut() {
        XCTAssertEqual(OnboardingFlow.functionCount(enabled: ["core", "undo_safety", "notes", "employment"]), 2)
        XCTAssertGreaterThan(OnboardingFlow.functionCount(enabled: OnboardingFlow.presetIDs(.essentiel)), 0)
    }

    func testRecommendedAddsUsefulFunctionsToTheDefaults() {
        let ids = OnboardingFlow.presetIDs(.recommande)
        XCTAssertTrue(ids.isSuperset(of: ModuleRegistry.defaultEnabledIDs))
        XCTAssertTrue(ids.isSuperset(of: Set(ModuleRegistry.recommendedIDs)))
        XCTAssertFalse(ids.contains("exam_mode"))
        XCTAssertEqual(OnboardingFlow.detectPreset(enabled: ids), .recommande)
        // Aucune fonction allumée sans ce qu'elle exige.
        for id in ids { XCTAssertTrue(ModuleRules.missingRequirements(for: id, enabled: ids).isEmpty, id) }
    }

    func testOfferedModulesAreUnique() {
        XCTAssertEqual(OnboardingFlow.offeredModuleIDs.count, 13)
        XCTAssertEqual(Set(OnboardingFlow.offeredModuleIDs).count, 13)
    }

    // MARK: Récap

    func testNoWarningWhenAlwaysAndNotificationsAuthorized() {
        XCTAssertEqual(OnboardingFlow.warnings(location: .always, notifications: .authorized), [])
    }

    func testWarningWhenLocationOnlyWhenInUse() {
        XCTAssertEqual(OnboardingFlow.warnings(location: .whenInUse, notifications: .authorized), [.locationNotAlways])
    }

    func testWarningWhenLocationDeniedOrRestricted() {
        XCTAssertEqual(OnboardingFlow.warnings(location: .denied, notifications: .authorized), [.locationDenied])
        XCTAssertEqual(OnboardingFlow.warnings(location: .restricted, notifications: .authorized), [.locationDenied])
    }

    func testWarningsCombine() {
        XCTAssertEqual(OnboardingFlow.warnings(location: .whenInUse, notifications: .denied),
                       [.locationNotAlways, .notificationsDenied])
        XCTAssertEqual(OnboardingFlow.warnings(location: .always, notifications: .denied), [.notificationsDenied])
    }

    func testSkippedPermissionsStillWarnAboutLocationOnly() {
        XCTAssertEqual(OnboardingFlow.warnings(location: .notDetermined, notifications: .notDetermined), [.locationNotAlways])
    }

    func testDetectionLimited() {
        XCTAssertFalse(OnboardingFlow.isDetectionLimited(location: .always))
        XCTAssertTrue(OnboardingFlow.isDetectionLimited(location: .whenInUse))
        XCTAssertTrue(OnboardingFlow.isDetectionLimited(location: .denied))
    }
}
