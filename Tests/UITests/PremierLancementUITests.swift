import XCTest

/// La vraie app, comme au premier jour : toute la configuration, « Aller à l'accueil », puis fermer et rouvrir.
/// Le robot (ParcoursUITests) ouvre les écrans un par un : il ne passe jamais par les onglets.
final class PremierLancementUITests: XCTestCase {

    private let springboard: XCUIApplication = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private static let folder: URL = URL(fileURLWithPath: "/tmp/premier-lancement", isDirectory: true)
    private static let tabs: [String] = ["Planning", "Lieux", "Statistiques", "Outils", "Accueil"]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: PremierLancementUITests.folder, withIntermediateDirectories: true)
    }

    // MARK: - Outils

    private func start(_ arguments: [String]) -> XCUIApplication {
        let app: XCUIApplication = XCUIApplication()
        app.launchArguments = ["-plt.uitest"] + arguments + ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
        return app
    }

    private func picture(_ title: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: PremierLancementUITests.folder.appendingPathComponent("\(name.filter { $0.isLetter })-\(title).png"))
    }

    /// Accepte la fenêtre d'iOS affichée. Vrai s'il y en avait une.
    private func acceptSystemAlert(wait: TimeInterval = 0) -> Bool {
        let alert: XCUIElement = springboard.alerts.firstMatch
        guard wait > 0 ? alert.waitForExistence(timeout: wait) : alert.exists else { return false }
        let wanted: [String] = ["Lorsque l’app est active", "Autoriser lorsque l’app est active", "Allow While Using App",
                                "Toujours autoriser", "Passer à Toujours autoriser", "Change to Always Allow", "Autoriser", "Allow", "OK"]
        for title in wanted where alert.buttons[title].exists {
            alert.buttons[title].tap()
            return true
        }
        XCTFail("fenêtre d'iOS inconnue : \(alert.label), \(alert.buttons.allElementsBoundByIndex.map { $0.label })")
        return true
    }

    /// Les onglets répondent : chacun s'ouvre, et l'Accueil revient.
    private func checkTabs(_ app: XCUIApplication, _ moment: String) {
        let bar: XCUIElement = app.tabBars.firstMatch
        let isThere: Bool = bar.waitForExistence(timeout: 20)
        picture("\(moment)-accueil")
        XCTAssertTrue(isThere, "\(moment) : l'accueil ne s'affiche pas")
        for tab in PremierLancementUITests.tabs {
            let button: XCUIElement = bar.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "\(moment) : onglet \(tab) absent")
            button.tap()
            let selected: XCTNSPredicateExpectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: button)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 15), .completed, "\(moment) : onglet \(tab) ne s'ouvre pas")
            picture("\(moment)-\(tab)")
        }
    }

    private func reopen(_ app: XCUIApplication, _ moment: String) {
        app.terminate()
        app.launchArguments.removeAll { $0 == "-plt.uitest.onboarding" || $0 == "-plt.uitest.demo" }
        app.launchArguments.append("-plt.uitest.keep")
        app.launch()
        checkTabs(app, moment)
    }

    private func isAskingHome(_ app: XCUIApplication) -> Bool {
        return app.staticTexts["Tu es chez toi ?"].exists || app.staticTexts["Tu habites où ?"].exists
    }

    // MARK: - Tests

    /// Autorisations acceptées, domicile proposé puis enregistré sur place quand iOS donne une position. La fiche du taf s'ouvre depuis la liste.
    func testFullSetupThenHome() {
        // Une fenêtre arrivée en retard, pendant un toucher : sans ça, XCTest la ferme sur « Ne pas autoriser » et le toucher suivant ouvre les Réglages.
        let monitor: NSObjectProtocol = addUIInterruptionMonitor(withDescription: "Autorisations") { (_: XCUIElement) -> Bool in self.acceptSystemAlert() }
        defer { removeUIInterruptionMonitor(monitor) }
        let app: XCUIApplication = start(["-plt.uitest.onboarding"])
        let home: XCUIElement = app.buttons["Aller à l'accueil"]
        let primary: [String] = ["C'est parti", "Autoriser la localisation", "Passer à « Toujours »", "Oui, c'est ici", "J'y suis en ce moment",
                                 "Autoriser les notifications", "Continuer", "Continuer sans", "Plus tard"]
        let onTheSpot: Set<String> = ["Oui, c'est ici", "J'y suis en ce moment"]
        var spotTaps: Int = 0
        var sawHome: Bool = false
        var hasAskedWork: Bool = false
        for step in 0..<40 {
            if home.exists { break }
            if acceptSystemAlert() { continue }
            var asks: Bool = false
            if isAskingHome(app) { sawHome = true }
            // Sans position du simulateur, « Plus tard » prend le relais.
            let wanted: [String] = spotTaps < 3 ? primary : primary.filter { !onTheSpot.contains($0) }
            let work: XCUIElement = app.buttons["Ajouter mon taf"]
            if !hasAskedWork && app.staticTexts["Tes lieux ?"].exists && work.exists {
                hasAskedWork = true
                picture("etape-\(step)")
                work.tap()
            } else if let button = wanted.map({ app.buttons[$0] }).first(where: { $0.exists && $0.isEnabled && $0.isHittable }) {
                // La recherche du bouton prend plusieurs secondes : l'écran a pu arriver entre-temps, et la position avec lui.
                if isAskingHome(app) {
                    sawHome = true
                    let here: XCUIElement = app.buttons["Oui, c'est ici"]
                    if button.label == "Plus tard" && spotTaps < 3 && here.waitForExistence(timeout: 6) && here.isEnabled { continue }
                }
                picture("etape-\(step)")
                if onTheSpot.contains(button.label) { spotTaps += 1 }
                asks = ["Autoriser la localisation", "Autoriser les notifications"].contains(button.label)
                button.tap()
            }
            // Sur un simulateur chargé, la fenêtre d'iOS met jusqu'à 10 s à s'ouvrir.
            if acceptSystemAlert(wait: asks ? 12 : 2) { Thread.sleep(forTimeInterval: 1.5) }
        }
        XCTAssertTrue(home.waitForExistence(timeout: 5), "la configuration n'arrive pas au bout")
        XCTAssertTrue(sawHome, "le domicile n'est pas proposé")
        picture("pret")
        home.tap()
        checkTabs(app, "apres-config")
        reopen(app, "relance")
        XCTAssertTrue(app.tabBars.firstMatch.isHittable)
    }

    /// Tout passer : rien d'autorisé, aucun lieu.
    func testSkippedSetupThenHome() {
        let app: XCUIApplication = start([])
        checkTabs(app, "vide")
        reopen(app, "relance")
        XCTAssertTrue(app.tabBars.firstMatch.isHittable)
    }

    func testDemoHome() {
        let app: XCUIApplication = start(["-plt.uitest.demo", "-plt.uitest.all"])
        checkTabs(app, "rempli")
        reopen(app, "relance")
        XCTAssertTrue(app.tabBars.firstMatch.isHittable)
    }

    /// Lieux, la fiche du taf, une de ses sessions : trois écrans l'un sur l'autre. L'app s'y est figée une fois.
    func testASessionOpensFromItsPlace() {
        let app: XCUIApplication = start(["-plt.uitest.demo", "-plt.uitest.all"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20))
        app.tabBars.firstMatch.buttons["Lieux"].tap()
        let place: XCUIElement = row("Épicerie Démo", in: app)
        XCTAssertTrue(bringUp(place, in: app), "le lieu n'est pas dans la liste")
        place.tap()
        XCTAssertTrue(app.navigationBars["Épicerie Démo"].waitForExistence(timeout: 15), "la fiche du lieu ne s'ouvre pas")
        let session: XCUIElement = row("16:57 à 21:04", in: app)
        XCTAssertTrue(bringUp(session, in: app), "aucune session dans la fiche du lieu")
        picture("lieu")
        session.tap()
        let opened: Bool = app.navigationBars["Session"].waitForExistence(timeout: 15)
        picture("session")
        XCTAssertTrue(opened, "la session ne s'ouvre pas")
        app.swipeUp()
        app.swipeDown()
        app.navigationBars["Session"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Épicerie Démo"].waitForExistence(timeout: 15), "le retour ne marche pas")
    }

    /// Une ligne de liste, pas une épingle de la carte.
    private func row(_ text: String, in app: XCUIApplication) -> XCUIElement {
        let found: XCUIElementQuery = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text))
        let wide: XCUIElement? = found.allElementsBoundByIndex.first(where: { $0.frame.width > 250 })
        return wide ?? found.firstMatch
    }

    private func bringUp(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.waitForExistence(timeout: 10) else { return false }
        let height: CGFloat = app.windows.firstMatch.frame.height
        for _ in 0..<10 {
            if element.isHittable && element.frame.midY > 120 && element.frame.midY < height * 0.8 { return true }
            app.swipeUp(velocity: .slow)
        }
        return false
    }

    /// Par Réglages, comme un vrai utilisateur : l'écran de derrière se redessine quand iOS affiche son annonce, et l'app doit répondre.
    /// L'icône choisie reste après une relance, puis celle d'origine revient.
    func testChangingTheAppIcon() {
        let app: XCUIApplication = start(["-plt.uitest.screen", "reglages"])
        openIcons(app, current: "D'origine")
        for title in ["Ticket", "Crayon", "Hibou"] { choose(title, in: app) }
        app.terminate()
        app.launch()
        openIcons(app, current: "Hibou")
        picture("icone-hibou")
        choose("D'origine", in: app)
        XCTAssertTrue(app.buttons["D'origine"].isSelected)
        XCTAssertFalse(app.buttons["Hibou"].isSelected, "deux icônes choisies à la fois")
    }

    private func openIcons(_ app: XCUIApplication, current: String) {
        let row: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Icône de l'app")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "pas de ligne « Icône de l'app » dans Réglages")
        XCTAssertTrue(row.label.contains(current), "Réglages affiche « \(row.label) » au lieu de « \(current) »")
        for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: .slow) }
        row.tap()
        waitSelected(app.buttons[current], "« \(current) » n'est pas l'icône choisie")
    }

    /// iOS annonce le changement dans une fenêtre, posée par l'app ou par l'écran d'accueil selon la version.
    private func choose(_ title: String, in app: XCUIApplication) {
        app.buttons[title].tap()
        for _ in 0..<20 {
            if let alert = [app, springboard].map({ $0.alerts.firstMatch }).first(where: { $0.exists }) {
                picture("icone-annonce")
                alert.buttons.firstMatch.tap()
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        waitSelected(app.buttons[title], "l'icône « \(title) » n'est pas mise")
        XCTAssertFalse(app.staticTexts["L'icône n'a pas changé"].exists, "iOS a refusé l'icône « \(title) »")
    }

    private func waitSelected(_ button: XCUIElement, _ message: String) {
        let selected: XCTNSPredicateExpectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isSelected == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 15), .completed, message)
    }
}
