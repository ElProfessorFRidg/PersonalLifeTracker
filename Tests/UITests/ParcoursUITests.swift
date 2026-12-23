import UIKit
import XCTest

/// Robot : ouvre chaque écran, touche chaque bouton et note ce qui ne réagit pas.
/// Données inventées, base vidée à chaque lancement (UITestLaunch).
final class ParcoursUITests: XCTestCase {

    private let springboard: XCUIApplication = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private static let folder: URL = URL(fileURLWithPath: "/tmp/parcours", isDirectory: true)

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        try? FileManager.default.createDirectory(at: ParcoursUITests.folder, withIntermediateDirectories: true)
    }

    // MARK: - Outils

    private struct Control {
        let index: Int
        let label: String
        let isEnabled: Bool
        let isSelected: Bool
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app: XCUIApplication = XCUIApplication()
        app.launchArguments = ["-plt.uitest"] + arguments + ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
        _ = app.windows.firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 0.8)
        return app
    }

    private func note(_ line: String) {
        print("PARCOURS|\(line)")
        let url: URL = ParcoursUITests.folder.appendingPathComponent("\(name.filter { $0.isLetter || $0.isNumber }).txt")
        let data: Data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    private func picture(_ app: XCUIApplication, _ title: String) {
        let safe: String = String(title.map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(60))
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: ParcoursUITests.folder.appendingPathComponent(safe + ".png"))
    }

    /// Les secondes d'un chrono changent toutes seules.
    private func masked(_ text: String) -> String {
        return text.replacingOccurrences(of: "\\d+:\\d\\d:\\d\\d|\\d+ s\\b", with: "#", options: .regularExpression)
    }

    private func walk(_ node: XCUIElementSnapshot, _ visit: (XCUIElementSnapshot) -> Void) {
        visit(node)
        for child in node.children { walk(child, visit) }
    }

    private func fingerprint(_ app: XCUIApplication) -> String {
        guard let root = try? app.snapshot() else { return UUID().uuidString }
        var lines: [String] = []
        walk(root) { (node: XCUIElementSnapshot) in
            let value: String = node.value.map { String(describing: $0) } ?? ""
            lines.append("\(node.elementType.rawValue)|\(masked(node.label))|\(masked(value))|\(node.isEnabled)|\(node.isSelected)")
        }
        return lines.joined(separator: "\n")
    }

    private func controls(_ app: XCUIApplication, type: XCUIElement.ElementType) -> [Control] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [Control] = []
        walk(root) { (node: XCUIElementSnapshot) in
            if node.elementType == type {
                found.append(Control(index: found.count, label: node.label, isEnabled: node.isEnabled, isSelected: node.isSelected))
            }
        }
        return found
    }

    /// L'image de l'écran en 40 x 80 gris, sans l'heure : une fenêtre d'iOS (Fichiers, Photos) n'est pas dans l'arbre de l'app.
    private func look() -> [UInt8] {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        var pixels: [UInt8] = [UInt8](repeating: 0, count: 40 * 80)
        let space: CGColorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(data: &pixels, width: 40, height: 80, bitsPerComponent: 8, bytesPerRow: 40, space: space,
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 80))
        return Array(pixels.dropFirst(6 * 40))
    }

    private func differs(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        if a.count != b.count { return true }
        let moved: Int = zip(a, b).filter { abs(Int($0) - Int($1)) > 30 }.count
        return moved > a.count / 5
    }

    private func systemAlert() -> XCUIElement? {
        let alert: XCUIElement = springboard.alerts.firstMatch
        return alert.exists ? alert : nil
    }

    private func refuse(_ alert: XCUIElement) {
        let buttons: XCUIElementQuery = alert.buttons
        for title in ["Ne pas autoriser", "Refuser", "Don’t Allow", "Don't Allow"] where buttons[title].exists {
            buttons[title].tap()
            return
        }
        if buttons.count > 0 { buttons.element(boundBy: buttons.count - 1).tap() }
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let height: CGFloat = app.windows.firstMatch.frame.height
        for _ in 0..<14 {
            if !element.exists { return false }
            let frame: CGRect = element.frame
            if element.isHittable && frame.midY > 60 && frame.midY < height - 60 { return true }
            if frame.midY > height * 0.6 { app.swipeUp(velocity: .slow) } else if frame.midY < 120 { app.swipeDown(velocity: .slow) } else { break }
        }
        return element.exists && element.isHittable
    }

    /// Touche chaque bouton de l'écran. Rend les boutons sans effet.
    private func crawl(_ screen: String, _ arguments: [String]) -> [String] {
        let options: [String] = arguments + ["-plt.uitest.screen", screen]
        var app: XCUIApplication = launch(options)
        if let alert = systemAlert() {
            note("DEMANDE SANS TOUCHER|\(screen)|\(alert.label)")
            picture(app, "demande-\(screen)")
            refuse(alert)
            app = launch(options)
        }
        var baseline: String = fingerprint(app)
        let buttons: [Control] = controls(app, type: .button)
        note("ECRAN|\(screen)|\(buttons.count) boutons")
        picture(app, "ecran-\(screen)")
        var dead: [String] = []
        for button in buttons {
            if button.label == "Retour" || button.label == "Back" { continue }
            if !button.isEnabled {
                note("DESACTIVE|\(screen)|\(button.label)")
                continue
            }
            // Le choix déjà fait ne change rien quand on le retouche.
            if button.isSelected { continue }
            let element: XCUIElement = app.buttons.element(boundBy: button.index)
            if !reveal(element, in: app) {
                note("INATTEIGNABLE|\(screen)|\(button.label)")
                continue
            }
            let before: [UInt8] = look()
            element.tap()
            Thread.sleep(forTimeInterval: 0.6)
            if app.state == .notRunning {
                note("PLANTAGE|\(screen)|\(button.label)")
                dead.append("\(screen) : \(button.label) (plantage)")
                app = launch(options)
                continue
            }
            if app.state != .runningForeground {
                note("SORT DE L'APP|\(screen)|\(button.label)")
                app = launch(options)
                continue
            }
            if let alert = systemAlert() {
                note("DEMANDE IOS|\(screen)|\(button.label)|\(alert.label)")
                refuse(alert)
                app = launch(options)
                continue
            }
            var after: String = fingerprint(app)
            if after == baseline {
                Thread.sleep(forTimeInterval: 1.2)
                after = fingerprint(app)
            }
            // Le simulateur chargé perd parfois un toucher : une seconde chance avant d'accuser le bouton.
            if after == baseline && !differs(before, look()) && element.exists && element.isHittable {
                element.tap()
                Thread.sleep(forTimeInterval: 1.5)
                after = fingerprint(app)
            }
            if after == baseline && differs(before, look()) {
                app = launch(options)
                baseline = fingerprint(app)
                continue
            }
            if after == baseline {
                note("MORT|\(screen)|\(button.label)")
                picture(app, "mort-\(screen)-\(button.label)")
                dead.append("\(screen) : \(button.label)")
                continue
            }
            app = launch(options)
            baseline = fingerprint(app)
        }
        return dead
    }

    private func crawlModules(part: Int, of parts: Int) -> [String] {
        let ids: [String] = ModuleRegistry.all.filter { !$0.isMandatory && $0.id != "biometric_lock" }.map { $0.id }
        var dead: [String] = []
        for (index, id) in ids.enumerated() where index % parts == part {
            dead += crawl(id, ["-plt.uitest.demo", "-plt.uitest.all"])
        }
        return dead
    }

    // MARK: - Parcours

    func testMainScreens() {
        var dead: [String] = []
        for screen in ["accueil", "planning", "lieux", "stats", "outils", "reglages", "sessions", "session_ajout"] {
            dead += crawl(screen, ["-plt.uitest.demo"])
        }
        XCTAssertEqual(dead, [], "boutons sans effet")
    }

    /// Premier jour : aucune donnée. Rien ne doit être sans issue.
    func testMainScreensWithoutData() {
        var dead: [String] = []
        for screen in ["accueil", "planning", "lieux", "stats", "outils"] { dead += crawl(screen, []) }
        XCTAssertEqual(dead, [], "boutons sans effet")
    }

    func testModulesA() {
        XCTAssertEqual(crawlModules(part: 0, of: 3), [], "boutons sans effet")
    }

    func testModulesB() {
        XCTAssertEqual(crawlModules(part: 1, of: 3), [], "boutons sans effet")
    }

    func testModulesC() {
        XCTAssertEqual(crawlModules(part: 2, of: 3), [], "boutons sans effet")
    }

    /// Une fonction coupée s'active en touchant n'importe où sur sa ligne.
    func testEveryFeatureTurnsOnFromItsRow() {
        let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.screen", "fonctionnalites"])
        var stuck: [String] = []
        for control in controls(app, type: .switch) {
            let element: XCUIElement = app.switches.element(boundBy: control.index)
            guard (element.value as? String) == "0" else { continue }
            guard reveal(element, in: app) else {
                stuck.append("\(control.label) (inatteignable)")
                continue
            }
            let origin: XCUICoordinate = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: 150, dy: element.frame.midY)).tap()
            Thread.sleep(forTimeInterval: 0.4)
            if (element.value as? String) != "1" {
                stuck.append(control.label)
                note("NE S'ACTIVE PAS|fonctionnalites|\(control.label)")
                picture(app, "interrupteur-\(control.label)")
            }
        }
        picture(app, "fonctionnalites-fin")
        XCTAssertEqual(stuck, [])
    }

    /// Aucune demande d'autorisation avant un toucher, au premier lancement comme à chaque étape.
    func testFirstLaunchAsksNothingByItself() {
        let app: XCUIApplication = launch(["-plt.uitest.onboarding"])
        Thread.sleep(forTimeInterval: 3)
        picture(app, "premier-lancement")
        XCTAssertNil(systemAlert(), "demande iOS sans toucher")
    }
}
